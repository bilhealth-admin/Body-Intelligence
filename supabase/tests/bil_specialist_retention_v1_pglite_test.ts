import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const owner = "7f628100-0000-4000-8000-000000000000";
const recipient = "7f628100-0000-4000-8000-000000000099";
const grantId = (n: number) =>
  `7f628200-0000-4000-8000-${String(n).padStart(12, "0")}`;
const requestId = (n: number) =>
  `7f628300-0000-4000-8000-${String(n).padStart(12, "0")}`;

type GrantRetentionRow = {
  id: string;
  purged: boolean;
  has_digest: boolean;
  has_snapshot: boolean;
  has_proposal: boolean;
};

async function rows(db: PGlite) {
  const result = await db.query<GrantRetentionRow>(
    `select g.id, g.contents_purged_at is not null as purged,
      g.request_sha256 is not null as has_digest,
      exists (select 1 from bil_specialist_private.daily_snapshot d
        where d.grant_id = g.id) as has_snapshot,
      exists (select 1 from bil_specialist_private.proposals p
        where p.grant_id = g.id) as has_proposal
     from bil_specialist_private.grants g order by g.id`,
  );
  return result.rows;
}

async function setActor(db: PGlite, actor: string, role = "authenticated") {
  await db.exec("reset role");
  await db.query(
    "select set_config('request.jwt.claim.sub',$1,false), set_config('request.jwt.claims',$2,false)",
    [actor, '{"is_anonymous":false}'],
  );
  await db.exec(`set role ${role}`);
}

async function expectSqlError(action: () => Promise<unknown>, state: string) {
  const error = await assertRejects(action);
  assertEquals((error as { code?: string }).code, state);
}

async function purge(db: PGlite, batch: number) {
  const executed = await db.query<{ count: number }>(
    "select bil_specialist_private.purge_expired_contents($1) as count",
    [batch],
  );
  return executed.rows[0].count;
}

