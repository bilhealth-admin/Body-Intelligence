"""Loopback-only test RPC bridge to real, isolated PostgreSQL transactions.

This is not PostgREST, Supabase Auth, a deployed service, or a phone test. It
accepts only synthetic JWT subjects listed in its configuration, executes the
actual migration as an authenticated SQL role, and never logs request bodies,
tokens, keys, or ciphertext. No third-party runtime/dependency is installed.
"""

from __future__ import annotations

import argparse
import base64
import datetime
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import subprocess
import threading
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
MIGRATION = "supabase/migrations/20261012052335_cloud_nutrition_goals_restore_v2.sql"
SIDECAR_MIGRATION = "supabase/migrations/20261203103035_bil_nutrition_sidecars_v1.sql"
SIDECAR_RPC = "bil_sync_nutrition_sidecars_v1"
DIARY_EVENT_MIGRATION = "supabase/migrations/20261203144412_bil_diary_event_sync_v1.sql"
DIARY_EVENT_RPCS = {
    "bil_diary_event_state_v1": ("p_scope",),
    "bil_set_diary_event_consent_v1": (
        "p_scope", "p_granted", "p_policy_version", "p_expected_consent_revision",
    ),
    "bil_diary_event_scope_key_v1": ("p_scope", "p_epoch"),
    "bil_diary_event_exchange_v1": (
        "p_scope", "p_epoch", "p_device_id", "p_cursor", "p_operations", "p_limit",
    ),
}
OWNER_A = "51000000-0000-4000-8000-000000000001"
OWNER_B = "51000000-0000-4000-8000-000000000002"
OWNERS = (OWNER_A, OWNER_B)
RPC_ARGUMENTS = {
    "bil_cloud_restore_capabilities_v2": (),
    "bil_cloud_restore_consent_v2": (),
    "bil_record_cloud_restore_consent_v2": ("p_scope", "p_granted", "p_policy_version"),
    "bil_revoke_cloud_restore_device_v2": ("p_device_id",),
    "bil_sync_records_v2": ("p_device_id", "p_scope", "p_cursor", "p_operations", "p_limit"),
    SIDECAR_RPC: ("p_device_id", "p_cursor", "p_operations", "p_limit"),
    "bil_sync_records": ("p_device_id", "p_cursor", "p_operations"),
    "bil_record_consent": ("p_purpose", "p_policy_version", "p_granted"),
    "bil_get_existing_cloud_key": (),
    "bil_get_or_create_cloud_key": (),
}


def sql_literal(value):
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, (list, dict)):
        return "'" + json.dumps(value, ensure_ascii=False).replace("'", "''") + "'::jsonb"
    if isinstance(value, str):
        return "'" + value.replace("'", "''") + "'"
    raise ValueError("unsupported synthetic SQL argument")


class SqlFailure(RuntimeError):
    pass


