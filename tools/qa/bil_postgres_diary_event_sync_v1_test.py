"""Exercise the D00 migration against a dedicated loopback PostgreSQL fixture.

The fixture supplies synthetic Supabase JWT claims and a Vault-compatible test
stub. It tests the SQL's isolation and key lifecycle without hosted data or PKI.
"""

import argparse
import base64
import concurrent.futures
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time
import uuid


def literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def json_literal(value):
    return literal(json.dumps(value, separators=(",", ":"))) + "::jsonb"


def user(number):
    return f"d0000000-0000-4000-8000-{number:012d}"


WATER = "water_evidence"
EXERCISE = "exercise_history"
ALICE, BOB, DEVICE = user(1), user(2), user(3)
SEALED = {
    "_bil_cipher_v": 1,
    "alg": "A256GCM",
    "nonce": base64.urlsafe_b64encode(b"b" * 12).decode("ascii"),
    "ciphertext": base64.urlsafe_b64encode(b"\xff" * 34).decode("ascii"),
}


def operation(identifier, digit, expected=0, mutation="put", sealed=SEALED):
    return {
        "operation_id": user(identifier),
        "record_key": digit * 64,
        "expected_revision": expected,
        "mutation": mutation,
        "sealed": sealed if mutation == "put" else None,
    }


class Fixture:
    def __init__(self, executable, port, data_dir):
        self.command = [
            str(executable), "-X", "-w", "-qAt", "-v", "ON_ERROR_STOP=1",
            "-h", "127.0.0.1", "-p", str(port), "-U", "bil_d00_fixture",
        ]
        suffix = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M%S%f")
        self.database = "bil_d00_event_v1_" + suffix
        self.results = []
        self.env = {k: v for k, v in os.environ.items() if not k.upper().startswith("PG")}
        verified = self.execute(
            "select json_build_array(current_user, inet_server_addr()::text, current_setting('data_directory'));",
            database="postgres",
        )
        owner, host, actual_dir = json.loads(verified)
        if owner != "bil_d00_fixture" or host not in {"127.0.0.1", "127.0.0.1/32"}:
            raise RuntimeError("Loopback fixture ownership verification failed")
        if Path(actual_dir).resolve(strict=True) != data_dir.resolve(strict=True):
            raise RuntimeError("Postgres data directory is not the named isolated fixture")

    def execute(self, sql, *, database=None, actor=None, role="authenticated", anonymous=False, error=None):
        if actor is not None:
            if role not in {"authenticated", "anon", "service_role"}:
                raise ValueError("Unknown fixture role")
            claims = {"role": role, "sub": actor, "is_anonymous": anonymous}
            sql = (
                f"begin; set local role {role}; "
                f"set local request.jwt.claims = {literal(json.dumps(claims))};\n"
                f"{sql}\ncommit;"
            )
        completed = subprocess.run(
            self.command + ["-d", database or self.database],
            input="\\set VERBOSITY verbose\n" + sql,
            capture_output=True, text=True, encoding="utf-8", env=self.env,
            timeout=25,
        )
        if error is not None:
            code, message = error
            if completed.returncode == 0 or code not in completed.stderr or message not in completed.stderr:
                raise AssertionError(f"Expected {code} {message}: {completed.stderr!r}")
            return None
        if completed.returncode:
            raise RuntimeError(completed.stderr)
        return completed.stdout.strip()

    def value(self, expression, **kwargs):
        result = self.execute(f"select {expression};", **kwargs)
        return None if result is None else json.loads(result)

    def state(self, scope, actor=ALICE, **kwargs):
        return self.value(f"public.bil_diary_event_state_v1({literal(scope)})", actor=actor, **kwargs)

    def set_consent(self, scope, granted, expected, actor=ALICE, **kwargs):
        return self.value(
            f"public.bil_set_diary_event_consent_v1({literal(scope)},{str(granted).lower()},1::smallint,{expected})",
            actor=actor, **kwargs,
        )

    def key(self, scope, epoch, actor=ALICE, **kwargs):
        return self.value(f"public.bil_diary_event_scope_key_v1({literal(scope)},{literal(epoch)})", actor=actor, **kwargs)

    def exchange(self, scope, epoch, operations=(), cursor=0, limit=50, actor=ALICE, **kwargs):
        return self.value(
            f"public.bil_diary_event_exchange_v1({literal(scope)},{literal(epoch)},"
            f"{literal(DEVICE)},{cursor},{json_literal(operations)},{limit})",
            actor=actor, **kwargs,
        )

    def progress(self, granted, actor=ALICE):
        self.execute(
            f"select public.bil_record_consent('cloud_sync','1',{str(granted).lower()});",
            actor=actor,
        )

    def passed(self, name):
        self.results.append(name)
        print(json.dumps({"case": name, "passed": True}), flush=True)


