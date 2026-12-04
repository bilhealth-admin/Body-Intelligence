import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const fixture = new URL("./fixtures/d32_qa_synthetic/", import.meta.url);
const cutoff = "2026-12-01T12:00:00Z";
const synthetic = "syntheticQa";
const device = "deviceQa";
const first = "firstDayOpened";
const meal = "firstMealCommitted";
const returned = "returnVisitMealCommitted";
const reportKeys = [
  "consenting_participants",
  "first_qualified_open",
  "first_meal_within_24h",
  "return_and_save_day_7",
  "return_and_save_day_30",
] as const;

type EventRow = { name: string; at: string };
type Snapshot = {
  schema: string;
  source: string;
  participant_code: string;
  captured_at_utc: string;
  consent: string;
  trace: { schema: string; events: EventRow[] } | null;
};
type ImportState = "stored" | "replayed" | "withdrawn";
type Report = Record<string, unknown>;

const event = (name: string, at: string) => ({ name, at });
const ratio = (numerator: number, denominator: number) => ({
  numerator,
  denominator,
  rate: denominator ? numerator / denominator : null,
});

function snapshot(
  id: string,
  captured_at_utc: string,
  events: EventRow[],
  source = synthetic,
): Snapshot {
  return {
    schema: "BIL_QA_LAUNCH_SNAPSHOT_V1",
    source,
    participant_code: "qa_" + id.repeat(32),
    captured_at_utc,
    consent: "opted_in",
    trace: { schema: "BIL_QA_FOOD_LOG_TRACE_V1", events },
  };
}

function fixtureJson<T>(file: string): Promise<T> {
  return Deno.readTextFile(new URL(file, fixture)).then(JSON.parse);
}

async function readExactMigration() {
  const migrations = new URL("../qa/migrations/", import.meta.url);
  const matches: string[] = [];
  for await (const entry of Deno.readDir(migrations)) {
    if (
      entry.isFile &&
      /^[0-9]{14}_bil_qa_launch_cohort_v1\.sql$/.test(entry.name)
    ) {
      matches.push(entry.name);
    }
  }
  assertEquals(matches.length, 1, "Expected exactly one D32 cohort migration");
  return Deno.readTextFile(new URL(matches[0], migrations));
}

async function result<T>(db: PGlite, sql: string, values: unknown[] = []) {
  return (await db.query<{ result: T }>(sql, values)).rows[0].result;
}

function create(
  db: PGlite,
  cohort: string,
  source: string,
) {
  return result<boolean>(
    db,
    "select public.bil_qa_launch_ops_v1('create_cohort',$1,$2,null,clock_timestamp()+interval '2 days') as result",
    [cohort, source],
  );
}

function store(db: PGlite, cohort: string, value: unknown) {
  return result<ImportState>(
    db,
    "select public.bil_qa_launch_ops_v1('import_snapshot',$1,null,$2::jsonb) as result",
    [cohort, JSON.stringify(value)],
  );
}

function report(db: PGlite, cohort: string, at = cutoff) {
  return result<Report>(
    db,
    "select public.bil_qa_launch_ops_v1('aggregate',$1,null,null,$2::timestamptz) as result",
    [cohort, at],
  );
}

function purge(db: PGlite) {
  return result<number>(
    db,
    "select public.bil_qa_launch_ops_v1('purge_expired') as result",
  );
}

function projection(report: Report) {
  return Object.fromEntries(reportKeys.map((key) => [key, report[key]]));
}

async function unauthorized(action: () => Promise<unknown>) {
  const error = await assertRejects(action);
  assertEquals((error as { code?: string }).code, "42501");
}

function assertNoTrace(value: Report) {
  const encoded = JSON.stringify(value);
  for (
    const denied of [
      /qa_[0-9a-f]{32}/,
      /"participant_code"/,
      /"trace"/,
      /"events"/,
      /"captured_at_utc"/,
    ]
  ) {
    assert(!denied.test(encoded), "Aggregate leaked a private field");
  }
}

