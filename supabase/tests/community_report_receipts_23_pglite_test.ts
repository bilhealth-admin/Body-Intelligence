import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";

const firstMember = "11111111-1111-4111-8111-111111111111";
const secondMember = "22222222-2222-4222-8222-222222222222";
const commentId = "33333333-3333-4333-8333-333333333333";
const postId = "44444444-4444-4444-8444-444444444444";
const circleId = "55555555-5555-4555-8555-555555555555";

async function functionFromMigration(
  file: string,
  name: string,
  ending: string,
): Promise<string> {
  const sql = await Deno.readTextFile(
    new URL(`../migrations/${file}`, import.meta.url),
  );
  const declaration = sql.match(
    new RegExp(`create (?:or replace )?function public\\.${name}\\(`),
  );
  if (!declaration || declaration.index === undefined) {
    throw new Error(`Missing existing RPC ${name}`);
  }
  const stop = sql.indexOf(ending, declaration.index);
  if (stop < 0) throw new Error(`Missing end of existing RPC ${name}`);
  return sql.slice(declaration.index, stop + ending.length);
}

Deno.test("existing comment and circle RPCs retain original notes and isolate reporters", async () => {
  const db = new PGlite();
  try {
    // The actual RPC definitions are loaded from the migrations. Their
    // surrounding account, policy and visibility services are fixture inputs.
    await db.exec(`
      create role anon;
      create role authenticated;
      create schema auth;
      create schema private;
      create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('test.actor', true), '')::uuid $$;
      create function public.bil_can_use_community() returns boolean language sql stable as
      $$ select auth.uid() is not null $$;
      create function public.bil_social_post_visible_v2(uuid) returns boolean language sql stable as
      $$ select current_setting('test.visible', true) = 'on' $$;
      create function public.bil_social_member_visible_v2(uuid) returns boolean language sql stable as
      $$ select true $$;
      create function public.bil_consume_rate_limit(text, integer, integer) returns void language sql as
      $$ select null::void $$;
      create function private.bil_circle_member_v1() returns uuid language sql stable as
      $$ select auth.uid() $$;
      create function private.bil_circle_visible_v1(uuid) returns boolean language sql stable as
      $$ select current_setting('test.visible', true) = 'on' $$;
      create table public.bil_social_comments_v2 (
        id uuid primary key, post_id uuid, author_id uuid, parent_id uuid,
        deleted_at timestamptz, removed_at timestamptz
      );
      create table public.bil_social_comment_reports_v2 (
        comment_id uuid, reporter_id uuid, reason text, unique(comment_id, reporter_id)
      );
      create table public.bil_community_circles (id uuid primary key, slug text, active boolean);
      create table public.bil_circle_reports_v1 (
        id uuid primary key default gen_random_uuid(), circle_id uuid, reporter_id uuid,
        reason text, created_at timestamptz default now(), reviewed_at timestamptz
      );
      alter table public.bil_social_comment_reports_v2 enable row level security;
      alter table public.bil_circle_reports_v1 enable row level security;
    `);
    await db.exec(
      await functionFromMigration(
        "20260908182100_community_social_handle_backfill_and_reply_visibility.sql",
        "bil_social_report_comment_v2",
        "$function$;",
      ),
    );
    await db.exec(
      await functionFromMigration(
        "20261019071841_community_circle_reviewed_management_v1.sql",
        "bil_report_circle_v1",
        "end $$;",
      ),
    );
    await db.exec(`
      revoke execute on function public.bil_social_report_comment_v2(uuid,text),
        public.bil_report_circle_v1(text,text) from public;
      grant execute on function public.bil_social_report_comment_v2(uuid,text),
        public.bil_report_circle_v1(text,text) to authenticated;
      set test.visible = 'on';
    `);
    await db.query(
      "insert into public.bil_social_comments_v2(id,post_id,author_id) values($1,$2,$3)",
      [commentId, postId, secondMember],
    );
    await db.query(
      "insert into public.bil_community_circles values($1,'synthetic-circle',true)",
      [circleId],
    );
    const reportComment = (note: string) =>
      db.query("select public.bil_social_report_comment_v2($1,$2)", [
        commentId,
        note,
      ]);
    const reportCircle = async (note: string) =>
      (await db.query<{ receipt: string }>(
        "select public.bil_report_circle_v1('synthetic-circle',$1) as receipt",
        [note],
      )).rows[0].receipt;
    await db.exec("set role anon");
    await assertRejects(
      () => reportComment("unauthorized synthetic note"),
      Error,
      "permission denied",
    );
    await assertRejects(
      () => reportCircle("unauthorized synthetic note"),
      Error,
      "permission denied",
    );
    await db.exec("set role authenticated");
    await db.query("select set_config('test.actor',$1,false)", [firstMember]);
    const first = await reportComment("first note on comment");
    const duplicate = await reportComment("changed note on comment");
    assertEquals(duplicate.rows, first.rows);
    const circle = await reportCircle("first note on circle");
    assertEquals(await reportCircle("changed note on circle"), circle);
    await assertRejects(
      () => db.query("select * from public.bil_social_comment_reports_v2"),
      Error,
      "permission denied",
    );
    await db.query("select set_config('test.actor',$1,false)", [secondMember]);
    await reportComment("second member comment");
    await reportCircle("second member circle");
    await db.exec("set test.visible = 'off'");
    await assertRejects(
      () => reportComment("inaccessible comment"),
      Error,
      "comment_unavailable",
    );
    await assertRejects(
      () => reportCircle("inaccessible circle"),
      Error,
      "circle_unavailable",
    );
    await db.exec("reset role");
    assertEquals(
      (await db.query(
        "select reporter_id, reason from public.bil_social_comment_reports_v2 order by reporter_id",
      )).rows,
      [
        { reporter_id: firstMember, reason: "first note on comment" },
        { reporter_id: secondMember, reason: "second member comment" },
      ],
    );
    assertEquals(
      (await db.query(
        "select reporter_id, reason from public.bil_circle_reports_v1 order by reporter_id",
      )).rows,
      [
        { reporter_id: firstMember, reason: "first note on circle" },
        { reporter_id: secondMember, reason: "second member circle" },
      ],
    );
  } finally {
    await db.close();
  }
});