class Fixture:
    def __init__(self, psql, port=55432, *, proposed=True, sidecars=False,
                 diary_events=False, fixture_data_dir=None):
        self.psql = str(psql)
        self.port = port
        self.sidecars = sidecars
        self.diary_events = diary_events
        self.fixture_data_dir = None
        self.pg_env = None
        self.database = "bil_qa_restore_" + datetime.datetime.now().strftime("%Y%m%d%H%M%S%f")
        self.files = []
        self.base = [self.psql, "-X", "-qAt", "-P", "null=null", "-v", "ON_ERROR_STOP=1",
                     "-h", "127.0.0.1", "-p", str(port), "-U", "bil_test_superuser"]
        if sidecars and diary_events:
            raise ValueError("choose one extended loopback fixture mode")
        if sidecars or diary_events:
            if not proposed or fixture_data_dir is None:
                raise ValueError("extended proof requires a dedicated proposed-schema test cluster")
            directory = Path(fixture_data_dir).resolve(strict=True)
            guarded_root = (ROOT / "build/cloud-restore-v2").resolve()
            if (not directory.is_relative_to(guarded_root)
                    or directory.name != "pgdata"
                    or not (directory / "PG_VERSION").is_file()):
                raise ValueError("invalid dedicated PostgreSQL fixture data directory")
            self.fixture_data_dir = directory
            self.pg_env = {key: value for key, value in os.environ.items()
                           if not key.upper().startswith("PG")}
            self.base.append("-w")
            self._assert_fixture_cluster()
        self.execute(f'create database "{self.database}";', database="postgres")
        try:
            self._seed(proposed)
        except BaseException:
            if self.diary_events:
                self.close()
            raise

    def _seed(self, proposed):
        self.execute("""
          do $$begin
            if not exists(select 1 from pg_roles where rolname='anon') then create role anon; end if;
            if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
            if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role; end if;
          end $$;
          create schema auth; create schema private;
          create table auth.users(id uuid primary key,email text,deleted_at timestamptz);
          create function auth.jwt() returns jsonb language sql stable as
            $$select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb$$;
          create function auth.uid() returns uuid language sql stable as
            $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
          grant usage on schema public,auth to authenticated,anon,service_role;
        """)
        self.install("supabase/tests/fixtures/cloud_ledger_baseline/schema.sql")
        self.install("supabase/tests/fixtures/cloud_ledger_baseline/function.sql")
        # Exact existing consent writer body from the checked-in approved
        # migration, excluding its live-catalog drift guard. This is a fixture.
        consent = ROOT / "supabase/migrations/20261004173646_ai_consent_receipt_completion_order_v1.sql"
        source = consent.read_text(encoding="utf-8")
        start = source.index("CREATE OR REPLACE FUNCTION public.bil_record_consent")
        end = source.index("$function$;", start) + len("$function$;")
        self.execute(source[start:end])
        self.files.append(consent)
        self.execute("revoke all on function public.bil_record_consent(text,text,boolean) from public,anon;"
                     "grant execute on function public.bil_record_consent(text,text,boolean) to authenticated;")
        # Vault is deliberately not simulated as real custody. These known
        # synthetic keys let Flutter exercise its real AES envelope interface.
        self.execute("""
          create function public.bil_get_existing_cloud_key() returns text
          language plpgsql security definer set search_path=pg_catalog,public as $$
          begin
            if auth.uid() is null then raise exception 'authentication_required'; end if;
            return encode(decode(repeat(case when right(auth.uid()::text,1)='1' then '01' else '02' end,32),'hex'),'base64');
          end $$;
          create function public.bil_get_or_create_cloud_key() returns text language sql security definer
          set search_path=pg_catalog,public as $$select public.bil_get_existing_cloud_key()$$;
          revoke all on function public.bil_get_existing_cloud_key(),public.bil_get_or_create_cloud_key() from public,anon;
          grant execute on function public.bil_get_existing_cloud_key(),public.bil_get_or_create_cloud_key() to authenticated;
        """)
        for owner in OWNERS:
            self.execute(f"insert into auth.users values('{owner}','synthetic-{owner[-1]}@example.test',null);")
            self.rpc("bil_record_consent", {"p_purpose": "cloud_sync", "p_policy_version": "1", "p_granted": True}, owner)
        self.v1_hash_before = self.execute(
            "select md5(pg_get_functiondef('public.bil_sync_records(text,bigint,jsonb)'::regprocedure));"
        )[-1]
        if proposed:
            self.install(MIGRATION)
        if self.sidecars:
            self.install(SIDECAR_MIGRATION)
        if self.diary_events:
            self._seed_diary_events()
        self.proposed = proposed

    def _seed_diary_events(self):
        # SQL custody semantics are exercised; this test double stores only
        # generated, disposable scope keys inside the dedicated database.
        self.execute("""
          create schema extensions;
          create extension pgcrypto with schema extensions;
          create schema vault;
          revoke all on schema vault from public, anon, authenticated, service_role;
          create table vault.secrets (id uuid primary key default gen_random_uuid(), secret text not null);
          create view vault.decrypted_secrets as select id, secret as decrypted_secret from vault.secrets;
          create function vault.create_secret(p_text text, p_name text, p_description text, p_key uuid)
          returns uuid language sql as $$ insert into vault.secrets(secret) values(p_text) returning id $$;
        """)
        self.install(DIARY_EVENT_MIGRATION)
        legacy_hash = self.execute(
            "select md5(pg_get_functiondef('public.bil_sync_records(text,bigint,jsonb)'::regprocedure));"
        )[-1]
        if legacy_hash != self.v1_hash_before:
            raise ValueError("diary event migration altered the fixture legacy RPC")

    def _assert_fixture_cluster(self):
        if self.fixture_data_dir is None:
            return
        if self.diary_events:
            located = self.execute(
                "select json_build_array(current_user, host(inet_server_addr()), current_setting('data_directory'));",
                database="postgres",
            )
            user, host, directory = json.loads(located[-1])
            if (user != "bil_test_superuser" or host != "127.0.0.1"
                    or Path(directory).resolve(strict=True) != self.fixture_data_dir):
                raise ValueError("diary event PostgreSQL is not the dedicated fixture cluster")
            return
        located = self.execute(
            "select current_setting('data_directory');", database="postgres"
        )
        if not located or Path(located[-1]).resolve(strict=True) != self.fixture_data_dir:
            raise ValueError("loopback PostgreSQL is not the dedicated fixture cluster")

    def execute(self, sql, owner=None, *, database=None, role=None, timeout=30):
        if owner is not None:
            claims = json.dumps({"role": "authenticated", "sub": owner})
            sql = ("begin; set local role authenticated; "
                   f"select set_config('request.jwt.claims',{sql_literal(claims)},true); "
                   f"select set_config('request.jwt.claim.sub',{sql_literal(owner)},true); " + sql + "\ncommit;")
        elif role:
            assert role in ("anon", "authenticated")
            sql = "begin; set local role " + role + "; " + sql + "\ncommit;"
        result = subprocess.run(self.base + ["-d", database or self.database], input=sql,
                                text=True, encoding="utf-8", capture_output=True,
                                env=self.pg_env, timeout=timeout)
        if result.returncode:
            raise SqlFailure(result.stderr.strip())
        return result.stdout.strip().splitlines()

    def value(self, sql, owner=None, **kwargs):
        return json.loads(self.execute(sql, owner, **kwargs)[-1])

    def rpc(self, name, arguments=None, owner=OWNER_A):
        arguments = arguments or {}
        if name in DIARY_EVENT_RPCS:
            allowed = DIARY_EVENT_RPCS[name]
            if not self.diary_events or set(arguments) != set(allowed):
                raise ValueError("unknown diary event RPC or argument")
            if ("p_policy_version" in arguments
                    and type(arguments["p_policy_version"]) is not int):
                raise ValueError("integer diary event policy version required")
        else:
            allowed = RPC_ARGUMENTS.get(name)
            if (allowed is None or set(arguments) - set(allowed)
                    or (name == SIDECAR_RPC and not self.sidecars)):
                raise ValueError("unknown RPC or argument")
        casts = {"p_policy_version": "::smallint"} if name in DIARY_EVENT_RPCS else {}
        actual = ",".join(key + "=>" + sql_literal(arguments[key]) + casts.get(key, "")
                          for key in allowed if key in arguments)
        return self.value("select to_jsonb(public." + name + "(" + actual + "));", owner)

    def install(self, relative):
        path = ROOT / relative
        self.execute(path.read_text(encoding="utf-8"))
        self.files.append(path)

    def close(self):
        if not re.fullmatch(r"bil_qa_restore_[0-9]+", self.database):
            raise ValueError("refusing cleanup outside generated test database")
        self._assert_fixture_cluster()
        self.execute(f'drop database if exists "{self.database}" with (force);', database="postgres")
        if self.diary_events and self.value(
            f"select to_json(not exists(select 1 from pg_database where datname = '{self.database}'));",
            database="postgres",
        ) is not True:
            raise RuntimeError("diary event fixture database retirement not verified")

    def evidence(self):
        return {str(path.relative_to(ROOT)).replace("\\", "/"): hashlib.sha256(path.read_bytes()).hexdigest()
                for path in self.files}