def seed(fixture, migration, repo):
    # Roles and schema deliberately live only in the verified local fixture.
    fixture.execute(f"""
    do $$ begin
      if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
      if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
      if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if;
    end $$;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.jwt() returns jsonb language sql stable as $$
      select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{{}}'::jsonb)
    $$;
    create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
    grant usage on schema auth to authenticated, anon, service_role;
    insert into auth.users values ('{ALICE}'), ('{BOB}');
    create schema extensions;
    create extension pgcrypto with schema extensions;
    create schema vault;
    revoke all on schema vault from public, anon, authenticated, service_role;
    create table vault.secrets (id uuid primary key default gen_random_uuid(), secret text not null);
    create view vault.decrypted_secrets as select id, secret as decrypted_secret from vault.secrets;
    create function vault.create_secret(p_text text, p_name text, p_description text, p_key uuid)
    returns uuid language sql as $$ insert into vault.secrets(secret) values(p_text) returning id $$;
    create table public.bil_consent_receipts (
      user_id uuid not null references auth.users(id) on delete cascade,
      purpose text not null, policy_version text not null, granted boolean not null,
      recorded_at timestamptz not null default now(), primary key(user_id,purpose,policy_version)
    );
    """)
    legacy_file = repo / "supabase/migrations/20260817103823_bil_cloud_key_custody.sql"
    legacy_body = re.search(
        r"create or replace function public\.bil_record_consent\(.*?\n\$\$;",
        legacy_file.read_text(encoding="utf-8"), re.S,
    ).group()
    fixture.execute(legacy_body)
    legacy_fingerprint = "to_json(md5(pg_get_functiondef('public.bil_record_consent(text,text,boolean)'::regprocedure)))"
    before = fixture.value(legacy_fingerprint)
    fixture.execute(migration.read_text(encoding="utf-8"))
    after = fixture.value(legacy_fingerprint)
    assert before == after
    fixture.passed("legacy_progress_rpc_body_unchanged")