Deno.test("D32 private cohort SQL matches frozen Dart QA dashboard semantics", async (t) => {
  const db = new PGlite();
  try {
    await db.exec(
      "create role anon; create role authenticated; create role service_role;" +
        "create schema private; revoke all on schema private from public,anon,authenticated,service_role;" +
        "set timezone to 'America/Los_Angeles';",
    );
    await db.exec(await readExactMigration());

    const sample = await Promise.all(
      Array.from({ length: 7 }, (_, i) =>
        fixtureJson<Snapshot>(
          "synthetic-input-" + String(i + 1).padStart(2, "0") + ".json",
        )),
    );
    const expected = await fixtureJson<Report>("synthetic-aggregate.json");
    const sourceCohort = "d32-synthetic";
    const deviceCohort = "d32-device";
    const boundaryCohort = "d32-boundaries";
    const operationsCohort = "d32-operations";
    const secondCohort = "d32-independent";

    await t.step(
      "no implicit client grants, service role performs QA operations",
      async () => {
        const signatures = [
          "private.bil_qa_launch_create_cohort_v1(text,text,timestamp with time zone)",
          "private.bil_qa_launch_import_v1(text,jsonb)",
          "private.bil_qa_launch_aggregate_v1(text,timestamp with time zone)",
          "private.bil_qa_launch_purge_v1()",
          "public.bil_qa_launch_ops_v1(text,text,text,jsonb,timestamp with time zone)",
        ];
        for (const name of signatures) {
          for (const role of ["anon", "authenticated"]) {
            assertEquals(
              await result<boolean>(
                db,
                "select has_function_privilege($1,$2,'EXECUTE') as result",
                [role, name],
              ),
              false,
            );
          }
          assertEquals(
            await result<boolean>(
              db,
              "select has_function_privilege('service_role',$1,'EXECUTE') as result",
              [name],
            ),
            true,
          );
        }
        for (const role of ["anon", "authenticated"]) {
          await db.exec("set role " + role);
          await unauthorized(() => create(db, sourceCohort, synthetic));
          await unauthorized(() => store(db, sourceCohort, sample[0]));
          await unauthorized(() => report(db, sourceCohort));
          await unauthorized(() => purge(db));
          await db.exec("reset role");
        }
        await db.exec("set role service_role");
        assertEquals(
          await result<boolean>(
            db,
            "select has_schema_privilege('private','USAGE') as result",
          ),
          false,
        );
        await unauthorized(() =>
          db.query("select private.bil_qa_launch_purge_v1()")
        );
        assertEquals(await create(db, sourceCohort, synthetic), true);
        await create(db, deviceCohort, device);
        await create(db, boundaryCohort, synthetic);
        await create(db, operationsCohort, synthetic);
        await create(db, secondCohort, synthetic);
      },
    );

    await t.step(
      "frozen Dart sample has exact metrics and separates device input",
      async () => {
        for (
          const [index, result] of [
            "stored",
            "replayed",
            "stored",
            "stored",
            "stored",
            "withdrawn",
          ].entries()
        ) {
          assertEquals(await store(db, sourceCohort, sample[index]), result);
        }
        await assertRejects(() => store(db, sourceCohort, sample[6]));
        assertEquals(await store(db, deviceCohort, sample[6]), "stored");
        const result = await report(db, sourceCohort);
        assertEquals(projection(result), projection(expected));
        assertEquals(result, expected);
        assertNoTrace(result);
        const deviceResult = await report(db, deviceCohort);
        assertEquals(deviceResult.consenting_participants, 1);
        assertEquals(deviceResult.first_qualified_open, 1);
        assertEquals(deviceResult.first_meal_within_24h, ratio(0, 1));
        assertEquals(deviceResult.return_and_save_day_7, ratio(0, 0));
        assertEquals(deviceResult.return_and_save_day_30, ratio(0, 0));
        assertNoTrace(deviceResult);
      },
    );

    await t.step(
      "half-open meal window and UTC D7/D30 maturation match Dart boundaries",
      async () => {
        const open = "2026-10-01T23:45:00Z";
        const day7 = "2026-10-08T00:00:00Z";
        const day30 = "2026-10-31T23:59:59Z";
        const early = "2026-10-02T01:00:00Z";
        const at24 = "2026-10-02T23:45:00Z";
        const a = snapshot("1", early, [event(first, open), event(meal, open)]);
        const b = snapshot("2", at24, [event(first, open), event(meal, at24)]);
        const noOpen = snapshot("3", early, []);
        assertEquals(await store(db, boundaryCohort, a), "stored");
        assertEquals(await store(db, boundaryCohort, b), "stored");
        assertEquals(await store(db, boundaryCohort, noOpen), "stored");
        assertEquals(
          projection(await report(db, boundaryCohort, "2026-10-02T23:44:59Z")),
          {
            consenting_participants: 2,
            first_qualified_open: 1,
            first_meal_within_24h: ratio(0, 0),
            return_and_save_day_7: ratio(0, 0),
            return_and_save_day_30: ratio(0, 0),
          },
        );
        assertEquals(
          projection(await report(db, boundaryCohort, at24)),
          {
            consenting_participants: 3,
            first_qualified_open: 2,
            first_meal_within_24h: ratio(1, 2),
            return_and_save_day_7: ratio(0, 0),
            return_and_save_day_30: ratio(0, 0),
          },
        );
        assertEquals(
          await store(
            db,
            boundaryCohort,
            snapshot("1", day7, [
              event(first, open),
              event(meal, open),
              event(returned, day7),
            ]),
          ),
          "stored",
        );
        assertEquals(
          await store(
            db,
            boundaryCohort,
            snapshot("1", day30, [
              event(first, open),
              event(meal, open),
              event(returned, day7),
              event(returned, day30),
            ]),
          ),
          "stored",
        );
        const seventh = await report(
          db,
          boundaryCohort,
          "2026-10-09T00:00:00Z",
        );
        assertEquals(seventh.return_and_save_day_7, ratio(1, 1));
        assertEquals(seventh.return_and_save_day_30, ratio(0, 0));
        const immature = await report(db, boundaryCohort, day30);
        assertEquals(immature.return_and_save_day_30, ratio(0, 0));
        const matured = await report(
          db,
          boundaryCohort,
          "2026-11-01T00:00:00Z",
        );
        assertEquals(matured.return_and_save_day_7, ratio(1, 1));
        assertEquals(matured.return_and_save_day_30, ratio(1, 1));
        assertNoTrace(matured);
      },
    );

    await t.step(
      "capture conflict fails and irreversible withdrawal is retroactive but cohort scoped",
      async () => {
        const source = sample[0];
        assertEquals(await store(db, operationsCohort, source), "stored");
        assertEquals(await store(db, secondCohort, source), "stored");
        const different = {
          ...source,
          trace: { ...source.trace!, events: [] },
        };
        await assertRejects(() => store(db, operationsCohort, different));
        assertEquals(
          (await report(db, operationsCohort)).first_qualified_open,
          1,
        );
        const withdrawal = {
          ...source,
          consent: "withdrawn",
          captured_at_utc: "2026-12-01T13:00:00Z",
          trace: null,
        };
        assertEquals(
          await store(db, operationsCohort, withdrawal),
          "withdrawn",
        );
        const revival = { ...source, captured_at_utc: "2026-12-01T14:00:00Z" };
        await assertRejects(
          () => store(db, operationsCohort, revival),
          Error,
          "qa_launch_participant_withdrawn",
        );
        const erased = await report(db, operationsCohort);
        assertEquals(erased.consenting_participants, 0);
        assertEquals(erased.first_qualified_open, 0);
        assertEquals(erased.first_meal_within_24h, ratio(0, 0));
        assertNoTrace(erased);
        assertEquals(
          (await report(db, secondCohort)).consenting_participants,
          1,
        );
      },
    );

    await t.step(
      "rejects nonconsent, PII-shaped fields and invalid trace rows atomically",
      async () => {
        const trace = sample[0].trace!;
        const future = event(first, "2026-12-01T12:00:01Z");
        const malformed = [
          { ...sample[0], consent: "unknown" },
          { ...sample[0], consent: "withdrawn" },
          { ...sample[0], trace: null },
          { ...sample[0], participant_code: "name@example.invalid" },
          { ...sample[0], captured_at_utc: "2026-12-01T12:00:00" },
          { ...sample[0], extra: "synthetic" },
          { ...sample[0], trace: { ...trace, events: [future] } },
          {
            ...sample[0],
            trace: {
              ...trace,
              events: [{ ...trace.events[0], food: "synthetic" }],
            },
          },
          {
            ...sample[0],
            trace: { ...trace, events: [trace.events[1], trace.events[0]] },
          },
          {
            ...sample[0],
            trace: {
              ...trace,
              events: [...trace.events.slice(0, 3), trace.events[2]],
            },
          },
        ];
        for (const item of malformed) {
          await assertRejects(() => store(db, secondCohort, item));
        }
        const still = await report(db, secondCohort);
        assertEquals(still.consenting_participants, 1);
        assertEquals(still.first_qualified_open, 1);
        assertEquals(await purge(db), 0);
      },
    );
    await t.step(
      "purged cohort IDs cannot be reused and no participant state survives",
      async () => {
        const expired = "d32-expiry";
        await create(db, expired, synthetic);
        assertEquals(await store(db, expired, sample[0]), "stored");
        assertEquals(await store(db, expired, sample[5]), "withdrawn");
        await db.exec("reset role");
        const countRows = (table: "cohorts" | "snapshots" | "withdrawals") =>
          result<number>(
            db,
            "select count(*)::int as result from private.bil_qa_launch_" +
              table + "_v1 where cohort = $1",
            [expired],
          );
        assertEquals(await countRows("cohorts"), 1);
        assertEquals(await countRows("snapshots"), 1);
        assertEquals(await countRows("withdrawals"), 1);
        await db.query(
          "update private.bil_qa_launch_cohorts_v1 set opened_at=clock_timestamp()-interval '2 days',expires_at=clock_timestamp()-interval '1 day' where cohort=$1",
          [expired],
        );
        await db.exec("set role service_role");
        await assertRejects(
          () => store(db, expired, sample[0]),
          Error,
          "qa_launch_cohort_unavailable",
        );
        await assertRejects(
          () => report(db, expired),
          Error,
          "qa_launch_cohort_or_cutoff_unavailable",
        );
        assertEquals(await purge(db), 1);
        assertEquals(await purge(db), 0);
        await db.exec("reset role");
        assertEquals(await countRows("cohorts"), 0);
        assertEquals(await countRows("snapshots"), 0);
        assertEquals(await countRows("withdrawals"), 0);
        assertEquals(
          await result<string[]>(
            db,
            "select jsonb_agg(column_name::text order by ordinal_position) as result from information_schema.columns where table_schema='private' and table_name='bil_qa_launch_retired_cohorts_v1'",
          ),
          ["cohort_digest"],
        );
        assertEquals(
          await result<number>(
            db,
            "select count(*)::int as result from private.bil_qa_launch_retired_cohorts_v1",
          ),
          1,
        );
        assertEquals(
          await result<boolean>(
            db,
            "select cohort_digest=sha256(convert_to('bil.qa.launch.cohort.v1.'||$1,'UTF8')) and octet_length(cohort_digest)=32 as result from private.bil_qa_launch_retired_cohorts_v1",
            [expired],
          ),
          true,
        );
        await db.exec("set role service_role");
        for (const oldSource of [synthetic, device]) {
          await assertRejects(
            () => create(db, expired, oldSource),
            Error,
            "qa_launch_cohort_retired",
          );
        }
        await assertRejects(
          () => store(db, expired, sample[0]),
          Error,
          "qa_launch_cohort_unavailable",
        );
        assertEquals(await create(db, "d32-replacement", synthetic), true);
        assertEquals(
          (await report(db, "d32-replacement")).consenting_participants,
          0,
        );
        assertEquals(
          (await report(db, secondCohort)).consenting_participants,
          1,
        );
      },
    );
  } finally {
    await db.close();
  }
});
