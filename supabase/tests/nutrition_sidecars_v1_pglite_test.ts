// Keep standalone PostgreSQL fixtures on the repository's pinned tool versions.
// deno-lint-ignore-file no-import-prefix
import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const owner = "25cc0000-0000-4000-8000-000000000001";
const other = "25cc0000-0000-4000-8000-000000000002";
const writer = "synthetic-sidecar-writer";
const reader = "synthetic-sidecar-reader";
const legacy = "synthetic-legacy-device";
const foodId = "a".repeat(64);
const itemId = "b".repeat(64);
const dayId = "c".repeat(64);

type Kind = "food_label" | "meal_item_label" | "closed_day";
type Mutation = "set" | "clear" | "close" | "reopen";
type Role = "anon" | "authenticated" | "service_role";

function sealed(marker: string) {
  return {
    _bil_cipher_v: 1,
    alg: "A256GCM",
    nonce: "A".repeat(16),
    ciphertext: marker.repeat(32),
  };
}

function operation(
  ordinal: number,
  record_kind: Kind,
  record_id: string,
  expected_revision: number,
  mutation: Mutation,
  marker: string,
) {
  return {
    operation_id: "25cc0000-0000-4000-8000-" +
      String(ordinal).padStart(12, "0"),
    record_kind,
    record_id,
    expected_revision,
    mutation,
    payload: { ...sealed(marker), key_id: "f".repeat(64) },
  };
}

type SidecarRow = {
  owner_id: string;
  record_id: string;
  record_kind: Kind;
  mutation: Mutation;
  payload: ReturnType<typeof operation>["payload"];
  server_revision: number;
  change_sequence: number;
};
type Receipt = {
  operation_id: string;
  outcome: "accepted" | "conflict";
  server_revision: number;
  replayed: boolean;
  current_record?: SidecarRow;
};
type Exchange = {
  records: SidecarRow[];
  receipts: Receipt[];
  cursor: number;
  has_more: boolean;
};
type LegacyRecord = {
  record_id: string;
  payload: ReturnType<typeof sealed>;
  deleted: boolean;
  server_revision: number;
};

async function as(
  db: PGlite,
  role: Role,
  id: string | null,
  anonymous = false,
) {
  await db.exec("reset role");
  await db.query("select set_config('request.jwt.claims', $1, false)", [
    JSON.stringify({ role, sub: id, is_anonymous: anonymous }),
  ]);
  await db.exec("set role " + role);
}

async function result<T>(db: PGlite, sql: string, values: unknown[] = []) {
  return (await db.query<{ result: T }>(sql, values)).rows[0].result;
}

function exchange(
  db: PGlite,
  device: string | null,
  operations: unknown = [],
  cursor = 0,
  limit = 100,
) {
  return result<Exchange>(
    db,
    "select public.bil_sync_nutrition_sidecars_v1($1,$2,$3::jsonb,$4) as result",
    [device, cursor, JSON.stringify(operations), limit],
  );
}

function baseConsent(db: PGlite, granted: boolean) {
  return db.query("select public.bil_record_consent('cloud_sync','1',$1)", [
    granted,
  ]);
}

function scopeConsent(db: PGlite, granted: boolean, scope = "nutrition") {
  return db.query(
    "select public.bil_record_cloud_restore_consent_v2($1,$2,'1')",
    [scope, granted],
  );
}

function legacyExchange(db: PGlite, steps: unknown[]) {
  return result<{ records: LegacyRecord[]; receipts: Receipt[] }>(
    db,
    "select public.bil_sync_records_v2($1,'nutrition',0,$2::jsonb,100) as result",
    [legacy, JSON.stringify(steps)],
  );
}