def exercise_checks(f):
    assert f.state(EXERCISE) == {
        "protocol_version": 1, "scope": EXERCISE, "consent_policy_version": 1,
        "granted": False, "consent_revision": 0, "consent_epoch": None,
    }
    assert not f.state(WATER)["granted"]
    f.state(EXERCISE, role="anon", error=("42501", "permission denied"))
    f.state(EXERCISE, anonymous=True, error=("42501", "diary_event_authentication_required"))
    f.state(EXERCISE, role="service_role", error=("42501", "permission denied"))
    f.state("unknown", error=("22023", "invalid_diary_event_scope"))
    f.execute("select count(*) from bil_diary_events_private.grants;", actor=ALICE,
              error=("42501", "permission denied"))
    f.passed("default_off_real_roles_and_no_private_schema_access")

    active = f.set_consent(EXERCISE, True, 0)
    epoch = active["consent_epoch"]
    assert uuid.UUID(epoch).version == 4 and active["consent_revision"] == 1
    assert f.set_consent(EXERCISE, True, 1) == active
    assert not f.state(WATER)["granted"]
    f.set_consent(EXERCISE, True, 0, error=("40001", "diary_event_consent_conflict"))
    f.exchange(EXERCISE, epoch, error=("55000", "diary_event_key_unavailable"))
    key = f.key(EXERCISE, epoch)
    assert key == f.key(EXERCISE, epoch)
    assert len(base64.b64decode(key["key_material"], validate=True)) == 32
    f.key(EXERCISE, epoch, actor=BOB, error=("42501", "diary_event_consent_required"))
    bob = f.set_consent(EXERCISE, True, 0, actor=BOB)
    bob_key = f.key(EXERCISE, bob["consent_epoch"], actor=BOB)
    assert key["key_material"] != bob_key["key_material"]
    assert f.exchange(EXERCISE, bob["consent_epoch"], actor=BOB)["records"] == []
    f.passed("exercise_independent_key_epoch_and_owner")

    first = operation(10, "a")
    second = operation(11, "b")
    put = f.exchange(EXERCISE, epoch, [first, second], limit=1)
    assert put == {
        "protocol_version": 1, "scope": EXERCISE, "consent_epoch": epoch,
        "receipts": [
            {"operation_id": first["operation_id"], "record_key": first["record_key"],
             "disposition": "applied", "record_revision": 1, "change_sequence": 1, "replayed": False},
            {"operation_id": second["operation_id"], "record_key": second["record_key"],
             "disposition": "applied", "record_revision": 1, "change_sequence": 2, "replayed": False},
        ],
        "records": [{"record_key": first["record_key"], "record_revision": 1, "change_sequence": 1,
                     "tombstone": False, "sealed": SEALED}], "next_cursor": 1, "has_more": True,
    }
    next_page = f.exchange(EXERCISE, epoch, cursor=1, limit=1)
    assert next_page["next_cursor"] == 2 and not next_page["has_more"]
    assert next_page["records"][0]["record_key"] == second["record_key"]
    retry = f.exchange(EXERCISE, epoch, [first], cursor=2)
    assert retry["receipts"] == [dict(put["receipts"][0], replayed=True)] and retry["records"] == []
    f.exchange(EXERCISE, epoch, [dict(first, record_key="c" * 64)],
               error=("22023", "diary_event_idempotency_conflict"))
    f.exchange(EXERCISE, epoch, cursor=3, error=("22023", "invalid_diary_event_batch"))
    f.exchange(EXERCISE, epoch, [operation(12, "c"), dict(operation(13, "d"), clear_metadata=True)],
               error=("22023", "invalid_diary_event_operation"))
    f.exchange(EXERCISE, epoch, [dict(operation(14, "c"), sealed=dict(SEALED, ciphertext="x"))],
               error=("22023", "invalid_diary_event_envelope"))
    f.exchange(EXERCISE, epoch, [operation(15, "c")] * 51, error=("22023", "invalid_diary_event_batch"))
    assert f.exchange(EXERCISE, epoch, cursor=2)["records"] == []
    f.passed("exact_envelope_pages_digest_replay_and_atomic_rejection")

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        jobs = [pool.submit(f.exchange, EXERCISE, epoch, [operation(i, "a", expected=1)], 2)
                for i in (20, 21)]
        results = [job.result()["receipts"][0] for job in jobs]
    assert {r["disposition"] for r in results} == {"applied", "conflict"}
    assert all(r["record_revision"] == 2 and r["change_sequence"] == 3 for r in results)
    tombstone = operation(25, "a", expected=2, mutation="delete")
    removed = f.exchange(EXERCISE, epoch, [tombstone], cursor=3)
    assert removed["records"] == [{"record_key": first["record_key"], "record_revision": 3,
                                  "change_sequence": 4, "tombstone": True, "sealed": None}]
    assert f.exchange(EXERCISE, epoch, [tombstone], cursor=4)["receipts"][0]["replayed"]
    for expected in (0, 3):
        stuck = f.exchange(EXERCISE, epoch, [operation(28 + expected, "a", expected)], cursor=4)
        assert stuck["receipts"][0]["disposition"] == "tombstoned" and stuck["records"] == []
    retry_old = f.exchange(EXERCISE, epoch, [first], cursor=0)
    assert retry_old["receipts"][0]["record_revision"] == 1
    assert retry_old["records"][-1] == removed["records"][0]
    assert f.exchange(EXERCISE, bob["consent_epoch"], actor=BOB)["records"] == []
    f.passed("concurrent_cas_tombstones_stick_and_reinstall_replay")
    return epoch, key["key_material"], bob["consent_epoch"]