Deno.test("specialist retention purges only ended snapshots and request digests", async (t) => {
  const db = new PGlite();

  try {
    await db.exec(`
      create role anon;
      create role authenticated;
      create role service_role;
      create schema auth;
      create table auth.users (id uuid primary key);
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
      $$;
      create function auth.jwt() returns jsonb language sql stable as $$
        select nullif(current_setting('request.jwt.claims', true), '')::jsonb
      $$;
      grant usage on schema public, auth to anon, authenticated, service_role;
    `);
    for (
      const name of [
        "20261128203008_bil_specialist_scoped_consent_v1.sql",
        "20261128204120_bil_specialist_retention_v1.sql",
      ]
    ) {
      await db.exec(
        await Deno.readTextFile(
          new URL(`../migrations/${name}`, import.meta.url),
        ),
      );
    }
    await db.query("insert into auth.users values ($1), ($2)", [
      owner,
      recipient,
    ]);

    const deadlines = [
      {
        n: 1,
        invite: "-12 hours",
        access: "3 hours",
        accepted: null,
        revoked: null,
      },
      {
        n: 2,
        invite: "-1 day",
        access: "-1 hour",
        accepted: "-2 days",
        revoked: null,
      },
      {
        n: 3,
        invite: "-1 day",
        access: "1 day",
        accepted: "-2 days",
        revoked: null,
      },
      {
        n: 4,
        invite: "3 hours",
        access: "1 day",
        accepted: "-2 days",
        revoked: "-2 hours",
      },
      {
        n: 5,
        invite: "1 day",
        access: "2 days",
        accepted: null,
        revoked: null,
      },
    ];
    for (const row of deadlines) {
      await db.query(
        `insert into bil_specialist_private.grants (
           id, owner_id, request_id, request_sha256, recipient_id, scopes, data_from, data_through,
           created_at, invite_expires_at, access_expires_at, accepted_at, revoked_at
         ) values ($1,$2,$3,decode(repeat('01',32),'hex'),$4,array['nutrition'],
           date '2026-01-01',date '2026-01-01',now()-interval '7 days',
           now()+$5::interval,now()+$6::interval,now()+$7::interval,now()+$8::interval)`,
        [
          grantId(row.n),
          owner,
          requestId(row.n),
          recipient,
          row.invite,
          row.access,
          row.accepted,
          row.revoked,
        ],
      );
      await db.query(
        `insert into bil_specialist_private.daily_snapshot
         values ($1,date '2026-01-01','nutrition','{"energy_kcal":100}')`,
        [grantId(row.n)],
      );
      await db.query(
        `insert into bil_specialist_private.proposals (grant_id, request_id, kind, payload, created_at)
         values ($1,$2,'plan','{"title":"Synthetic only","actions":["Review"]}',now())`,
        [grantId(row.n), requestId(row.n)],
      );
    }

    await t.step(
      "the table rejects unknown metric keys on every write",
      async () => {
        await expectSqlError(
          () =>
            db.query(
              `insert into bil_specialist_private.daily_snapshot
           values ($1,date '2026-01-02','nutrition','{"energy_kcal":100,"unshared_note":3}')`,
              [grantId(3)],
            ),
          "23514",
        );
      },
    );
    await t.step(
      "cleanup is internal and accepts bounded batches only",
      async () => {
        for (const role of ["authenticated", "anon", "service_role"]) {
          await setActor(db, owner, role);
          await expectSqlError(() => purge(db, 1), "42501");
        }
        await db.exec("reset role");
        await expectSqlError(() => purge(db, 0), "22023");
        await expectSqlError(() => purge(db, 129), "22023");
        assertEquals(
          (await rows(db)).filter((row) => row.has_snapshot).length,
          5,
        );
      },
    );

    await t.step(
      "expired invitations, expired accepted access and former revocations purge in deadline order",
      async () => {
        assertEquals(await purge(db, 1), 1);
        assertEquals(
          (await rows(db)).filter((row) => row.purged).map((row) => row.id),
          [grantId(1)],
        );
        assertEquals(await purge(db, 128), 2);
        assertEquals(await purge(db, 128), 0);
        const state = await rows(db);
        for (const n of [1, 2, 4]) {
          assertEquals(state[n - 1], {
            id: grantId(n),
            purged: true,
            has_digest: false,
            has_snapshot: false,
            has_proposal: false,
          });
        }
        for (const n of [3, 5]) {
          assertEquals(state[n - 1], {
            id: grantId(n),
            purged: false,
            has_digest: true,
            has_snapshot: true,
            has_proposal: true,
          });
        }
      },
    );

    await t.step(
      "accepted access with live deadline still works and expired access stays denied",
      async () => {
        await setActor(db, recipient);
        const report = await db.query<{ days: unknown[] }>(
          "select (public.bil_specialist_report_v1($1)->'days') as days",
          [grantId(3)],
        );
        assertEquals(report.rows[0].days.length, 1);
        await expectSqlError(
          () =>
            db.query("select public.bil_specialist_report_v1($1)", [
              grantId(2),
            ]),
          "42501",
        );
        await db.exec("reset role");
      },
    );

    await t.step(
      "explicit revocation clears the payload and keeps the request closed",
      async () => {
        await setActor(db, owner);
        await db.query("select public.bil_specialist_revoke_v1($1)", [
          grantId(3),
        ]);
        await db.query("select public.bil_specialist_revoke_v1($1)", [
          grantId(3),
        ]);
        await expectSqlError(
          () =>
            db.query(
              `select public.bil_specialist_invite_v1(
            $1,$2,array['nutrition'],date '2026-01-01',date '2026-01-01',
            now()+interval '1 day',now()+interval '2 days','[]')`,
              [requestId(3), recipient],
            ),
          "22023",
        );
        await db.exec("reset role");
        assertEquals((await rows(db))[2], {
          id: grantId(3),
          purged: true,
          has_digest: false,
          has_snapshot: false,
          has_proposal: false,
        });
        assertEquals(await purge(db, 64), 0);
      },
    );
  } finally {
    await db.close();
  }
});