function legacyMeal(
  revision: number,
  mutation: "upsert" | "delete",
  marker: string,
) {
  return {
    operation_id: "legacy-meal-" + revision,
    record_type: "meal",
    record_id: "synthetic-legacy-meal",
    expected_revision: revision,
    mutation,
    payload_version: 2,
    payload: sealed(marker),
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

function sql(relative: string) {
  return Deno.readTextFile(new URL(relative, import.meta.url));
}

function legacyDefinitions(db: PGlite) {
  return result<Record<string, string>>(
    db,
    "select jsonb_build_object(" +
      "'v1', pg_get_functiondef('public.bil_sync_records(text,bigint,jsonb)'::regprocedure)," +
      "'v2', pg_get_functiondef('public.bil_sync_records_v2(text,text,bigint,jsonb,integer)'::regprocedure)) as result",
  );
}

Deno.test("Nutrition sidecar protocol coexists with installed legacy V1 and V2 SQL", async (t) => {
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
    await db.exec(await sql("./fixtures/cloud_ledger_baseline/schema.sql"));
    await db.exec(await sql("./fixtures/cloud_ledger_baseline/function.sql"));
    const consent = await sql(
      "../migrations/20261004173646_ai_consent_receipt_completion_order_v1.sql",
    );
    // Like the existing isolated V2 fixture, install the exact consent writer
    // without its hosted catalog guard.
    const start = consent.indexOf(
      "CREATE OR REPLACE FUNCTION public.bil_record_consent",
    );
    const end = consent.indexOf("$function$;", start);
    assert(start >= 0 && end > start);
    await db.exec(consent.slice(start, end + "$function$;".length));
    await db.exec(
      await sql(
        "../migrations/20261012052335_cloud_nutrition_goals_restore_v2.sql",
      ),
    );
    const before = await legacyDefinitions(db);
    await db.exec(
      await sql("../migrations/20261203103035_bil_nutrition_sidecars_v1.sql"),
    );
    await db.query("insert into auth.users values ($1), ($2)", [owner, other]);

    const setFood = operation(1, "food_label", foodId, 0, "set", "f");
    const setItem = operation(2, "meal_item_label", itemId, 0, "set", "m");
    const closeDay = operation(3, "closed_day", dayId, 0, "close", "c");

    await t.step(
      "authenticated discovery registers no device and legacy definitions stay exact",
      async () => {
        assertEquals(await legacyDefinitions(db), before);
        for (const role of ["anon", "service_role"] as const) {
          await as(db, role, owner);
          await denied(() => exchange(db, null), "42501", "permission denied");
        }
        await as(db, "authenticated", null);
        await denied(
          () => exchange(db, null),
          "42501",
          "authentication_required",
        );
        await as(db, "authenticated", owner, true);
        await denied(
          () => exchange(db, null),
          "42501",
          "authentication_required",
        );
        await as(db, "authenticated", owner);
        assertEquals(
          await result(
            db,
            "select public.bil_sync_nutrition_sidecars_v1() as result",
          ),
          {
            protocol_version: 1,
            scope: "nutrition",
            consent_policy_version: "1",
            record_kinds: ["food_label", "meal_item_label", "closed_day"],
            max_batch_size: 100,
            max_batch_bytes: 4194304,
            max_page_size: 100,
          },
        );
        await denied(
          () => exchange(db, null, [setFood]),
          "22023",
          "invalid_device_id",
        );
        assertEquals(
          (await db.query("select device_id from public.bil_cloud_devices"))
            .rows,
          [],
        );
      },
    );

    await t.step(
      "cloud consent plus explicit Nutrition consent is required",
      async () => {
        await denied(
          () => exchange(db, writer, [setFood]),
          "42501",
          "cloud_sync_consent_required",
        );
        await baseConsent(db, true);
        await scopeConsent(db, true, "goals");
        await denied(
          () => exchange(db, writer, [setFood]),
          "42501",
          "cloud_restore_scope_consent_required",
        );
        assertEquals(
          (await db.query("select device_id from public.bil_cloud_devices"))
            .rows,
          [],
        );
        await scopeConsent(db, true);
      },
    );

    await t.step(
      "legacy base overwrite and deletion preserve separate Food, Item and orphan Day bytes",
      async () => {
        const initial = legacyMeal(0, "upsert", "a");
        assertEquals(
          (await legacyExchange(db, [initial])).receipts[0].server_revision,
          1,
        );
        const saved = await exchange(db, writer, [setFood, setItem, closeDay]);
        assertEquals(
          saved.receipts.map((row) => [row.outcome, row.server_revision]),
          [
            ["accepted", 1],
            ["accepted", 1],
            ["accepted", 1],
          ],
        );
        assertEquals(saved.records.map((row) => row.payload), [
          setFood.payload,
          setItem.payload,
          closeDay.payload,
        ]);

        await legacyExchange(db, [legacyMeal(1, "upsert", "a")]);
        const replaced = await legacyExchange(db, [
          legacyMeal(2, "upsert", "b"),
        ]);
        assertEquals(Object.keys(replaced).sort(), [
          "cursor",
          "has_more",
          "protocol_version",
          "receipts",
          "records",
          "scope",
        ]);
        assertEquals(
          replaced.records.map((
            row,
          ) => [row.record_id, row.payload, row.server_revision]),
          [[initial.record_id, sealed("b"), 3]],
        );
        const deleted = await legacyExchange(db, [
          legacyMeal(3, "delete", "d"),
        ]);
        assert(deleted.records[0].deleted);
        const restored = await exchange(db, reader);
        assertEquals(restored.records, saved.records);
        assertEquals(restored.records.map((row) => row.owner_id), [
          owner,
          owner,
          owner,
        ]);
        assert(
          restored.records.every((row) => !Object.hasOwn(row, "device_id")),
        );

        const v1 = await result<
          { records: Record<string, unknown>[]; acknowledged: string[] }
        >(
          db,
          "select public.bil_sync_records($1,0,$2::jsonb) as result",
          [
            legacy,
            JSON.stringify([{
              operation_id: "synthetic-v1-meal",
              mutation: "upsert",
              record: {
                entity_kind: "nutrition",
                record_id: "synthetic-v1-meal",
                revision_device_id: legacy,
                revision_sequence: 1,
                updated_at: "2026-10-11T00:00:00Z",
                deleted_at: null,
                schema_version: 1,
                payload: sealed("v"),
              },
            }]),
          ],
        );
        assertEquals(Object.keys(v1).sort(), [
          "acknowledged",
          "cursor",
          "has_more",
          "records",
        ]);
        assertEquals(v1.acknowledged, ["synthetic-v1-meal"]);
        assertEquals(Object.keys(v1.records[0]).sort(), [
          "deleted_at",
          "entity_kind",
          "owner_id",
          "payload",
          "record_id",
          "revision_device_id",
          "revision_sequence",
          "schema_version",
          "updated_at",
        ]);
      },
    );

    await t.step(
      "device-bound ACK replay and stale CAS preserve current data",
      async () => {
        const replay = await exchange(db, writer, [setFood]);
        assertEquals(replay.receipts[0], {
          operation_id: setFood.operation_id,
          outcome: "accepted",
          server_revision: 1,
          replayed: true,
        });
        await denied(
          () => exchange(db, reader, [setFood]),
          "22023",
          "nutrition_sidecar_idempotency_conflict",
        );
        await denied(
          () =>
            exchange(db, writer, [{
              ...setFood,
              payload: { ...setFood.payload, ciphertext: "q".repeat(32) },
            }]),
          "22023",
          "nutrition_sidecar_idempotency_conflict",
        );

        const staleClear = operation(4, "food_label", foodId, 0, "clear", "x");
        const staleReopen = operation(5, "closed_day", dayId, 0, "reopen", "y");
        const stale = await exchange(db, reader, [staleClear, staleReopen]);
        assertEquals(
          stale.receipts.map((
            row,
          ) => [row.outcome, row.current_record?.payload]),
          [
            ["conflict", setFood.payload],
            ["conflict", closeDay.payload],
          ],
        );

        const clear = operation(6, "food_label", foodId, 1, "clear", "x");
        const reopen = operation(7, "closed_day", dayId, 1, "reopen", "y");
        const changed = await exchange(db, reader, [clear, reopen]);
        assertEquals(
          changed.receipts.map((row) => [row.outcome, row.server_revision]),
          [
            ["accepted", 2],
            ["accepted", 2],
          ],
        );
        assertEquals(
          changed.records.map((row) => [row.mutation, row.payload]),
          [
            ["set", setItem.payload],
            ["clear", clear.payload],
            ["reopen", reopen.payload],
          ],
        );
        const staleAgain = await exchange(db, reader, [
          staleClear,
          staleReopen,
        ]);
        assertEquals(
          staleAgain.receipts,
          stale.receipts.map((row) => ({ ...row, replayed: true })),
        );

        const staleSet = operation(8, "food_label", foodId, 1, "set", "s");
        const conflict = await exchange(db, writer, [staleSet]);
        assertEquals(conflict.receipts[0].current_record?.mutation, "clear");
        const confirmed = operation(9, "food_label", foodId, 2, "set", "s");
        assertEquals(
          (await exchange(db, writer, [confirmed])).receipts[0].server_revision,
          3,
        );
      },
    );

    await t.step(
      "owner-scoped records, receipts and pull sequence have no cross-owner access",
      async () => {
        const first = await exchange(db, reader, [], 0, 1);
        const second = await exchange(db, reader, [], first.cursor, 1);
        const third = await exchange(db, reader, [], second.cursor, 1);
        assertEquals(
          [first, second, third].map((page) => page.records[0].change_sequence),
          [2, 5, 6],
        );
        assertEquals([first.has_more, second.has_more, third.has_more], [
          true,
          true,
          false,
        ]);
        const empty = await exchange(db, reader, [], third.cursor, 1);
        assertEquals([empty.cursor, empty.records, empty.has_more], [
          third.cursor,
          [],
          false,
        ]);
        for (const role of ["authenticated", "service_role"] as const) {
          await as(db, role, owner);
          await denied(
            () =>
              db.query(
                "select * from private.bil_nutrition_sidecar_records_v1",
              ),
            "42501",
            "permission denied",
          );
          await denied(
            () =>
              db.query(
                "delete from private.bil_nutrition_sidecar_operations_v1",
              ),
            "42501",
            "permission denied",
          );
        }

        await as(db, "authenticated", other);
        await baseConsent(db, true);
        await scopeConsent(db, true);
        const emptyOther = await exchange(db, writer);
        assertEquals([emptyOther.cursor, emptyOther.records], [0, []]);
        const wroteOther = await exchange(db, writer, [setFood]);
        assertEquals(wroteOther.records.map((row) => row.owner_id), [other]);
        assertEquals([wroteOther.cursor, wroteOther.receipts[0].replayed], [
          1,
          false,
        ]);
        await as(db, "authenticated", owner);
        assert(
          (await exchange(db, reader)).records.every((row) =>
            row.owner_id === owner
          ),
        );
      },
    );

    await t.step(
      "malformed, oversized and plaintext-bearing mutations fail atomically",
      async () => {
        const valid = operation(
          10,
          "meal_item_label",
          "d".repeat(64),
          0,
          "set",
          "h",
        );
        await denied(
          () => exchange(db, writer, {}),
          "22023",
          "invalid_nutrition_sidecar_batch",
        );
        await denied(
          () => exchange(db, writer, Array(101).fill(valid)),
          "22023",
          "invalid_nutrition_sidecar_batch",
        );
        const huge = {
          ...valid,
          payload: { ...valid.payload, ciphertext: "n".repeat(900000) },
        };
        await denied(
          () => exchange(db, writer, Array(5).fill(huge)),
          "22023",
          "invalid_nutrition_sidecar_batch",
        );
        await denied(
          () => exchange(db, writer, [], 0, 101),
          "22023",
          "invalid_nutrition_sidecar_batch",
        );
        for (
          const bad of [
            { ...valid, owner_id: other },
            { ...valid, record_id: "2026-12-03" },
            { ...valid, operation_id: "synthetic-food-name" },
            { ...valid, expected_revision: "0" },
            { ...valid, mutation: "close" },
            { ...valid, record_kind: "recipe" },
          ]
        ) {
          await denied(
            () => exchange(db, writer, [valid, bad]),
            "22023",
            "invalid_nutrition_sidecar_operation",
          );
        }
        for (
          const payload of [
            { ...valid.payload, food_name: "synthetic plaintext" },
            { ...valid.payload, date: "2026-12-03" },
            { ...valid.payload, alg: "cleartext" },
            { ...valid.payload, key_id: "invalid" },
            { ...valid.payload, nonce: "n".repeat(22) },
            { ...valid.payload, ciphertext: "n".repeat(1048576) },
          ]
        ) {
          await denied(
            () => exchange(db, writer, [valid, { ...valid, payload }]),
            "22023",
            "invalid_nutrition_sidecar_ciphertext",
          );
        }
        const stored = await exchange(db, writer, [valid]);
        assertEquals(stored.receipts[0].replayed, false);
        assertEquals(
          stored.records.find((row) => row.record_id === valid.record_id)
            ?.server_revision,
          1,
        );
        assertEquals(stored.cursor, 7);
      },
    );

    await t.step(
      "device, scope and base withdrawal recheck and account deletion cascades",
      async () => {
        await db.query("select public.bil_revoke_cloud_restore_device_v2($1)", [
          writer,
        ]);
        await denied(
          () => exchange(db, writer, [setFood]),
          "42501",
          "device_revoked",
        );
        const before = await exchange(db, reader);
        await scopeConsent(db, false);
        await denied(
          () => exchange(db, reader),
          "42501",
          "cloud_restore_scope_consent_required",
        );
        await scopeConsent(db, true);
        assertEquals((await exchange(db, reader)).records, before.records);
        await baseConsent(db, false);
        await denied(
          () => exchange(db, reader),
          "42501",
          "cloud_sync_consent_required",
        );

        await db.exec("reset role");
        await db.query("delete from auth.users where id = $1", [owner]);
        for (
          const table of [
            "bil_nutrition_sidecar_records_v1",
            "bil_nutrition_sidecar_operations_v1",
          ]
        ) {
          assertEquals(
            (await db.query("select owner_id from private." + table)).rows,
            [{ owner_id: other }],
          );
        }
        await as(db, "authenticated", other);
        assertEquals(
          (await exchange(db, writer)).records.map((row) => row.payload),
          [setFood.payload],
        );
      },
    );
  } finally {
    await db.close();
  }
});