def consent_checks(f, exercise_epoch, exercise_key, bob_epoch):
    required = ("42501", "diary_water_progress_consent_required")
    f.set_consent(WATER, True, 0, error=required)
    f.progress(True)
    water = f.set_consent(WATER, True, 0)
    epoch = water["consent_epoch"]
    water_key = f.key(WATER, epoch)["key_material"]
    assert water_key != exercise_key
    f.exchange(WATER, epoch, [operation(40, "a")])
    assert len(f.exchange(WATER, epoch)["records"]) == 1
    assert len(f.exchange(EXERCISE, exercise_epoch)["records"]) == 2
    f.progress(False)
    f.key(WATER, epoch, error=required)
    f.exchange(WATER, epoch, error=required)
    assert f.key(EXERCISE, exercise_epoch)["key_material"] == exercise_key
    f.progress(True)
    f.key(WATER, epoch, error=required)
    f.exchange(WATER, epoch, error=required)
    f.set_consent(WATER, True, 1, error=("40001", "diary_event_consent_conflict"))
    f.execute("select bil_diary_events_private.purge_stale_water(10);", actor=ALICE,
              error=("42501", "permission denied"))
    assert f.value("bil_diary_events_private.purge_stale_water(10)") == 1
    assert f.value("bil_diary_events_private.purge_stale_water(10)") == 0
    assert f.value("count(*) from vault.secrets") == 2
    retired = f.state(WATER)
    assert retired["consent_revision"] == 2 and not retired["granted"]
    fresh = f.set_consent(WATER, True, 2)
    assert fresh["consent_epoch"] != epoch
    assert f.key(WATER, fresh["consent_epoch"])["key_material"] != water_key
    assert not f.exchange(WATER, fresh["consent_epoch"])["records"]
    f.passed("water_legacy_revocation_regrant_and_private_cleanup")

    # A same-timestamp, newer-policy denial wins over the granted v1 receipt.
    f.execute(f"""
    insert into public.bil_consent_receipts(user_id,purpose,policy_version,granted,recorded_at)
    select user_id,purpose,'2',false,recorded_at from public.bil_consent_receipts
    where user_id='{ALICE}' and purpose='cloud_sync' and policy_version='1';
    """)
    f.exchange(WATER, fresh["consent_epoch"], error=required)
    assert not f.state(WATER)["granted"]
    assert f.value("count(*) from vault.secrets") == 2
    f.passed("water_same_timestamp_denial_and_immediate_state_purge")

    ended = f.set_consent(EXERCISE, False, 1)
    assert not ended["granted"] and ended["consent_revision"] == 2
    assert f.set_consent(EXERCISE, False, 2) == ended
    f.exchange(EXERCISE, exercise_epoch, error=("42501", "diary_event_consent_required"))
    assert f.value("count(*) from vault.secrets") == 1
    f.set_consent(EXERCISE, True, 0, error=("40001", "diary_event_consent_conflict"))
    fresh_exercise = f.set_consent(EXERCISE, True, 2)
    fresh_epoch = fresh_exercise["consent_epoch"]
    assert f.key(EXERCISE, fresh_epoch)["key_material"] != exercise_key
    f.exchange(EXERCISE, fresh_epoch, [operation(60, "f")])
    f.execute(f"delete from auth.users where id='{ALICE}';")
    assert f.value(f"count(*) from bil_diary_events_private.grants where owner_id='{ALICE}'") == 0
    assert f.value(f"count(*) from bil_diary_events_private.event_records where owner_id='{ALICE}'") == 0
    assert f.value(f"count(*) from bil_diary_events_private.operations where owner_id='{ALICE}'") == 0
    assert f.value("count(*) from vault.secrets") == 1
    assert f.key(EXERCISE, bob_epoch, actor=BOB)["consent_epoch"] == bob_epoch
    f.passed("scope_revoke_and_account_delete_purge_only_own_vault_and_rows")


def account_deletion_during_first_key(f):
    charlie = user(4)
    f.execute(f"insert into auth.users values ('{charlie}');")
    epoch = f.set_consent(EXERCISE, True, 0, actor=charlie)["consent_epoch"]
    existing_vault_keys = f.value("count(*) from vault.secrets")
    with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
        deletion = pool.submit(f.execute, f"""
            set application_name = 'bil_d00_fixture_delete_race';
            begin;
            delete from auth.users where id='{charlie}';
            select pg_sleep(1.5);
            commit;
        """)
        deadline = time.monotonic() + 4
        while not f.value("to_json(exists(select 1 from pg_stat_activity where "
                          "application_name='bil_d00_fixture_delete_race' and wait_event='PgSleep'))"):
            if deletion.done() or time.monotonic() > deadline:
                raise RuntimeError("Could not establish the fixture's blocked deletion window")
            time.sleep(0.01)
        f.key(EXERCISE, epoch, actor=charlie, error=("42501", "diary_event_consent_required"))
        deletion.result()
    assert f.value(f"count(*) from bil_diary_events_private.grants where owner_id='{charlie}'") == 0
    assert f.value("count(*) from vault.secrets") == existing_vault_keys
    f.passed("concurrent_account_deletion_cannot_orphan_new_scope_key")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--psql", type=Path, required=True)
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--data-dir", type=Path, required=True)
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[2]
    migrations = list((repo / "supabase/migrations").glob("*_bil_diary_event_sync_v1.sql"))
    if len(migrations) != 1:
        raise RuntimeError("Expected one CLI-generated D00 migration")
    fixture = Fixture(args.psql, args.port, args.data_dir)
    if not re.fullmatch(r"bil_d00_event_v1_[0-9]{20}", fixture.database):
        raise RuntimeError("Invalid synthetic database name")
    fixture.execute(f"create database {fixture.database};", database="postgres")
    try:
        seed(fixture, migrations[0], repo)
        consent_checks(fixture, *exercise_checks(fixture))
        account_deletion_during_first_key(fixture)
    finally:
        fixture.execute(f"drop database {fixture.database};", database="postgres")
    print(json.dumps({
        "result": "PASS", "cases": len(fixture.results), "migration": migrations[0].name,
        "migration_sha256": hashlib.sha256(migrations[0].read_bytes()).hexdigest(),
        "vault": "synthetic_fixture", "database_removed": True,
    }), flush=True)


if __name__ == "__main__":
    main()
