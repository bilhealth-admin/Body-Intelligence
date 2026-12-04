import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const owner = "d2000000-0000-4000-8000-000000000001";
const specialist = "d2000000-0000-4000-8000-000000000002";
const stranger = "d2000000-0000-4000-8000-000000000003";
const request = "d2000000-0000-4000-8000-000000000100";

async function result<T>(db: PGlite, sql: string, args: unknown[] = []) {
  return (await db.query<{ result: T }>(sql, args)).rows[0].result;
}

async function actor(db: PGlite, id: string | null, role = "authenticated") {
  await db.exec("reset role");
  await db.query(
    "select set_config('request.jwt.claim.sub',$1,false), " +
      "set_config('request.jwt.claims',$2,false)",
    [id ?? "", JSON.stringify({ sub: id, role, is_anonymous: false })],
  );
  await db.exec(role === "anon" ? "set role anon" : "set role authenticated");
}

async function denied(action: () => Promise<unknown>, code = "42501") {
  const error = await assertRejects(action);
  assertEquals((error as { code?: string }).code, code);
}

const lookup = (db: PGlite, code: string) =>
  result<Record<string, unknown> | null>(
    db,
    "select public.bil_social_resolve_public_code_v2($1) result",
    [code],
  );
const report = (db: PGlite, grant: string) =>
  result<Record<string, unknown>>(
    db,
    "select public.bil_specialist_report_v1($1) result",
    [grant],
  );

