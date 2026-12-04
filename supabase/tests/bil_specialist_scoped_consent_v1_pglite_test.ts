import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const owner = "22110000-0000-4000-8000-000000000001";
const recipient = "22110000-0000-4000-8000-000000000002";
const stranger = "22110000-0000-4000-8000-000000000003";
const anotherOwner = "22110000-0000-4000-8000-000000000004";
const unknown = "22110000-0000-4000-8000-000000000999";
const requestId = "22110000-0000-4000-8000-000000000900";
const inviteDeadline = new Date(Date.now() + 86_400_000).toISOString();
const accessDeadline = new Date(Date.now() + 7 * 86_400_000).toISOString();
const inertRecipe = {
  title: "Synthetic bean recipe",
  ingredients: ["120 g synthetic beans"],
  steps: ["Simmer once."],
};
const inertPlan = {
  title: "Synthetic meal plan",
  actions: ["Review the example only."],
};

type Day = { day: string; scope: string; metrics: Record<string, unknown> };

const validDays: Day[] = [
  { day: "2026-02-01", scope: "nutrition", metrics: { energy_kcal: 101.5 } },
  { day: "2026-02-03", scope: "sleep", metrics: { sleep_minutes: 300 } },
];

async function fixture() {
  const db = new PGlite();
  await db.exec(
    "create role anon; create role authenticated; create role service_role;" +
      "create schema auth; create table auth.users (id uuid primary key);" +
      "create function auth.uid() returns uuid language sql stable as $$ " +
      "select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;" +
      "create function auth.jwt() returns jsonb language sql stable as $$ " +
      "select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;" +
      "grant usage on schema public, auth to anon, authenticated, service_role;" +
      // Minimal version of the live plan table records whether a proposal writes to it.
      "create table public.bil_smart_plan_sync_state (owner_id uuid primary key, revision bigint not null, payload jsonb);",
  );
  await db.exec(
    await Deno.readTextFile(
      new URL(
        "../migrations/20261128203008_bil_specialist_scoped_consent_v1.sql",
        import.meta.url,
      ),
    ),
  );
  await db.query("insert into auth.users (id) values ($1),($2),($3),($4)", [
    owner,
    recipient,
    stranger,
    anotherOwner,
  ]);
  await db.query(
    "insert into public.bil_smart_plan_sync_state values ($1,7,'{\"existing\":true}')",
    [owner],
  );
  return db;
}

async function as(
  db: PGlite,
  id: string | null,
  options: { isAnonymous?: boolean; role?: "authenticated" | "anon" } = {},
) {
  await db.exec("reset role");
  await db.query(
    "select set_config('request.jwt.claim.sub',$1,false), " +
      "set_config('request.jwt.claims',$2,false)",
    [id ?? "", JSON.stringify({ is_anonymous: options.isAnonymous ?? false })],
  );
  await db.exec(
    options.role === "anon" ? "set role anon" : "set role authenticated",
  );
}

async function result<T>(db: PGlite, sql: string, args: unknown[] = []) {
  return (await db.query<{ result: T }>(sql, args)).rows[0].result;
}

async function deny(
  action: () => Promise<unknown>,
  code = "42501",
  message?: string,
) {
  const e = await assertRejects(action);
  assertEquals((e as { code?: string }).code, code);
  if (message) assertEquals((e as Error).message, message);
}
const unavailable = "specialist share unavailable";

async function invite(
  db: PGlite,
  to = recipient,
  scopes: (string | null)[] | null = ["nutrition", "sleep"],
  days: unknown = validDays,
  dataFrom = "2026-02-01",
  dataThrough = "2026-02-03",
  request = crypto.randomUUID(),
) {
  return await result<string>(
    db,
    "select public.bil_specialist_invite_v1(" +
      "$1,$2,$3,$4,$5,$6,$7,$8) result",
    [
      request,
      to,
      scopes,
      dataFrom,
      dataThrough,
      inviteDeadline,
      accessDeadline,
      JSON.stringify(days),
    ],
  );
}
const readReport = (db: PGlite, id: string) =>
  result<
    { scopes: string[]; days: Day[]; data_from: string; data_through: string }
  >(
    db,
    "select public.bil_specialist_report_v1($1) result",
    [id],
  );
const listGrants = (db: PGlite) =>
  result<Record<string, unknown>[]>(
    db,
    "select public.bil_specialist_grants_v1() result",
  );
const accept = (db: PGlite, id: string) =>
  db.query("select public.bil_specialist_accept_v1($1)", [id]);
const revoke = (db: PGlite, id: string) =>
  db.query("select public.bil_specialist_revoke_v1($1)", [id]);
