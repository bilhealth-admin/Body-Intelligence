// deno-lint-ignore-file no-import-prefix
import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const source = new URL("../", import.meta.url);
const owner = "d0400000-0000-4000-8000-000000000001";
const other = "d0400000-0000-4000-8000-000000000002";
const writer = "synthetic-slots-writer";
const reader = "synthetic-slots-reader";
const layout = "a".repeat(64);
const meal = "b".repeat(64);
const extra = "c".repeat(64);
const vaultCurrent = "d0400000-0000-4000-8000-000000000003";
const vaultOther = "d0400000-0000-4000-8000-000000000004";
const vaultRotated = "d0400000-0000-4000-8000-000000000005";

type Role = "anon" | "authenticated" | "service_role";
type Kind = "slot_layout" | "slot_meal";
type Mutation = "set" | "clear";
type Row = {
  record_kind: Kind;
  record_id: string;
  owner_id: string;
  server_revision: number;
  change_sequence: number;
  mutation: Mutation;
  payload: { key_id: string; ciphertext: string };
};
type Receipt = {
  outcome: "accepted" | "conflict";
  replayed: boolean;
  server_revision: number;
  current_record?: Row | null;
};
type Exchange = {
  key_version: number;
  records: Row[];
  receipts: Receipt[];
  cursor: number;
  has_more: boolean;
};

async function role(
  db: PGlite,
  name: Role,
  id: string | null,
  anonymous = false,
) {
  await db.exec("reset role");
  await db.query("select set_config('request.jwt.claims', $1, false)", [
    JSON.stringify({ role: name, sub: id, is_anonymous: anonymous }),
  ]);
  await db.exec("set role " + name);
}

async function result<T>(
  db: PGlite,
  sql: string,
  values: unknown[] = [],
): Promise<T> {
  return (await db.query<{ result: T }>(sql, values)).rows[0].result;
}

function exchange(
  db: PGlite,
  device: string | null,
  key: string | null,
  operations: unknown = [],
  cursor = 0,
  limit = 100,
) {
  return result<Exchange>(
    db,
    "select public.bil_sync_custom_diary_slots_v1($1,$2,$3::jsonb,$4,$5) as result",
    [device, cursor, JSON.stringify(operations), limit, key],
  );
}

function op(
  ordinal: number,
  record_kind: Kind,
  record_id: string,
  expected_revision: number,
  key_id: string,
  mutation: Mutation = "set",
) {
  return {
    operation_id: "d0400000-0000-4000-8000-" +
      String(ordinal).padStart(12, "0"),
    record_kind,
    record_id,
    expected_revision,
    mutation,
    payload: {
      _bil_cipher_v: 1,
      alg: "A256GCM",
      key_id,
      nonce: "A".repeat(16),
      ciphertext: "CuStOmV1".repeat(4),
    },
  };
}

async function denied(
  action: () => Promise<unknown>,
  code: string,
  message: string,
) {
  const error = await assertRejects(action);
  assertEquals((error as { code?: string }).code, code);
  assert(String(error).includes(message), String(error));
}

const read = (path: string) => Deno.readTextFile(new URL(path, source));

function setBase(db: PGlite, granted: boolean) {
  return db.query("select public.bil_record_consent('cloud_sync','1',$1)", [
    granted,
  ]);
}

function setScope(db: PGlite, scope: string, granted: boolean) {
  return db.query(
    "select public.bil_record_cloud_restore_consent_v2($1,$2,'1')",
    [scope, granted],
  );
}

function oldDefinitions(db: PGlite) {
  return result<Record<string, string>>(
    db,
    "select jsonb_build_object(" +
      "'v1',pg_get_functiondef('public.bil_sync_records(text,bigint,jsonb)'::regprocedure)," +
      "'v2',pg_get_functiondef('public.bil_sync_records_v2(text,text,bigint,jsonb,integer)'::regprocedure)," +
      "'sidecar',pg_get_functiondef('public.bil_sync_nutrition_sidecars_v1(text,bigint,jsonb,integer)'::regprocedure)) as result",
  );
}

