import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import {
  assert,
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

const owner = "25120000-0000-4000-8000-000000000001";
const other = "25120000-0000-4000-8000-000000000002";
const ownerDevice = "25120000-0000-4000-8000-000000000011";
const ownerSecondDevice = "25120000-0000-4000-8000-000000000012";
const otherDevice = "25120000-0000-4000-8000-000000000013";
const fingerprint = "a".repeat(64);
const secondFingerprint = "b".repeat(64);
const otherFingerprint = "c".repeat(64);

const sqlFile = (name: string) =>
  Deno.readTextFile(new URL(`../migrations/${name}.sql`, import.meta.url));

function tableFrom(source: string, name: string): string {
  const table = source.match(
    new RegExp(
      `^create table if not exists public\\.${name} \\(\\n[\\s\\S]*?^\\);`,
      "m",
    ),
  );
  assert(table, `production table definition missing: ${name}`);
  return table[0];
}

async function fixture() {
  const db = new PGlite();
  const [cloud, ledger, migration] = await Promise.all([
    sqlFile("202608040002_bil_community_cloud_completion"),
    sqlFile("20260904040000_push_delivery_idempotency"),
    sqlFile("20261203105823_bil_community_push_tap_recipient_v1"),
  ]);
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema private; create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.jwt() returns jsonb language sql stable as $$
      select nullif(current_setting('request.jwt.claims', true), '')::jsonb
    $$;
    create function auth.uid() returns uuid language sql stable as $$
      select (auth.jwt()->>'sub')::uuid
    $$;
    grant usage on schema auth to authenticated;
    insert into auth.users values ('${owner}'), ('${other}');
    ${tableFrom(cloud, "bil_push_device_tokens")}
    ${tableFrom(cloud, "bil_push_outbox")}
    ${tableFrom(ledger, "bil_push_delivery_attempts")}
    alter table public.bil_push_outbox enable row level security;
    alter table public.bil_push_device_tokens enable row level security;
    alter table public.bil_push_delivery_attempts enable row level security;
    revoke all on public.bil_push_outbox, public.bil_push_device_tokens,
      public.bil_push_delivery_attempts from public, anon, authenticated, service_role;
    insert into public.bil_push_device_tokens
      (id,user_id,token_ciphertext,token_fingerprint,platform)
    values
      ('${ownerDevice}','${owner}','fixture token A1','${fingerprint}','fcm'),
      ('${ownerSecondDevice}','${owner}','fixture token A2','${secondFingerprint}','apns'),
      ('${otherDevice}','${other}','fixture token B1','${otherFingerprint}','fcm');
  `);
  await db.exec(migration);

  async function createEvent(
    deepLink: string | null,
    {
      recipient = owner,
      device = ownerDevice,
      category = "community",
      ageHours = 1,
      deliveryOffsetHours = 0,
      delivered = true,
      failure = null as string | null,
    } = {},
  ): Promise<string> {
    const id = crypto.randomUUID();
    await db.query(
      `insert into public.bil_push_outbox
      (id,recipient_id,category,body,deep_link,created_at,failure_code)
      values($1,$2,$3,'Synthetic private body',$4,
        statement_timestamp()-make_interval(hours=>$5),$6)`,
      [id, recipient, category, deepLink, ageHours, failure],
    );
    await db.query(
      `insert into public.bil_push_delivery_attempts
      (outbox_id,device_token_id,attempt_count,delivered_at)
      values($1,$2,1, case when $3::bool then
        statement_timestamp()+make_interval(hours=>$4) else null end)`,
      [id, device, delivered, deliveryOffsetHours],
    );
    return id;
  }

  async function asRole<T>(
    role: "anon" | "authenticated" | "service_role",
    claims: Record<string, unknown>,
    action: () => Promise<T>,
  ): Promise<T> {
    await db.query("select set_config('request.jwt.claims',$1,false)", [
      JSON.stringify(claims),
    ]);
    await db.exec(`set role ${role}`);
    try {
      return await action();
    } finally {
      await db.exec("reset role");
    }
  }

  function resolve(
    id: string | null,
    deviceFingerprint: string | null = fingerprint,
    claims: Record<string, unknown> = { sub: owner },
    role: "anon" | "authenticated" | "service_role" = "authenticated",
  ): Promise<string | null> {
    return asRole(
      role,
      claims,
      async () =>
        (await db.query<{ link: string | null }>(
          "select public.bil_resolve_my_community_push_tap_v1($1,$2) as link",
          [id, deviceFingerprint],
        )).rows[0].link,
    );
  }

  return { db, createEvent, resolve, asRole };
}

Deno.test("only an eligible recipient and delivered device gets the database-owned route", async () => {
  const x = await fixture();
  try {
    const link = `bil://community/chat/${other}`;
    const id = await x.createEvent(link, {
      category: "message",
      failure: "partial_delivery",
    });
    assertEquals(await x.resolve(id), link);
    assertEquals(await x.resolve(id, secondFingerprint), null);
    assertEquals(await x.resolve(id, fingerprint, { sub: other }), null);
    assertEquals(await x.resolve(id, otherFingerprint, { sub: other }), null);
    assertEquals(await x.resolve(id, fingerprint, {}), null);
    assertEquals(
      await x.resolve(id, fingerprint, { sub: owner, is_anonymous: true }),
      null,
    );
    assertEquals(await x.resolve(id, null), null);
    assertEquals(await x.resolve(id, "A".repeat(64)), null);
    assertEquals(await x.resolve(id, fingerprint + "\n"), null);
    assertEquals(await x.resolve(null), null);
    assertEquals(await x.resolve(crypto.randomUUID()), null);

    const second = await x.createEvent(link, { device: ownerSecondDevice });
    assertEquals(await x.resolve(second, secondFingerprint), link);
    assertEquals(await x.resolve(second), null);
  } finally {
    await x.db.close();
  }
});