const proposal = (
  db: PGlite,
  id: string,
  kind: string,
  payload: unknown,
  request = crypto.randomUUID(),
) =>
  result<number>(
    db,
    "select public.bil_specialist_send_proposal_v1($1,$2,$3,$4) result",
    [
      id,
      request,
      kind,
      JSON.stringify(payload),
    ],
  );
const readProposals = (db: PGlite, id: string, after = 0) =>
  result<{ id: number; kind: string; payload: unknown }[]>(
    db,
    "select public.bil_specialist_proposals_v1($1,$2) result",
    [id, after],
  );

Deno.test("specialist sharing enforces real SQL ACL, actor, periods, scope and proposals", async (t) => {
  const db = await fixture();
  try {
    await t.step(
      "public RPCs are invoker and private tables cannot be accessed by client roles",
      async () => {
        const before = (await db.query(
          "select count(*)::int as exposed from pg_proc p join pg_namespace n on n.oid = p.pronamespace " +
            "where n.nspname = 'public' and p.proname like 'bil_specialist_%' and p.prosecdef",
        )).rows[0];
        assertEquals(before, { exposed: 0 });
        const tables = (await db.query(
          "select count(*)::int as guarded from pg_class c join pg_namespace n on n.oid=c.relnamespace " +
            "where n.nspname='bil_specialist_private' and c.relkind='r' and c.relrowsecurity",
        )).rows[0];
        assertEquals(tables, { guarded: 3 });
        await as(db, null, { role: "anon" });
        await deny(() => listGrants(db));
        await deny(() => readReport(db, unknown));
        await as(db, owner);
        for (const table of ["grants", "daily_snapshot", "proposals"]) {
          await deny(() =>
            db.query("select * from bil_specialist_private." + table)
          );
          await deny(() =>
            db.query("delete from bil_specialist_private." + table)
          );
        }
        await deny(() =>
          db.query("select bil_specialist_private.lock_active($1,true)", [
            unknown,
          ])
        );
      },
    );

    await t.step(
      "auth.uid is required and signed anonymous accounts are denied",
      async () => {
        await as(db, null);
        await deny(() => listGrants(db), "42501", "sign-in required");
        await as(db, recipient, { isAnonymous: true });
        await deny(() => accept(db, unknown), "42501", "sign-in required");
        await deny(() => listGrants(db), "42501", "sign-in required");
      },
    );

    let id: string;
    await t.step(
      "owner authorizes selected account, and both parties get only grant metadata before acceptance",
      async () => {
        await as(db, owner);
        id = await invite(
          db,
          recipient,
          ["nutrition", "sleep"],
          validDays,
          "2026-02-01",
          "2026-02-03",
          requestId,
        );
        const same = await invite(
          db,
          recipient,
          ["nutrition", "sleep"],
          validDays,
          "2026-02-01",
          "2026-02-03",
          requestId,
        );
        assertEquals(same, id);
        await deny(
          () =>
            invite(
              db,
              stranger,
              ["nutrition", "sleep"],
              validDays,
              "2026-02-01",
              "2026-02-03",
              requestId,
            ),
          "22023",
        );
        const mine = await listGrants(db);
        assertEquals(mine.length, 1);
        assertEquals(mine[0].id, id);
        assertEquals(mine[0].relationship, "owner");
        assertEquals(mine[0].status, "pending");
        assertEquals(Object.keys(mine[0]).sort(), [
          "access_expires_at",
          "data_from",
          "data_through",
          "id",
          "invite_expires_at",
          "relationship",
          "scopes",
          "status",
        ]);
        await deny(() => accept(db, id), "42501", unavailable);
        await deny(() => readReport(db, id), "42501", unavailable);
        await as(db, recipient);
        assertEquals((await listGrants(db))[0].relationship, "recipient");
        await deny(() => readReport(db, id), "42501", unavailable);
        await deny(
          () => proposal(db, id, "plan", inertPlan),
          "42501",
          unavailable,
        );
      },
    );

    await t.step(
      "a wrong account cannot list, accept, read, revoke, propose or inspect proposals",
      async () => {
        await as(db, stranger);
        assertEquals(await listGrants(db), []);
        await deny(() => accept(db, id), "42501", unavailable);
        await deny(() => readReport(db, id), "42501", unavailable);
        await deny(() => revoke(db, id), "42501", unavailable);
        await deny(
          () => proposal(db, id, "recipe", inertRecipe),
          "42501",
          unavailable,
        );
        await deny(() => readProposals(db, id), "42501", unavailable);
        await deny(() => readReport(db, unknown), "42501", unavailable);
      },
    );

    await t.step(
      "foreign recipients and out-of-scope rows are rejected atomically",
      async () => {
        await as(db, owner);
        await deny(() => invite(db, owner), "22023");
        await deny(() => invite(db, unknown), "22023");
        for (
          const badScopes of [[], ["other"], ["nutrition", "nutrition"], [
            "nutrition",
            null,
          ], null]
        ) {
          await deny(() => invite(db, recipient, badScopes), "22023");
        }
        const sleep = validDays[1];
        const bad: unknown[] = [
          [...validDays, { ...sleep, day: "2026-02-04" }],
          [...validDays, { ...sleep, day: "2026-01-31" }],
          [...validDays, { ...sleep, day: "2026-02-30" }],
          [validDays[0], {
            ...sleep,
            scope: "progress",
            metrics: { weight_kg: 56 },
          }],
          [validDays[0], { ...sleep, metrics: { weight_kg: 56 } }],
          [validDays[0], { ...sleep, metrics: { sleep_minutes: "300" } }],
          [validDays[0], { ...sleep, metrics: { sleep_minutes: -1 } }],
          [validDays[0], { ...sleep, metrics: {} }],
          [validDays[0], { ...sleep, sourceOwner: anotherOwner }],
          [validDays[0], validDays[0]],
          [validDays[0], null],
          { days: validDays },
        ];
        for (const attempt of bad) {
          await deny(
            () => invite(db, recipient, ["nutrition", "sleep"], attempt),
            "22023",
          );
        }
        await deny(
          () =>
            invite(
              db,
              recipient,
              ["nutrition"],
              [],
              "2026-02-04",
              "2026-02-01",
            ),
          "22023",
        );
        assertEquals((await listGrants(db)).map((g) => g.id), [id]);
      },
    );

    await t.step(
      "recipient acceptance opens exactly two inclusive boundary rows and no other grant",
      async () => {
        await as(db, anotherOwner);
        const other = await invite(db, stranger);
        await as(db, recipient);
        await accept(db, id);
        await accept(db, id);
        await deny(() => readReport(db, other), "42501", unavailable);
        await deny(() => revoke(db, id), "42501", unavailable);
        const share = await readReport(db, id);
        assertEquals(share.scopes, ["nutrition", "sleep"]);
        assertEquals(share.data_from, "2026-02-01");
        assertEquals(share.data_through, "2026-02-03");
        assertEquals(share.days, validDays);
        assertEquals(Object.keys(share).sort(), [
          "access_expires_at",
          "data_from",
          "data_through",
          "days",
          "scopes",
        ]);
      },
    );

    await t.step(
      "read projection excludes even admin-seeded rows outside day and scope",
      async () => {
        await db.exec("reset role");
        await db.query(
          "insert into bil_specialist_private.daily_snapshot (grant_id,local_day,scope,metrics) " +
            "values ($1,'2026-01-31','nutrition','{\"energy_kcal\":777}')," +
            "($1,'2026-02-01','progress','{\"weight_kg\":777}')",
          [id],
        );
        await as(db, recipient);
        assertEquals((await readReport(db, id)).days, validDays);
        await as(db, owner);
        await deny(() => readReport(db, id), "42501", unavailable);
      },
    );

    await t.step(
      "an expired invite cannot be accepted even while its report-access deadline is future",
      async () => {
        await as(db, owner);
        const expired = await invite(db);
        await db.exec("reset role");
        await db.query(
          "update bil_specialist_private.grants set created_at=clock_timestamp()-interval '3 days', " +
            "invite_expires_at=clock_timestamp()-interval '1 day' where id=$1",
          [expired],
        );
        await as(db, recipient);
        await deny(() => accept(db, expired), "42501", unavailable);
        await deny(() => readReport(db, expired), "42501", unavailable);
        assertEquals(
          (await listGrants(db)).some((row) => row.id === expired),
          false,
        );
        await as(db, owner);
        assertEquals(
          (await listGrants(db)).find((row) => row.id === expired)?.status,
          "expired",
        );
      },
    );

    await t.step(
      "an already accepted invite stays valid until the independent access expiry",
      async () => {
        await db.exec("reset role");
        await db.query(
          "update bil_specialist_private.grants set created_at=clock_timestamp()-interval '3 days', " +
            "accepted_at=clock_timestamp()-interval '2 days', invite_expires_at=clock_timestamp()-interval '1 day' " +
            "where id=$1",
          [id],
        );
        await as(db, recipient);
        assertEquals((await readReport(db, id)).days, validDays);
      },
    );

    await t.step(
      "only the specialist sends private proposals and the owner can paginate them without applying them",
      async () => {
        await as(db, recipient);
        await deny(
          () =>
            proposal(db, id, "recipe", {
              ...inertRecipe,
              owner_id: anotherOwner,
            }),
          "22023",
        );
        await deny(
          () =>
            proposal(db, id, "plan", {
              ...inertPlan,
              actions: [{ privateHealth: 10 }],
            }),
          "22023",
        );
        await deny(() => proposal(db, id, "publish", inertPlan), "22023");
        await deny(
          () => proposal(db, id, "plan", { title: "", actions: ["Invalid"] }),
          "22023",
        );
        const recipeId = await proposal(
          db,
          id,
          "recipe",
          inertRecipe,
          requestId,
        );
        assertEquals(
          await proposal(db, id, "recipe", inertRecipe, requestId),
          recipeId,
        );
        await deny(
          () => proposal(db, id, "plan", inertPlan, requestId),
          "22023",
        );
        const planId = await proposal(db, id, "plan", inertPlan);
        await deny(() => readProposals(db, id), "42501", unavailable);
        await as(db, owner);
        await deny(
          () => proposal(db, id, "recipe", inertRecipe),
          "42501",
          unavailable,
        );
        const proposals = await readProposals(db, id);
        assertEquals(proposals.map((p) => p.id), [
          Number(recipeId),
          Number(planId),
        ]);
        assertEquals(proposals.map((p) => p.kind), ["recipe", "plan"]);
        assertEquals(proposals.map((p) => p.payload), [inertRecipe, inertPlan]);
        assertEquals(
          (await readProposals(db, id, Number(recipeId)))[0].payload,
          inertPlan,
        );
        await db.exec("reset role");
        assertEquals(
          await result<unknown>(
            db,
            "select jsonb_agg(jsonb_build_object('revision',revision,'payload',payload)) result from public.bil_smart_plan_sync_state",
          ),
          [{ revision: 7, payload: { existing: true } }],
        );
      },
    );

    await t.step(
      "access expiry blocks report read, proposal write/read and accept",
      async () => {
        await as(db, owner);
        const later = await invite(db);
        await as(db, recipient);
        await accept(db, later);
        await proposal(db, later, "plan", inertPlan);
        await db.exec("reset role");
        await db.query(
          "update bil_specialist_private.grants set created_at=clock_timestamp()-interval '4 days', " +
            "accepted_at=clock_timestamp()-interval '3 days', " +
            "invite_expires_at=clock_timestamp()-interval '2 days', " +
            "access_expires_at=clock_timestamp()-interval '1 day' where id=$1",
          [later],
        );
        await as(db, recipient);
        await deny(() => readReport(db, later), "42501", unavailable);
        await deny(() => accept(db, later), "42501", unavailable);
        await deny(
          () => proposal(db, later, "plan", inertPlan),
          "42501",
          unavailable,
        );
        assertEquals(
          (await listGrants(db)).some((row) => row.id === later),
          false,
        );
        await as(db, owner);
        await deny(() => readProposals(db, later), "42501", unavailable);
      },
    );

    await t.step(
      "owner revocation immediately disables reads, accepts and writes, and purges shared payloads",
      async () => {
        await as(db, owner);
        await revoke(db, id);
        await revoke(db, id);
        await deny(
          () =>
            invite(
              db,
              recipient,
              ["nutrition", "sleep"],
              validDays,
              "2026-02-01",
              "2026-02-03",
              requestId,
            ),
          "22023",
        );
        assertEquals(
          (await listGrants(db)).find((row) => row.id === id)?.status,
          "revoked",
        );
        await deny(() => readProposals(db, id), "42501", unavailable);
        await as(db, recipient);
        await deny(() => readReport(db, id), "42501", unavailable);
        await deny(() => accept(db, id), "42501", unavailable);
        await deny(
          () => proposal(db, id, "plan", inertPlan),
          "42501",
          unavailable,
        );
        assertEquals(
          (await listGrants(db)).some((row) => row.id === id),
          false,
        );
        await db.exec("reset role");
        for (const table of ["daily_snapshot", "proposals"]) {
          assertEquals(
            await result<number>(
              db,
              "select count(*)::int result from bil_specialist_private." +
                table + " where grant_id=$1",
              [id],
            ),
            0,
          );
        }
      },
    );

    await t.step(
      "deleting either account removes dependent grants, reports and proposals",
      async () => {
        await as(db, owner);
        const left = await invite(db);
        await as(db, anotherOwner);
        const right = await invite(db, stranger);
        await as(db, recipient);
        await accept(db, left);
        await proposal(db, left, "plan", inertPlan);
        await as(db, stranger);
        await accept(db, right);
        await proposal(db, right, "recipe", inertRecipe);
        await db.exec("reset role");
        await db.query("delete from auth.users where id in ($1,$2)", [
          owner,
          stranger,
        ]);
        for (const table of ["daily_snapshot", "proposals"]) {
          assertEquals(
            await result<number>(
              db,
              "select count(*)::int result from bil_specialist_private." +
                table + " where grant_id in ($1,$2)",
              [left, right],
            ),
            0,
          );
        }
        assertEquals(
          await result<number>(
            db,
            "select count(*)::int result from bil_specialist_private.grants where id in ($1,$2)",
            [left, right],
          ),
          0,
        );
      },
    );
  } finally {
    await db.close();
  }
});
