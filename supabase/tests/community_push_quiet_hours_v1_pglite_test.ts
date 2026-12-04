import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import {
  assert,
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

const owner = "31000000-0000-4000-8000-000000000001";
const other = "31000000-0000-4000-8000-000000000002";
const utc = "31000000-0000-4000-8000-000000000011";
const tokyo = "31000000-0000-4000-8000-000000000012";
const invalid = "31000000-0000-4000-8000-000000000013";
const optedOut = "31000000-0000-4000-8000-000000000014";
const nonOwner = "31000000-0000-4000-8000-000000000015";
const firstToken = "synthetic-device-token-UTC";
const baseline = Deno.env.get("BIL_D31_BASELINE_MIGRATIONS")?.replace(
  /[\\/]$/,
  "",
);
const dispatcher = Deno.env.get("BIL_D31_DISPATCHER_URL");
const migration = "20261204052038_bil_community_push_quiet_hours_v1.sql";
const getRpc =
  "select public.bil_get_my_community_push_quiet_hours_v1() as settings";
const setRpc =
  "select public.bil_set_my_community_push_quiet_hours_v1($1,$2,$3,$4) as settings";
const defaults = {
  enabled: false,
  start_minute: 1320,
  end_minute: 420,
  revision: 0,
};

const file = (name: string) =>
  Deno.readTextFile(
    baseline
      ? baseline + "/" + name + ".sql"
      : new URL("../migrations/" + name + ".sql", import.meta.url),
  );
function cut(sql: string, start: string, end: string) {
  const a = sql.indexOf(start);
  const b = sql.indexOf(end, a + start.length);
  assert(a >= 0 && b > a, "exact historical SQL extract missing: " + start);
  return sql.slice(a, b);
}
function declaration(sql: string, name: string) {
  const match = sql.match(
    new RegExp(
      "^create table if not exists public\\." + name + " \\(\\n[\\s\\S]*?^\\);",
      "mi",
    ),
  );
  assert(match, "exact historical table missing: " + name);
  return match[0];
}

async function fixture() {
  const db = new PGlite();
  const [cloud, codes, ledger, attention, categories, quiet] = await Promise
    .all([
      file("202608040002_bil_community_cloud_completion"),
      file("20260831151527_ai_coach_admin_global_individual_reset"),
      file("20260904040000_push_delivery_idempotency"),
      file("20261003014554_community_friend_acceptance_attention_push_v2"),
      file("20261004094021_notification_delivery_preferences_authority_v1"),
      Deno.readTextFile(new URL("../migrations/" + migration, import.meta.url)),
    ]);
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema private; create schema auth; create schema extensions;
    create table auth.users (id uuid primary key);
    create function auth.jwt() returns jsonb language sql stable as $$
      select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
    $$;
    create function auth.uid() returns uuid language sql stable as $$
      select (auth.jwt()->>'sub')::uuid
    $$;
    grant usage on schema auth to authenticated;

    -- PGlite fixture adapter for the exact registration function's SHA-256 dependency.
    create function extensions.digest(p_value text, p_algorithm text)
    returns bytea language sql immutable strict as $$
      select case when p_algorithm = 'sha256' then pg_catalog.sha256(convert_to(p_value, 'UTF8')) end
    $$;
    insert into auth.users values ('${owner}'), ('${other}');
    create table public.bil_friendships (id uuid primary key);
    ${declaration(cloud, "bil_push_outbox")}
    ${declaration(cloud, "bil_push_device_tokens")}
    ${
    cut(
      codes,
      "alter table public.bil_push_outbox\n  add column if not exists copy_key text,",
      "create unique index",
    )
  }
    ${
    cut(
      attention,
      "alter table public.bil_push_device_tokens\n  add column if not exists message_enabled",
      "create or replace function public.bil_register_push_token_v2",
    )
  }
    ${
    cut(
      attention,
      "create table if not exists public.bil_community_notifications",
      "create or replace function public.bil_list_community_notifications",
    )
  }
    ${ledger}
    ${
    cut(
      attention,
      "create or replace function public.bil_finalize_push_outbox",
      "do $publication$",
    )
  }
    ${categories}
    ${quiet}
  `);
  return db;
}

Deno.test("D31 quiet hours runs against the historical PostgreSQL push ledger contract", async (context) => {
  const db = await fixture();
  const one = async <T>(query: string, args: unknown[] = []) => {
    const rows = (await db.query<T>(query, args)).rows;
    assertEquals(rows.length, 1);
    return rows[0];
  };
  const auth = async (identity: string | null, isAnonymous = false) => {
    await db.exec("reset role; set role authenticated");
    await db.query("select set_config('request.jwt.claims',$1,false)", [
      JSON.stringify(
        identity === null ? {} : { sub: identity, is_anonymous: isAnonymous },
      ),
    ]);
  };
  const asService = () => db.exec("reset role; set role service_role");
  const reset = () => db.exec("reset role");
  const set = async (
    enabled: boolean,
    start: number,
    end: number,
    revision: number,
  ) =>
    (await one<{ settings: typeof defaults }>(setRpc, [
      enabled,
      start,
      end,
      revision,
    ])).settings;
  const get = async () =>
    (await one<{ settings: typeof defaults }>(getRpc)).settings;
  const error = async (query: string, values: unknown[], code: string) => {
    const rejected = await assertRejects(() => db.query(query, values));
    assertEquals((rejected as { code?: string }).code, code);
  };
  const outbox = async (
    category: string,
    recipient = owner,
    copyKey: string | null = null,
  ) => {
    await reset();
    return (await one<{ id: string }>(
      "insert into public.bil_push_outbox(recipient_id,category,copy_key) values($1,$2,$3) returning id",
      [recipient, category, copyKey],
    )).id;
  };
  const claim = async (id: string) => {
    await asService();
    return (await db.query<
      {
        device_token_id: string;
        delivery_key: string;
        sensitive_preview_allowed: boolean;
      }
    >(
      "select * from public.bil_claim_push_deliveries($1,60)",
      [id],
    )).rows;
  };
  const settle = async (id: string) => {
    await asService();
    return (await one<{ value: Record<string, unknown> }>(
      "select public.bil_finalize_push_outbox($1) as value",
      [id],
    )).value;
  };
  const record = async (
    id: string,
    token: string,
    ok: boolean,
    drop = false,
  ) => {
    await asService();
    await db.query(
      "select public.bil_record_push_delivery_result($1,$2,$3,$4,$5)",
      [
        id,
        token,
        ok,
        ok ? null : "provider_410",
        drop,
      ],
    );
  };
  const configUTC = async (enabled: boolean, quietNow: boolean) => {
    await auth(owner);
    const { revision } = await get();
    const min = new Date().getUTCHours() * 60 + new Date().getUTCMinutes();
    const shift = quietNow ? 0 : 360;
    await set(
      enabled,
      (min + 1440 + shift - 30) % 1440,
      (min + shift + 30) % 1440,
      revision,
    );
  };
  const tokenRows = async (id: string) => {
    await reset();
    return (await db.query<
      {
        device_token_id: string;
        quiet_hours_suppressed: boolean;
        attempt_count: number;
      }
    >(
      "select device_token_id,quiet_hours_suppressed,attempt_count from public.bil_push_delivery_attempts where outbox_id=$1 order by device_token_id",
      [id],
    )).rows;
  };
  try {
    await context.step(
      "owner defaults, input validation, CAS and anonymous/raw-table denial",
      async () => {
        await auth(owner);
        assertEquals(await get(), defaults);
        for (
          const args of [
            [true, -1, 420, 0],
            [true, 1320, 1440, 0],
            [true, 500, 500, 0],
            [null, 1320, 420, 0],
            [true, null, 420, 0],
            [true, 1320, 420, null],
            [true, 1320, 420, -1],
          ]
        ) {
          await error(setRpc, args, "22023");
        }
        assertEquals(await set(true, 1320, 420, 0), {
          ...defaults,
          enabled: true,
          revision: 1,
        });
        assertEquals((await set(true, 1320, 420, 1)).revision, 1);
        await error(setRpc, [false, 1320, 420, 0], "40001");
        assertEquals((await set(false, 500, 500, 1)).revision, 2);
        await auth(other);
        assertEquals(await get(), defaults);
        await error(
          "select * from private.bil_community_push_quiet_hours_v1",
          [],
          "42501",
        );
        await error(
          "select * from public.bil_claim_push_deliveries(null,60)",
          [],
          "42501",
        );
        await auth(owner, true);
        await error(getRpc, [], "42501");
        await error(setRpc, [false, 1320, 420, 2], "42501");
        await auth(null);
        await error(getRpc, [], "42501");
        await db.exec("reset role; set role anon");
        await error(getRpc, [], "42501");
        await asService();
        await error(setRpc, [true, 1320, 420, 2], "42501");
        await error(
          "select * from private.bil_community_push_quiet_hours_v1",
          [],
          "42501",
        );
        await reset();
        const { acl } = await one<{ acl: boolean }>(
          "select not has_function_privilege('authenticated','private.bil_community_push_is_quiet_v1(text,integer,integer,timestamptz)','execute') as acl",
        );
        assert(acl);
      },
    );

    await context.step(
      "zone validation, start inclusive/end exclusive, midnight, daytime and IANA DST",
      async () => {
        for (
          const [zone, start, end, when, expected] of [
            ["UTC", 1320, 420, "2026-06-20T21:59:59Z", false],
            ["UTC", 1320, 420, "2026-06-20T22:00:00Z", true],
            ["UTC", 1320, 420, "2026-06-21T00:00:00Z", true],
            ["UTC", 1320, 420, "2026-06-21T06:59:59Z", true],
            ["UTC", 1320, 420, "2026-06-21T07:00:00Z", false],
            ["Europe/Berlin", 540, 1020, "2026-01-10T08:00:00Z", true],
            ["Europe/Berlin", 540, 1020, "2026-01-10T16:00:00Z", false],
            ["America/New_York", 180, 240, "2026-03-08T06:30:00Z", false],
            ["America/New_York", 180, 240, "2026-03-08T07:30:00Z", true],
            ["America/New_York", 60, 120, "2026-11-01T05:30:00Z", true],
            ["America/New_York", 60, 120, "2026-11-01T06:30:00Z", true],
            ["unknown/zone", 60, 120, "2026-11-01T06:30:00Z", true],
            ["+04", 60, 120, "2026-11-01T06:30:00Z", true],
            ["localtime", 60, 120, "2026-11-01T06:30:00Z", true],
          ]
        ) {
          const { quiet } = await one<{ quiet: boolean }>(
            "select private.bil_community_push_is_quiet_v1($1,$2,$3,$4) as quiet",
            [zone, start, end, when],
          );
          assertEquals(quiet, expected, String(zone) + " " + when);
        }
      },
    );

    await reset();
    for (
      const [id, user, token, platform, zone, allowed, sensitive] of [
        [utc, owner, firstToken, "apns", "UTC", true, false],
        [
          tokyo,
          owner,
          "synthetic-device-token-Tokyo",
          "fcm",
          "Asia/Tokyo",
          true,
          true,
        ],
        [
          invalid,
          owner,
          "synthetic-device-token-Invalid",
          "fcm",
          "Bad/Zone",
          true,
          false,
        ],
        [
          optedOut,
          owner,
          "synthetic-device-token-OptedOut",
          "apns",
          "UTC",
          false,
          false,
        ],
        [
          nonOwner,
          other,
          "synthetic-device-token-Other",
          "apns",
          "UTC",
          true,
          false,
        ],
      ]
    ) {
      await db.query(
        `
        insert into public.bil_push_device_tokens(
          id,user_id,token_ciphertext,token_fingerprint,platform,timezone,
          message_enabled,friend_request_enabled,friend_accepted_enabled,sensitive_preview_allowed
        ) values($1,$2,$3,encode(extensions.digest($3,'sha256'),'hex'),$4,$5,$6,$6,$6,$7)
      `,
        [id, user, token, platform, zone, allowed, sensitive],
      );
    }

    await context.step(
      "mixed devices, owner/category/consent gates and intentional terminal preservation",
      async () => {
        await configUTC(true, true);
        const id = await outbox("message");
        const selected = await claim(id);
        assertEquals(selected.map(({ device_token_id }) => device_token_id), [
          tokyo,
        ]);
        assertEquals(selected[0].delivery_key, id + ":" + tokyo);
        assertEquals(selected[0].sensitive_preview_allowed, true);
        assertEquals(await tokenRows(id), [
          {
            device_token_id: utc,
            quiet_hours_suppressed: true,
            attempt_count: 0,
          },
          {
            device_token_id: tokyo,
            quiet_hours_suppressed: false,
            attempt_count: 1,
          },
          {
            device_token_id: invalid,
            quiet_hours_suppressed: true,
            attempt_count: 0,
          },
        ]);
        assertEquals(await claim(id), []);
        await record(id, tokyo, true);
        assertEquals(await settle(id), {
          finalized: true,
          reason: "delivered",
          delivered: 1,
          terminal: 2,
          expected: 3,
        });
        await configUTC(false, false);
        await record(id, utc, false, true);
        await record(id, invalid, true);
        assertEquals(await claim(id), []);
        assertEquals(
          (await tokenRows(id)).filter((t) => t.quiet_hours_suppressed).length,
          2,
        );
        assertEquals(
          (await one<{ amount: number }>(
            "select count(*)::integer as amount from public.bil_push_device_tokens where id in ($1,$2) and enabled",
            [utc, invalid],
          )).amount,
          2,
        );
      },
    );

    await context.step(
      "pending backoff settles quiet while a real terminal provider failure remains a failure",
      async () => {
        await configUTC(true, true);
        const event = await outbox("friend_request");
        await db.query(
          "insert into public.bil_push_delivery_attempts(outbox_id,device_token_id,attempt_count,next_attempt_at,failure_code) values($1,$2,2,clock_timestamp()+interval '2 hours','gateway_timeout')",
          [event, utc],
        );
        assertEquals((await claim(event)).map((t) => t.device_token_id), [
          tokyo,
        ]);
        assertEquals(
          (await tokenRows(event)).find((t) => t.device_token_id === utc),
          {
            device_token_id: utc,
            quiet_hours_suppressed: true,
            attempt_count: 2,
          },
        );
        await db.query(
          "update public.bil_push_delivery_attempts set attempt_count=5 where outbox_id=$1 and device_token_id=$2",
          [event, tokyo],
        );
        await record(event, tokyo, false);
        assertEquals(await settle(event), {
          finalized: true,
          reason: "delivery_failed",
          delivered: 0,
          terminal: 3,
          expected: 3,
        });
        await configUTC(false, false);
        assertEquals(await claim(event), []);
      },
    );

    await context.step(
      "default off, noncommunity push and another owner retain the previous dispatch contract",
      async () => {
        const id = await outbox("friend_request");
        assertEquals((await claim(id)).map((t) => t.device_token_id), [
          utc,
          tokyo,
          invalid,
        ]);
        await record(id, utc, false);
        await record(id, tokyo, true);
        await record(id, invalid, true);
        assertEquals((await settle(id)).reason, "provider_410");

        await configUTC(true, true);
        for (const category of ["account", "ai_coach"]) {
          const outside = await outbox(category);
          assertEquals((await claim(outside)).map((t) => t.device_token_id), [
            utc,
            tokyo,
            invalid,
            optedOut,
          ]);
        }
        const otherEvent = await outbox("message", other);
        assertEquals((await claim(otherEvent)).map((t) => t.device_token_id), [
          nonOwner,
        ]);
      },
    );

    await context.step(
      "timezone travel applies only to future claims; active lease and delivered device stay intact",
      async () => {
        const id = await outbox("community", owner, "friend_accepted_v1");
        await db.query(
          `
        insert into public.bil_push_delivery_attempts(outbox_id,device_token_id,attempt_count,leased_until)
        values($1,$2,1,clock_timestamp() + interval '10 minutes')
      `,
          [id, utc],
        );
        assertEquals((await claim(id)).map((t) => t.device_token_id), [tokyo]);
        await record(id, tokyo, true);
        assertEquals((await settle(id)).finalized, false);
        await reset();
        await db.query(
          "update public.bil_push_delivery_attempts set leased_until=clock_timestamp()-interval '1 second' where outbox_id=$1 and device_token_id=$2",
          [id, utc],
        );
        assertEquals(await claim(id), []);
        assertEquals((await settle(id)).reason, "delivered");
        assertEquals(
          (await tokenRows(id)).find((t) => t.device_token_id === utc),
          {
            device_token_id: utc,
            quiet_hours_suppressed: true,
            attempt_count: 1,
          },
        );
        await auth(owner);
        await db.query(
          "select public.bil_register_push_token_v2($1,'apns','Asia/Tokyo',false,true,true,true)",
          [firstToken],
        );
        const afterTravel = await outbox(
          "community",
          owner,
          "friend_accepted_v1",
        );
        assertEquals((await claim(afterTravel)).map((t) => t.device_token_id), [
          utc,
          tokyo,
        ]);
        assertEquals(await claim(id), []);
      },
    );

    await context.step(
      "all quiet is intentional, exact Edge dispatch makes zero provider calls and leaves the in-app event",
      async () => {
        await configUTC(true, true);
        const id = await outbox("friend_request");
        await db.query(
          "update public.bil_push_device_tokens set timezone='UTC' where id in ($1,$2)",
          [utc, tokyo],
        );
        await db.query(
          `
        insert into public.bil_community_notifications(recipient_id,actor_id,kind,source_key)
        values($1,$2,'friend_accepted','fixture-still-in-app-3101')
      `,
          [owner, other],
        );
        const { handler } = await import(
          dispatcher ??
            new URL(
              "../functions/community-push-dispatch/server.ts",
              import.meta.url,
            ).href
        );
        let sent = 0;
        const config: Record<string, string> = {
          BIL_INTERNAL_DISPATCH_SECRET: "synthetic-dispatch",
          SUPABASE_URL: "https://local.invalid",
          SUPABASE_SERVICE_ROLE_KEY: "synthetic-service-role",
          BIL_APNS_GATEWAY_URL: "https://local.invalid/apns",
          BIL_APNS_GATEWAY_SECRET: "synthetic-apns",
          BIL_FCM_GATEWAY_URL: "https://local.invalid/fcm",
          BIL_FCM_GATEWAY_SECRET: "synthetic-fcm",
        };
        const fakeClient = () => ({
          from: () => ({
            select: () => ({
              is: () => ({
                order: () => ({
                  limit: () =>
                    Promise.resolve({
                      data: [{
                        id,
                        recipient_id: owner,
                        category: "friend_request",
                      }],
                      error: null,
                    }),
                }),
              }),
            }),
          }),
          rpc: async (name: string, args: Record<string, unknown>) => {
            switch (name) {
              case "bil_quarantine_stale_push_outbox":
                return { data: 0, error: null };
              case "bil_suppress_web_only_mobile_push_v1":
                return { data: false, error: null };
              case "bil_claim_push_deliveries":
                assertEquals(args, { p_outbox_id: id, p_lease_seconds: 60 });
                return { data: await claim(id), error: null };
              case "bil_finalize_push_outbox":
                assertEquals(await settle(id), {
                  finalized: true,
                  reason: "quiet_hours_suppressed",
                  delivered: 0,
                  terminal: 3,
                  expected: 3,
                });
                return { data: null, error: null };
              default:
                throw new Error("unexpected dispatch RPC: " + name);
            }
          },
        });
        const response = await handler(
          new Request("https://local.invalid/push", {
            method: "POST",
            headers: {
              "x-bil-dispatch-secret": config.BIL_INTERNAL_DISPATCH_SECRET,
            },
          }),
          {
            env: (name: string) => config[name],
            client: fakeClient,
            fetch: () => {
              sent += 1;
              throw new Error(
                "no provider call is allowed for the intentional skips",
              );
            },
          },
        );
        assertEquals(response.status, 200);
        assertEquals(await response.json(), {
          processed: 1,
          delivered: 0,
          failed: 0,
          suppressed: 0,
        });
        assertEquals(sent, 0);
        await reset();
        assertEquals(
          await one<{ failure_code: null; dispatched: boolean }>(
            "select failure_code,dispatched_at is not null as dispatched from public.bil_push_outbox where id=$1",
            [id],
          ),
          { failure_code: null, dispatched: true },
        );
        await auth(owner);
        assertEquals(
          (await one<{ amount: number }>(
            "select count(*)::integer as amount from public.bil_community_notifications",
          )).amount,
          1,
        );
        await auth(other);
        assertEquals(
          (await one<{ amount: number }>(
            "select count(*)::integer as amount from public.bil_community_notifications",
          )).amount,
          0,
        );
        await configUTC(false, false);
        assertEquals(await claim(id), []);
      },
    );
  } finally {
    await db.close();
  }
});