Deno.test("pending, retired, expired, future or disabled deliveries cannot resolve", async () => {
  const x = await fixture();
  try {
    const link = "bil://community/notifications";
    for (
      const event of [
        { delivered: false },
        { ageHours: 73 },
        { ageHours: 72 },
        { ageHours: -1 },
        { deliveryOffsetHours: 1 },
        { deliveryOffsetHours: -2 },
        { failure: "stale_before_push_activation" },
        { failure: "stale_delivery_window_expired" },
        { failure: "web_only_destination" },
      ]
    ) {
      assertEquals(await x.resolve(await x.createEvent(link, event)), null);
    }
    const id = await x.createEvent(link);
    assertEquals(await x.resolve(id), link);
    await x.db.query(
      `update public.bil_push_device_tokens
      set enabled=false where id=$1`,
      [ownerDevice],
    );
    assertEquals(await x.resolve(id), null);
    await x.db.query(
      `update public.bil_push_device_tokens
      set user_id=$2, enabled=true where id=$1`,
      [ownerDevice, other],
    );
    assertEquals(await x.resolve(id), null);
    assertEquals(await x.resolve(id, fingerprint, { sub: other }), null);
  } finally {
    await x.db.close();
  }
});

Deno.test("canonical social destinations only, including the private post review receipt", async () => {
  const x = await fixture();
  try {
    for (
      const link of [
        "bil://community",
        "bil://community/connections",
        "bil://community/messages",
        "bil://community/notifications",
        `bil://community/post/${other}`,
        `bil://community/content/${other}?comment=${owner}`,
      ]
    ) {
      assertEquals(await x.resolve(await x.createEvent(link)), link);
    }
    for (
      const link of [
        null,
        "bil://settings/ai-coach",
        "bil://community/moderation",
        "bil://community/food-review",
        "bil://community/invite/0123456789",
        `bil://community/content/${other}?comment=${owner}&redirect=/`,
        `bil://community/content/${other}?comment=${owner}&comment=${other}`,
        `bil://community/content/${other}#fragment`,
        `bil://community/post/not-a-uuid`,
        `bil://community/post/${other}/`,
      ]
    ) {
      assertEquals(await x.resolve(await x.createEvent(link)), null);
    }
    assertEquals(
      await x.resolve(
        await x.createEvent("bil://community", {
          category: "account",
        }),
      ),
      null,
    );
  } finally {
    await x.db.close();
  }
});

Deno.test("RPC is authenticated-only and cannot expose or mutate protected tables", async () => {
  const x = await fixture();
  try {
    const id = await x.createEvent("bil://community/connections");
    for (const role of ["anon", "service_role"] as const) {
      await assertRejects(
        () => x.resolve(id, fingerprint, { sub: owner }, role),
        Error,
        "permission denied",
      );
    }
    for (
      const table of [
        "bil_push_device_tokens",
        "bil_push_outbox",
        "bil_push_delivery_attempts",
      ]
    ) {
      await assertRejects(
        () =>
          x.asRole(
            "authenticated",
            { sub: owner },
            () => x.db.query(`select * from public.${table}`),
          ),
        Error,
        "permission denied",
      );
    }
    await assertRejects(
      () =>
        x.asRole("authenticated", { sub: owner }, () =>
          x.db.query(
            "select private.bil_resolve_my_community_push_tap_v1($1,$2)",
            [
              id,
              fingerprint,
            ],
          )),
      Error,
      "permission denied for schema private",
    );

    const before = (await x.db.query(
      `select outbox.*,device.enabled,delivery.delivered_at
      from public.bil_push_outbox outbox
      join public.bil_push_delivery_attempts delivery on delivery.outbox_id=outbox.id
      join public.bil_push_device_tokens device on device.id=delivery.device_token_id
      where outbox.id=$1`,
      [id],
    )).rows;
    assertEquals(await x.resolve(id), "bil://community/connections");
    assertEquals(await x.resolve(id), "bil://community/connections");
    const after = (await x.db.query(
      `select outbox.*,device.enabled,delivery.delivered_at
      from public.bil_push_outbox outbox
      join public.bil_push_delivery_attempts delivery on delivery.outbox_id=outbox.id
      join public.bil_push_device_tokens device on device.id=delivery.device_token_id
      where outbox.id=$1`,
      [id],
    )).rows;
    assertEquals(after, before);
  } finally {
    await x.db.close();
  }
});