Deno.test("Social public-code lookup hands off to separately consented specialist access", async (t) => {
  const db = new PGlite(); // Disposable WASM Postgres; no hosted client or keys.
  try {
    await db.exec(
      "create role anon; create role authenticated; create role service_role; " +
        "create role supabase_auth_admin; create role dashboard_user;",
    );
    const baseline = new URL(
      "./fixtures/community_message_baseline/",
      import.meta.url,
    );
    for (const file of ["schema.sql", "functions.sql", "contracts.sql"]) {
      await db.exec(await Deno.readTextFile(new URL(file, baseline)));
    }
    // The message fixture omits posts. Supply only the unchanged table DDL and
    // moderation columns required to compile the full Social v2 migration.
    const foundation = await Deno.readTextFile(
      new URL(
        "../migrations/202608020002_bil_community_foundation.sql",
        import.meta.url,
      ),
    );
    const postTable = foundation.match(
      /create table if not exists public\.bil_community_posts\s*\([\s\S]*?\n\);/gi,
    );
    assertEquals(postTable?.length, 1);
    await db.exec(postTable![0]);
    const moderation = await Deno.readTextFile(
      new URL(
        "../migrations/20260904030000_community_post_human_moderation.sql",
        import.meta.url,
      ),
    );
    const postColumns = moderation.match(
      /alter table public\.bil_community_posts\s+add column if not exists moderation_status[\s\S]*?;/gi,
    );
    assertEquals(postColumns?.length, 1);
    await db.exec(postColumns![0]);
    // Apply full source migrations, including their dependency/ACL assertions.
    // Eligibility, visibility and rate-limit functions are not stubbed here.
    for (
      const file of [
        "20260908013800_bil_community_social_v2.sql",
        "20260908181600_harden_rate_limit_contract.sql",
        "20260908181700_community_social_saves_and_public_codes.sql",
        "20260929050616_fix_community_qr_friend_card_visibility.sql",
        "20261128203008_bil_specialist_scoped_consent_v1.sql",
        "20261128204120_bil_specialist_retention_v1.sql",
      ]
    ) {
      await db.exec(
        await Deno.readTextFile(
          new URL(`../migrations/${file}`, import.meta.url),
        ),
      );
    }
    await db.query(
      "insert into auth.users(id,email) values " +
        "($1,'owner@example.invalid'),($2,'specialist@example.invalid'),($3,'stranger@example.invalid')",
      [owner, specialist, stranger],
    );
    await db.query(
      "insert into public.bil_public_profiles " +
        "(user_id,display_name,discoverable,allow_friend_requests,profile_visibility) values " +
        "($1,'Owner',true,true,'public'),($2,'Specialist',true,true,'public'),($3,'Stranger',true,true,'public')",
      [owner, specialist, stranger],
    );
    let code = "";
    let grant = "";

    await t.step(
      "recipient obtains an opaque code through the original identity and issuance RPCs",
      async () => {
        await actor(db, specialist);
        const issued = await result<Record<string, unknown>>(
          db,
          "select public.bil_social_public_code_v2() result",
        );
        code = issued.code as string;
        assertEquals(/^[a-f0-9]{32}$/.test(code), true);
        assertEquals(issued.uri, `bil://community/member/${code}`);
        assertEquals(typeof issued.handle, "string");
        for (
          const table of ["bil_social_handles_v2", "bil_social_public_codes_v2"]
        ) {
          await denied(() => db.query(`select * from public.${table}`));
        }
      },
    );

    await t.step(
      "guest and absent session cannot resolve; malformed and unknown codes disclose nothing",
      async () => {
        await actor(db, null, "anon");
        await denied(() => lookup(db, code));
        await actor(db, null);
        await denied(() => lookup(db, code));
        await actor(db, owner);
        assertEquals(await lookup(db, "not-a-bil-code"), null);
        assertEquals(await lookup(db, "0".repeat(32)), null);
        const found = await lookup(db, code);
        assertEquals(found?.user_id, specialist);
        assertEquals(found?.relationship, "none");
        assertEquals(Object.keys(found!).sort(), [
          "avatar_url",
          "display_name",
          "handle",
          "relationship",
          "user_id",
        ]);
      },
    );

    await t.step(
      "actual block, profile visibility, suspension and rate contract remain authoritative",
      async () => {
        await db.exec("reset role");
        await db.query(
          "insert into public.bil_blocks(blocker_id,blocked_id) values($1,$2)",
          [specialist, owner],
        );
        await actor(db, owner);
        assertEquals(await lookup(db, code), null);
        await db.exec("reset role");
        await db.query(
          "delete from public.bil_blocks where blocker_id=$1 and blocked_id=$2",
          [specialist, owner],
        );
        await db.query(
          "update public.bil_public_profiles set discoverable=false where user_id=$1",
          [specialist],
        );
        await actor(db, owner);
        assertEquals(await lookup(db, code), null);
        await db.exec("reset role");
        await db.query(
          "update public.bil_public_profiles set discoverable=true where user_id=$1",
          [specialist],
        );
        await db.query(
          "insert into private.bil_community_member_access(user_id,suspended,reason) values($1,true,'fixture')",
          [owner],
        );
        await actor(db, owner);
        await denied(() => lookup(db, code));
        await db.exec("reset role");
        await db.query(
          "delete from private.bil_community_member_access where user_id=$1",
          [owner],
        );
        await actor(db, owner);
        await denied(
          () =>
            db.query(
              "select public.bil_consume_rate_limit('community_public_code_resolve_v2',999,60)",
            ),
          "22023",
        );
      },
    );

    await t.step(
      "explicit QR permits a friends-only card without exposing its profile or relaxing private accounts",
      async () => {
        await db.exec("reset role");
        assertEquals(
          await result<string>(
            db,
            "select pg_catalog.md5(pg_catalog.pg_get_functiondef('public.bil_social_resolve_public_code_v2(text)'::regprocedure)) result",
          ),
          "182c3d571716f548eb35e0232e4c302e",
        );
        await db.query(
          "update public.bil_public_profiles set profile_visibility='friends' where user_id=$1",
          [specialist],
        );
        await actor(db, owner);
        await denied(() =>
          db.query("select public.bil_social_profile_visible_v2($1)", [
            specialist,
          ])
        );
        // Inspect the private predicate with the same JWT claims, then return
        // to the app role for public discovery and separately scoped consent.
        await db.exec("reset role");
        assertEquals(
          await result<boolean>(
            db,
            "select public.bil_social_profile_visible_v2($1) result",
            [specialist],
          ),
          false,
        );
        await actor(db, owner);
        const card = await lookup(db, code);
        assertEquals(card?.user_id, specialist);
        assertEquals(card?.relationship, "none");
        assertEquals(Object.keys(card!).sort(), [
          "avatar_url",
          "display_name",
          "handle",
          "relationship",
          "user_id",
        ]);

        await db.exec("reset role");
        await db.query(
          "update public.bil_public_profiles set allow_friend_requests=false where user_id=$1",
          [specialist],
        );
        await actor(db, owner);
        assertEquals(await lookup(db, code), null);
        await db.exec("reset role");
        await db.query(
          "update public.bil_public_profiles set allow_friend_requests=true, profile_visibility='private' where user_id=$1",
          [specialist],
        );
        await actor(db, owner);
        assertEquals(await lookup(db, code), null);

        await db.exec("reset role");
        await db.query(
          "update public.bil_public_profiles set profile_visibility='friends' where user_id=$1",
          [specialist],
        );
        await actor(db, owner);
        assertEquals((await lookup(db, code))?.user_id, specialist);
      },
    );

    await t.step(
      "owner's resolved recipient receives only an explicitly scoped invitation",
      async () => {
        const found = await lookup(db, code);
        assertEquals(found?.user_id, specialist);
        grant = await result<string>(
          db,
          "select public.bil_specialist_invite_v1($1,$2,$3,$4,$5,$6,$7,$8) result",
          [
            request,
            found!.user_id,
            ["nutrition"],
            "2026-03-08",
            "2026-03-08",
            new Date(Date.now() + 86_400_000).toISOString(),
            new Date(Date.now() + 7 * 86_400_000).toISOString(),
            JSON.stringify([{
              day: "2026-03-08",
              scope: "nutrition",
              metrics: { energy_kcal: 0 },
            }]),
          ],
        );
        await actor(db, specialist);
        await denied(() => report(db, grant));
      },
    );

    await t.step(
      "public discovery code is not consent or a bearer credential for another account",
      async () => {
        await actor(db, stranger);
        assertEquals((await lookup(db, code))?.user_id, specialist);
        await denied(() =>
          db.query("select public.bil_specialist_accept_v1($1)", [grant])
        );
        await denied(() => report(db, grant));
        await denied(() =>
          db.query("select public.bil_specialist_revoke_v1($1)", [grant])
        );
        assertEquals(
          await result(db, "select public.bil_specialist_grants_v1() result"),
          [],
        );
      },
    );

    await t.step(
      "intended specialist accepts; code rotation does not silently move the existing consent",
      async () => {
        await actor(db, specialist);
        await db.query("select public.bil_specialist_accept_v1($1)", [grant]);
        const allowed = await report(db, grant);
        assertEquals(allowed.scopes, ["nutrition"]);
        assertEquals(allowed.days, [{
          day: "2026-03-08",
          scope: "nutrition",
          metrics: { energy_kcal: 0 },
        }]);
        const rotated = await result<Record<string, unknown>>(
          db,
          "select public.bil_social_rotate_public_code_v2() result",
        );
        const oldCode = code;
        code = rotated.code as string;
        assertEquals(code === oldCode, false);
        await actor(db, owner);
        assertEquals(await lookup(db, oldCode), null);
        assertEquals((await lookup(db, code))?.user_id, specialist);
        await actor(db, specialist);
        assertEquals((await report(db, grant)).days, allowed.days);
      },
    );

    await t.step(
      "owner revocation blocks report while leaving the public discovery choice intact",
      async () => {
        await actor(db, owner);
        await db.query("select public.bil_specialist_revoke_v1($1)", [grant]);
        assertEquals((await lookup(db, code))?.user_id, specialist);
        await actor(db, specialist);
        await denied(() => report(db, grant));
        await db.exec("reset role");
        assertEquals(
          await result(
            db,
            "select count(*)::int result from bil_specialist_private.daily_snapshot where grant_id=$1",
            [grant],
          ),
          0,
        );
        assertEquals(
          await result(
            db,
            "select discoverable result from public.bil_public_profiles where user_id=$1",
            [specialist],
          ),
          true,
        );
      },
    );
  } finally {
    await db.close();
  }
});