class Handler(BaseHTTPRequestHandler):
    server_version = "BIL-Loopback-PG-Test/2"

    def log_message(self, fmt, *args):
        # URL/method/status only. Never headers or bodies containing JWT/data.
        print(fmt % args, flush=True)

    def send_json(self, code, body):
        encoded = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def do_GET(self):
        if self.path == "/health":
            self.send_json(200, {"ready": True, "fixture": "isolated PostgreSQL, synthetic identity"})
        else:
            self.send_json(404, {"message": "unknown test route"})

    def do_POST(self):
        if self.path == "/__test__/shutdown":
            self.send_json(200, {"stopping": True})
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return
        try:
            token = self.headers.get("Authorization", "")
            if not token.startswith("Bearer "):
                raise ValueError("synthetic bearer token required")
            pieces = token[7:].split(".")
            claims = json.loads(base64.urlsafe_b64decode(pieces[1] + "=" * (-len(pieces[1]) % 4)))
            owner = claims.get("sub")
            if (owner not in OWNERS or claims.get("role") != "authenticated"
                    or (self.server.fixture.diary_events and claims.get("is_anonymous", False) is not False)):
                raise ValueError("unregistered synthetic owner")
            path = urlparse(self.path).path
            prefix = "/rest/v1/rpc/"
            if not path.startswith(prefix):
                raise ValueError("unknown test route")
            name = path[len(prefix):]
            length = int(self.headers.get("Content-Length", "0"))
            if length < 0 or length > 16 * 1024 * 1024:
                raise ValueError("test request size rejected")
            arguments = json.loads(self.rfile.read(length) or b"{}")
            if arguments is None:
                arguments = {}  # SDK no-argument RPCs use JSON null.
            if not isinstance(arguments, dict):
                raise ValueError("RPC arguments must be an object")
            result = self.server.fixture.rpc(name, arguments, owner)
            self.send_json(200, result)
        except SqlFailure as error:
            # SQL fixture errors contain no interpolated payload in messages;
            # return only the first PostgreSQL message, not its SQL/context.
            message = str(error).splitlines()[0].removeprefix("ERROR:  ")
            unavailable = "does not exist" in message
            self.send_json(404 if unavailable else 400, {
                "code": "PGRST202" if unavailable else "P0001", "message": message,
                "details": None, "hint": None,
            })
        except (ValueError, IndexError, KeyError, TypeError):
            self.send_json(401, {"code": "TEST_AUTH", "message": "invalid synthetic request"})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--psql", required=True)
    parser.add_argument("--pg-port", type=int, default=55432)
    parser.add_argument("--http-port", type=int, default=55433)
    parser.add_argument("--current-schema", action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--nutrition-sidecars", action="store_true")
    mode.add_argument("--diary-events", action="store_true")
    parser.add_argument("--fixture-data-dir")
    parser.add_argument("--config", default="build/cloud-restore-v2/server-config.json")
    args = parser.parse_args()
    path = (ROOT / args.config).resolve()
    if not path.is_relative_to(ROOT / "build"):
        raise ValueError("test server config must stay in ignored build directory")
    fixture = Fixture(args.psql, args.pg_port, proposed=not args.current_schema,
                      sidecars=args.nutrition_sidecars, diary_events=args.diary_events,
                      fixture_data_dir=args.fixture_data_dir)
    published = False
    try:
        with ThreadingHTTPServer(("127.0.0.1", args.http_port), Handler) as server:
            server.fixture = fixture
            path.parent.mkdir(parents=True, exist_ok=True)
            config = {"url": f"http://127.0.0.1:{server.server_address[1]}", "pid": os.getpid(),
                      "database": fixture.database, "postgres_host": "127.0.0.1", "postgres_port": args.pg_port,
                      "owner_a": OWNER_A, "owner_b": OWNER_B, "protocol_version": 1 if args.current_schema else 2,
                      "nutrition_sidecars": args.nutrition_sidecars, "diary_events": args.diary_events,
                      "started_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                      "sources": fixture.evidence(), "scope": "synthetic test only; not Supabase Auth or Production"}
            staged = path.with_name(path.name + ".starting")
            staged.write_text(json.dumps(config, indent=2), encoding="utf-8")
            staged.replace(path)
            published = True
            print(json.dumps({"ready": True, "url": config["url"], "config": str(path), "pid": os.getpid()}), flush=True)
            server.serve_forever(poll_interval=0.2)
    finally:
        fixture.close()
        if published:
            config["stopped_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
            if args.diary_events:
                config["database_removed"] = True
            path.write_text(json.dumps(config, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
