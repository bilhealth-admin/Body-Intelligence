import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import {
  assertEquals,
  assertNotEquals,
  assertRejects,
} from "jsr:@std/assert@1.0.14";

const owner = "25cc0000-0000-4000-8000-000000000001";
const other = "25cc0000-0000-4000-8000-000000000002";
const operations = [
  "25cc0000-0000-4000-8000-000000000101",
  "25cc0000-0000-4000-8000-000000000102",
  "25cc0000-0000-4000-8000-000000000103",
];
const opaque = {
  _bil_cipher_v: 1,
  alg: "A256GCM",
  nonce: "a".repeat(16),
  ciphertext: "b".repeat(32),
};

type State = {
  protocol_version: number;
  scope: string;
  consent_policy_version: string;
  granted: boolean;
  consent_revision: number;
  consent_epoch: string | null;
  record_revision: number;
  payload: typeof opaque | null;
};
type Role = "anon" | "authenticated" | "service_role";

async function as(
  db: PGlite,
  role: Role,
  id: string | null,
  anonymous = false,
) {
  await db.exec("reset role");
  await db.query(
    "select set_config('request.jwt.claims', $1, false)",
    [JSON.stringify({ role, sub: id, is_anonymous: anonymous })],
  );
  await db.exec("set role " + role);
}

async function result<T>(db: PGlite, sql: string, params: unknown[] = []) {
  return (await db.query<{ result: T }>(sql, params)).rows[0].result;
}

function read(db: PGlite) {
  return result<State>(
    db,
    "select public.bil_diary_day_policy_state_v1() as result",
  );
}

function consent(
  db: PGlite,
  granted: boolean,
  revision: number,
  version = "1",
) {
  return result<State>(
    db,
    "select public.bil_record_diary_day_policy_consent_v1($1,$2,$3) as result",
    [granted, version, revision],
  );
}

function write(
  db: PGlite,
  epoch: string | null,
  operation: string,
  revision: number,
  payload: unknown = opaque,
) {
  return result<{ record_revision: number }>(
    db,
    "select public.bil_write_diary_day_policy_v1($1,$2,$3,$4::jsonb) as result",
    [epoch, operation, revision, JSON.stringify(payload)],
  );
}

async function denied(callback: () => Promise<unknown>, code: string) {
  const error = await assertRejects(callback);
  assertEquals((error as { code?: string }).code, code);
}

Deno.test("independent diary policy backup fences consent and writes by owner and revision", async (t) => {
  const db = new PGlite();
  try {
    // No nutrition, goal, health, or device tables are part of this fixture.
    await db.exec(
      "create role anon; create role authenticated; create role service_role;" +
        "create schema auth; create table auth.users (id uuid primary key);" +
        "create function auth.jwt() returns jsonb language sql stable as $$ " +
        "select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;" +
        "create function auth.uid() returns uuid language sql stable as $$ " +
        "select (auth.jwt()->>'sub')::uuid $$;" +
        "grant usage on schema auth to anon, authenticated, service_role;",
    );
    await db.exec(
      await Deno.readTextFile(
        new URL(
          "../migrations/20261203003326_bil_diary_day_policy_backup_v1.sql",
          import.meta.url,
        ),
      ),
    );
    await db.query("insert into auth.users (id) values ($1), ($2)", [
      owner,
      other,
    ]);

    const empty: State = {
      protocol_version: 1,
      scope: "diary_day_policy",
      consent_policy_version: "1",
      granted: false,
      consent_revision: 0,
      consent_epoch: null,
      record_revision: 0,
      payload: null,
    };
    let epoch: string | null = null;

    await t.step(
      "no unauthenticated, guest, service, or direct-table access",
      async () => {
        await as(db, "anon", null);
        await denied(() => read(db), "42501");
        await as(db, "service_role", owner);
        await denied(() => read(db), "42501");
        await as(db, "authenticated", owner, true);
        await denied(() => consent(db, true, 0), "42501");
        await as(db, "authenticated", owner);
        await denied(
          () => db.exec("select payload from bil_diary_policy_private.state"),
          "42501",
        );
        await denied(
          () => db.exec("delete from bil_diary_policy_private.operations"),
          "42501",
        );
        assertEquals(await read(db), empty);
        await denied(() => write(db, null, operations[0], 0), "42501");
        await denied(() => consent(db, true, 0, "unsupported"), "22023");
      },
    );

    await t.step(
      "consented serial CAS accepts exact replay and rejects unsealed or stale writes",
      async () => {
        const granted = await consent(db, true, 0);
        epoch = granted.consent_epoch;
        assertEquals(granted.granted, true);
        assertNotEquals(epoch, null);
        assertEquals(granted.consent_revision, 1);
        assertEquals(await consent(db, true, 1), granted);
        await denied(() => consent(db, false, 0), "40001");
        for (
          const bad of [
            { zoneId: "America/New_York", cutoffMinutes: 240 },
            { ...opaque, rawSleep: "synthetic" },
            { ...opaque, nonce: "bad" },
            { ...opaque, ciphertext: "b".repeat(1028) },
            [],
          ]
        ) {
          await denied(() => write(db, epoch, operations[0], 0, bad), "22023");
        }
        assertEquals(await read(db), granted);
        assertEquals(await write(db, epoch, operations[0], 0), {
          record_revision: 1,
        });
        const updated = { ...opaque, ciphertext: "c".repeat(32) };
        assertEquals(await write(db, epoch, operations[1], 1, updated), {
          record_revision: 2,
        });
        assertEquals(await write(db, epoch, operations[0], 0), {
          record_revision: 1,
        });
        await denied(
          () => write(db, epoch, operations[0], 0, updated),
          "22023",
        );
        await denied(() => write(db, epoch, operations[0], 1), "22023");
        await denied(() => write(db, epoch, operations[2], 0), "40001");
        assertEquals((await read(db)).payload, updated);
      },
    );

    await t.step(
      "another owner cannot use an epoch or read the ciphertext",
      async () => {
        await as(db, "authenticated", other);
        assertEquals(await read(db), empty);
        const otherConsent = await consent(db, true, 0);
        await denied(() => write(db, epoch, operations[0], 0), "42501");
        assertEquals((await read(db)).payload, null);
        assertEquals(
          await write(db, otherConsent.consent_epoch, operations[0], 0),
          {
            record_revision: 1,
          },
        );
        await as(db, "authenticated", owner);
        assertEquals((await read(db)).record_revision, 2);
      },
    );

    await t.step(
      "revocation purges payload and replay receipts, including across re-grant",
      async () => {
        const revoked = await consent(db, false, 1);
        assertEquals(revoked, { ...empty, consent_revision: 2 });
        await denied(() => write(db, epoch, operations[0], 0), "42501");
        await denied(() => consent(db, true, 0), "40001");
        await db.exec("reset role");
        assertEquals(
          await result<string>(
            db,
            "select count(*)::text as result from bil_diary_policy_private.operations where owner_id=$1",
            [owner],
          ),
          "0",
        );
        await as(db, "authenticated", owner);
        const again = await consent(db, true, 2);
        assertNotEquals(again.consent_epoch, epoch);
        assertEquals(again.payload, null);
        assertEquals(again.record_revision, 0);
        await denied(() => write(db, epoch, operations[0], 0), "42501");
      },
    );
  } finally {
    await db.close();
  }
});