Deno.test("D04 private encrypted slot transport on installed cloud RPC contracts", async (t) => {
  const db = new PGlite();
  try {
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
      await read("tests/fixtures/cloud_ledger_baseline/schema.sql"),
    );
    await db.exec(
      await read("tests/fixtures/cloud_ledger_baseline/function.sql"),
    );
    const consent = await read(
      "migrations/20261004173646_ai_consent_receipt_completion_order_v1.sql",
    );
    const start = consent.indexOf(
      "CREATE OR REPLACE FUNCTION public.bil_record_consent",
    );
    const end = consent.indexOf("$function$;", start);
    assert(start >= 0 && end > start);
    await db.exec(consent.slice(start, end + "$function$;".length));
    await db.exec(
      await read(
        "migrations/20261012052335_cloud_nutrition_goals_restore_v2.sql",
      ),
    );
    await db.exec(
      await read("migrations/20261203103035_bil_nutrition_sidecars_v1.sql"),
    );
    const custody = await read(
      "migrations/20260817103823_bil_cloud_key_custody.sql",
    );
    const custodyStart = custody.indexOf(
      "create table if not exists public.bil_cloud_key_refs",
    );
    const custodyEnd = custody.indexOf(
      "create or replace function",
      custodyStart,
    );
    assert(custodyStart >= 0 && custodyEnd > custodyStart);
    await db.exec(custody.slice(custodyStart, custodyEnd));
    // Deterministic in-memory replacement only for the Vault extension.
    await db.exec(
      "create schema vault;" +
        "create table vault.synthetic_secrets(id uuid primary key, value text not null);" +
        "create view vault.decrypted_secrets as select id,value as decrypted_secret from vault.synthetic_secrets;" +
        "revoke all on schema private from public, authenticated;",
    );
    const before = await oldDefinitions(db);
    await db.exec(
      await read(
        "migrations/20261203221300_bil_sync_custom_diary_slots_v1.sql",
      ),
    );
    await db.query("insert into auth.users values ($1), ($2)", [owner, other]);
    await db.query(
      "insert into vault.synthetic_secrets values " +
        "($1,encode(decode(repeat('01',32),'hex'),'base64'))," +
        "($2,encode(decode(repeat('02',32),'hex'),'base64'))," +
        "($3,encode(decode(repeat('03',32),'hex'),'base64'))",
      [vaultCurrent, vaultOther, vaultRotated],
    );
    const fingerprint = (byte: string) =>
      result<string>(
        db,
        "select encode(sha256(decode(repeat($1,32),'hex')),'hex') as result",
        [byte],
      );
    const [key, otherKey, rotatedKey] = [
      await fingerprint("01"),
      await fingerprint("02"),
      await fingerprint("03"),
    ];
    const setLayout = op(1, "slot_layout", layout, 0, key);
    const setMeal = op(2, "slot_meal", meal, 0, key);

    await t.step(
      "privileges, signed-only capability, no discovery side effects",
      async () => {
        assertEquals(await oldDefinitions(db), before);
        for (const deniedRole of ["anon", "service_role"] as const) {
          await role(db, deniedRole, owner);
          await denied(
            () => exchange(db, null, null),
            "42501",
            "permission denied",
          );
        }
        await role(db, "authenticated", null);
        await denied(
          () => exchange(db, null, null),
          "42501",
          "authentication_required",
        );
        await role(db, "authenticated", owner, true);
        await denied(
          () => exchange(db, null, null),
          "42501",
          "authentication_required",
        );
        await role(db, "authenticated", owner);
        assertEquals(
          await result<boolean>(
            db,
            "select has_schema_privilege('private','USAGE') as result",
          ),
          false,
        );
        await denied(
          () =>
            db.query(
              "select private.bil_sync_custom_diary_slots_impl_v1(null,0,'[]',100,null)",
            ),
          "42501",
          "permission denied for schema private",
        );
        assertEquals(
          await result<unknown>(
            db,
            "select public.bil_sync_custom_diary_slots_v1() as result",
          ),
          {
            protocol_version: 1,
            scope: "nutrition",
            consent_policy_version: "1",
            record_kinds: ["slot_layout", "slot_meal"],
            max_batch_size: 100,
            max_batch_bytes: 4194304,
            max_page_size: 100,
            max_record_bytes: 65536,
          },
        );
        await denied(
          () => exchange(db, null, key),
          "22023",
          "invalid_device_id",
        );
        assertEquals(
          (await db.query("select device_id from public.bil_cloud_devices"))
            .rows,
          [],
        );
        await denied(
          () =>
            db.query("select * from private.bil_custom_diary_slot_records_v1"),
          "42501",
          "permission denied",
        );
        await denied(
          () =>
            db.query(
              "select * from private.bil_custom_diary_slot_operations_v1",
            ),
          "42501",
          "permission denied",
        );
      },
    );

    await t.step(
      "existing base, nutrition and current Vault key gates are enforced before any data access",
      async () => {
        await denied(
          () => exchange(db, writer, key, [setLayout]),
          "42501",
          "cloud_sync_consent_required",
        );
        await setBase(db, true);
        await setScope(db, "goals", true);
        await denied(
          () => exchange(db, writer, key),
          "42501",
          "cloud_restore_scope_consent_required",
        );
        await setScope(db, "nutrition", true);
        await denied(
          () => exchange(db, writer, key),
          "42501",
          "cloud_key_unavailable",
        );
        await db.exec("reset role");
        await db.query(
          "insert into public.bil_cloud_key_refs(owner_id,vault_secret_id) values ($1,$2),($3,$4)",
          [owner, vaultCurrent, other, vaultOther],
        );
        await role(db, "authenticated", owner);
        await denied(
          () => exchange(db, writer, null),
          "22023",
          "invalid_custom_diary_slot_key_id",
        );
        await denied(
          () => exchange(db, writer, otherKey),
          "42501",
          "cloud_key_revision_mismatch",
        );
        await denied(
          () =>
            exchange(db, writer, key, [
              {
                ...setLayout,
                payload: { ...setLayout.payload, key_id: otherKey },
              },
            ]),
          "22023",
          "invalid_custom_diary_slot_ciphertext",
        );
      },
    );

    await t.step(
      "only bounded opaque data enters; one malformed operation rolls back the batch",
      async () => {
        for (
          const bad of [
            { ...setMeal, record_kind: "meal_item_label" },
            { ...setMeal, record_id: "2026-12-04dinner" },
            { ...setMeal, expected_revision: -1 },
            { ...setMeal, mutation: "reopen" },
            { ...setLayout, mutation: "clear" },
            { ...setMeal, slot_label: "Breakfast" },
            { ...setMeal, operation_id: "not-a-uuid" },
          ]
        ) {
          await denied(
            () => exchange(db, writer, key, [setLayout, bad]),
            "22023",
            "invalid_custom_diary_slot_operation",
          );
        }
        for (
          const payload of [
            { ...setMeal.payload, day_key: "2026-12-04" },
            { ...setMeal.payload, nonce: "invalid-nonce" },
            { ...setMeal.payload, ciphertext: "A".repeat(65537) },
            { ...setMeal.payload, _bil_cipher_v: "1" },
          ]
        ) {
          await denied(
            () =>
              exchange(db, writer, key, [setLayout, { ...setMeal, payload }]),
            "22023",
            "invalid_custom_diary_slot_ciphertext",
          );
        }
        const largeOperation = {
          ...setLayout,
          payload: { ...setLayout.payload, ciphertext: "A".repeat(64_000) },
        };
        for (
          const batch of [
            {},
            Array(101).fill(setLayout),
            Array(66).fill(largeOperation),
          ]
        ) {
          await denied(
            () => exchange(db, writer, key, batch),
            "22023",
            "invalid_custom_diary_slot_batch",
          );
        }
        await denied(
          () => exchange(db, writer, key, [], -1),
          "22023",
          "invalid_custom_diary_slot_batch",
        );
        await denied(
          () => exchange(db, writer, key, [], 0, 101),
          "22023",
          "invalid_custom_diary_slot_batch",
        );
        assertEquals((await exchange(db, writer, key)).records, []);
      },
    );

    await t.step(
      "atomic uploads, independent pagination and legacy namespace isolation",
      async () => {
        const first = await exchange(
          db,
          writer,
          key,
          [setLayout, setMeal],
          0,
          1,
        );
        assertEquals(first.key_version, 1);
        assertEquals(first.receipts.map((x) => x.outcome), [
          "accepted",
          "accepted",
        ]);
        assertEquals(first.records.map((x) => x.record_kind), ["slot_layout"]);
        assertEquals(first.records[0].payload, setLayout.payload);
        assertEquals(first.records[0].owner_id, owner);
        assertEquals(first.cursor, 1);
        assertEquals(first.has_more, true);
        const second = await exchange(db, reader, key, [], first.cursor, 1);
        assertEquals(second.records.map((x) => x.record_kind), ["slot_meal"]);
        assertEquals(second.records[0].payload, setMeal.payload);
        assertEquals(second.cursor, 2);
        assertEquals(second.has_more, false);
        const oldSidecar = await result<Exchange>(
          db,
          "select public.bil_sync_nutrition_sidecars_v1($1,0,'[]',100) as result",
          [reader],
        );
        const oldBase = await result<Exchange>(
          db,
          "select public.bil_sync_records_v2($1,'nutrition',0,'[]',100) as result",
          [reader],
        );
        assertEquals(oldSidecar.records, []);
        assertEquals(oldBase.records, []);
        assertEquals(await oldDefinitions(db), before);
      },
    );

    await t.step(
      "revision conflict, stable no-op replay, device binding and encrypted tombstone",
      async () => {
        const replay = await exchange(db, writer, key, [setLayout, setMeal], 2);
        assertEquals(replay.receipts.map((x) => x.replayed), [true, true]);
        assertEquals(replay.records, []);
        assertEquals(replay.cursor, 2);
        await denied(
          () => exchange(db, reader, key, [setMeal]),
          "22023",
          "custom_diary_slot_idempotency_conflict",
        );
        await denied(
          () => exchange(db, writer, key, [{ ...setMeal, mutation: "clear" }]),
          "22023",
          "custom_diary_slot_idempotency_conflict",
        );
        const stale = op(3, "slot_meal", meal, 0, key);
        const conflict = await exchange(db, writer, key, [stale], 2);
        assertEquals(conflict.receipts[0].outcome, "conflict");
        assertEquals(
          conflict.receipts[0].current_record?.payload,
          setMeal.payload,
        );
        assertEquals(conflict.cursor, 2);
        await db.exec("reset role");
        await denied(
          () =>
            db.query(
              "update private.bil_custom_diary_slot_records_v1 set mutation='clear' where record_kind='slot_layout'",
            ),
          "23514",
          "violates check constraint",
        );
        await role(db, "authenticated", owner);
        const clear = op(4, "slot_meal", meal, 1, key, "clear");
        const changed = await exchange(db, writer, key, [clear], 2);
        assertEquals(changed.records[0].mutation, "clear");
        assertEquals(changed.records[0].payload, clear.payload);
        assertEquals(changed.records[0].server_revision, 2);
        assertEquals(changed.cursor, 3);
        assertEquals(
          (await exchange(db, writer, key, [stale], 3)).receipts[0]
            .current_record?.server_revision,
          1,
        );
      },
    );

    await t.step(
      "cross-owner, withdrawal, device revocation and stale keys fail closed",
      async () => {
        await role(db, "authenticated", other);
        await setBase(db, true);
        await setScope(db, "nutrition", true);
        assertEquals((await exchange(db, reader, otherKey)).records, []);
        await denied(
          () => exchange(db, reader, key),
          "42501",
          "cloud_key_revision_mismatch",
        );
        const foreign = await exchange(db, writer, otherKey, [
          op(1, "slot_layout", layout, 0, otherKey),
        ]);
        assertEquals(foreign.records[0].owner_id, other);
        await role(db, "authenticated", owner);
        assertEquals(
          (await exchange(db, reader, key)).records.map((x) => x.owner_id),
          [owner, owner],
        );
        await setScope(db, "nutrition", false);
        await denied(
          () => exchange(db, writer, key),
          "42501",
          "cloud_restore_scope_consent_required",
        );
        await setScope(db, "nutrition", true);
        await setBase(db, false);
        await denied(
          () => exchange(db, writer, key),
          "42501",
          "cloud_sync_consent_required",
        );
        await setBase(db, true);
        await db.query("select public.bil_revoke_cloud_restore_device_v2($1)", [
          writer,
        ]);
        await denied(
          () => exchange(db, writer, key, [setLayout]),
          "42501",
          "device_revoked",
        );
        await db.exec("reset role");
        await db.query(
          "update public.bil_cloud_key_refs set key_version=2,vault_secret_id=$1 where owner_id=$2",
          [vaultRotated, owner],
        );
        await role(db, "authenticated", owner);
        await denied(
          () => exchange(db, reader, key),
          "42501",
          "cloud_key_revision_mismatch",
        );
        const recovered = await exchange(db, reader, rotatedKey, [], 0);
        assertEquals(recovered.key_version, 2);
        assertEquals(recovered.records, []);
        const fresh = await exchange(db, reader, rotatedKey, [
          op(5, "slot_meal", extra, 0, rotatedKey),
        ]);
        assertEquals(fresh.records[0].payload.key_id, rotatedKey);
        assertEquals(fresh.records[0].server_revision, 1);
        assertEquals(fresh.cursor, 4);
        await db.exec("reset role");
        await db.query("delete from auth.users where id=$1", [owner]);
        assertEquals(
          (await db.query(
            "select owner_id from private.bil_custom_diary_slot_records_v1",
          )).rows,
          [{ owner_id: other }],
        );
        assertEquals(
          (await db.query(
            "select owner_id from private.bil_custom_diary_slot_operations_v1",
          )).rows,
          [{ owner_id: other }],
        );
      },
    );
  } finally {
    await db.close();
  }
});
