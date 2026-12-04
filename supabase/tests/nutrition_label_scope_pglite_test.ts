import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";

const owner = "a0000000-0000-4000-8000-000000000001";
const other = "a0000000-0000-4000-8000-000000000002";
const key = "test-label-qr-000001";
const requestId = `nutrition-label:${key}`;
const digest = "a".repeat(64);
const receipt = {
  schema_version: 1,
  request_id: key,
  purpose: "nutrition_label_ocr",
  response_locale: "ar",
  fields: [{ field: "energy", raw_text: "١٢" }],
};

// This fixture exercises the production migration in PostgreSQL. The legacy
// shared quota functions and cron scheduler are explicit local test doubles.
async function setup() {
  const db = new PGlite();
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema auth; create schema private; create schema cron;
    create table auth.users(id uuid primary key);
    insert into auth.users values ('${owner}'), ('${other}');
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('test.uid',true),'')::uuid $$;
    create function auth.jwt() returns jsonb language sql stable as $$
      select jsonb_build_object('role',current_setting('test.role',true)) $$;
    create table public.bil_consent_receipts(user_id uuid references auth.users(id),
      purpose text not null, policy_version text not null, granted boolean not null,
      recorded_at timestamptz not null default now(), primary key(user_id,purpose,policy_version),
      constraint bil_consent_receipts_purpose_check check (purpose in ('camera','meal_vision_nutrition_ai')));
    create function public.bil_record_consent(text,text,boolean) returns void language sql as $$
      insert into public.bil_consent_receipts(user_id,purpose,policy_version,granted)
      values(auth.uid(),$1,$2,$3) $$;
    create table public.bil_ai_credit_config(plan_id text primary key,weekly_limit bigint,monthly_limit bigint);
    insert into public.bil_ai_credit_config values ('free',0,0),('ai_coach',2500,10000);
    create function public.bil_resolve_ai_allowance_plan(uuid) returns text language sql stable as $$
      select case when $1 = '${owner}'::uuid then 'ai_coach' else 'free' end $$;
    create table public.bil_ai_credit_balances(owner_id uuid primary key,granted bigint,used bigint,reserved bigint);
    create table public.bil_ai_usage_events(owner_id uuid,request_id text,capability text,state text,
      reservation_expires_at timestamptz,credit_paid_debit bigint default 0,settlements integer default 0,
      primary key(owner_id,request_id,capability));
    create function public.bil_reserve_ai_usage(uuid,text,text,numeric) returns jsonb language plpgsql as $$
    begin
      if current_setting('test.denial',true) = 'reserve' then raise exception 'ai_usage_exhausted'; end if;
      insert into public.bil_ai_usage_events(owner_id,request_id,capability,state,reservation_expires_at)
        values($1,$2,$3,'reserved',now()+interval '15 minutes');
      return jsonb_build_object('duplicate',false,'state','reserved');
    end; $$;
    create function public.bil_settle_ai_usage(uuid,text,text,boolean,text,text,integer,integer,integer,numeric)
    returns jsonb language plpgsql as $$
    declare v_state text;
    begin
      if $4 and current_setting('test.denial',true) = 'settle' then raise exception 'ai_usage_exhausted'; end if;
      update public.bil_ai_usage_events set settlements=settlements+1,
        state=case when $4 and reservation_expires_at > now() then 'succeeded' else 'refunded' end
      where owner_id=$1 and request_id=$2 and capability=$3 and state='reserved' returning state into v_state;
      if found then return jsonb_build_object('duplicate',false,'state',v_state); end if;
      select state into strict v_state from public.bil_ai_usage_events
        where owner_id=$1 and request_id=$2 and capability=$3;
      return jsonb_build_object('duplicate',true,'state',v_state);
    end; $$;
    create table cron.job(jobname text, expression text, command text);
    create function cron.schedule(text,text,text) returns bigint language sql as $$
      insert into cron.job values ($1,$2,$3) returning 1::bigint $$;
  `);
  await db.exec(
    await Deno.readTextFile(
      new URL(
        "../migrations/20261203021300_bil_nutrition_label_scope_v1.sql",
        import.meta.url,
      ),
    ),
  );
  return db;
}

async function scalar<T>(
  db: PGlite,
  expression: string,
  parameters: unknown[] = [],
) {
  const result = await db.query<{ value: T }>(
    `select ${expression} as value`,
    parameters,
  );
  return result.rows[0].value;
}

function identity(db: PGlite, role: string, id = "") {
  return db.query(
    "select set_config('test.role',$1,false),set_config('test.uid',$2,false)",
    [role, id],
  );
}

async function allow(db: PGlite, value: boolean, id = owner) {
  await identity(db, "authenticated", id);
  assert(
    await scalar(db, "public.bil_record_nutrition_label_consent_v1($1,'1')", [
      value,
    ]),
  );
  await identity(db, "service_role");
}

function reserve(db: PGlite, id = owner, hash = digest) {
  return scalar<
    { state: string; reservation_id?: string; response_body?: unknown }
  >(
    db,
    "public.bil_reserve_nutrition_label_v1($1,$2,$3)",
    [id, requestId, hash],
  );
}

function settle(
  db: PGlite,
  reservation: string,
  success = true,
  result = receipt,
  id = owner,
) {
  return scalar<boolean>(
    db,
    "public.bil_settle_nutrition_label_v1($1,$2,$3,$4,$5,$6::jsonb,30,40,0.001)",
    [
      id,
      requestId,
      digest,
      reservation,
      success,
      success ? JSON.stringify(result) : null,
    ],
  );
}

Deno.test("label consent appends a purpose and restricts API and row access", async () => {
  const db = await setup();
  try {
    await identity(db, "authenticated", owner);
    await db.exec(
      "select public.bil_record_consent('camera','1',true),public.bil_record_consent('meal_vision_nutrition_ai','1',true)",
    );
    await assertRejects(() =>
      scalar(db, "public.bil_record_nutrition_label_consent_v1(true,'2')")
    );
    await assertRejects(() =>
      scalar(db, "public.bil_record_nutrition_label_consent_v1(null,'1')")
    );
    await assertRejects(() => reserve(db));
    assertEquals(
      await scalar(
        db,
        "has_function_privilege('anon','public.bil_record_nutrition_label_consent_v1(boolean,text)','EXECUTE')",
      ),
      false,
    );
    assertEquals(
      await scalar(
        db,
        "has_table_privilege('service_role','private.bil_nutrition_label_requests','SELECT')",
      ),
      false,
    );
    assertEquals(
      await scalar(
        db,
        "has_function_privilege('authenticated','public.bil_nutrition_label_eligible_v1(uuid)','EXECUTE')",
      ),
      false,
    );
    await allow(db, true);
    assertEquals(
      await scalar(
        db,
        "public.bil_is_nutrition_label_consent_current_v1($1,'1')",
        [owner],
      ),
      true,
    );
    assertEquals(
      await scalar(
        db,
        "public.bil_is_nutrition_label_consent_current_v1($1,'1')",
        [other],
      ),
      false,
    );
    assertEquals(
      await scalar(
        db,
        "public.bil_is_nutrition_label_consent_current_v1($1,'2')",
        [owner],
      ),
      false,
    );
    assertEquals((await reserve(db, other)).state, "consent_required");
  } finally {
    await db.close();
  }
});

Deno.test("owner and digest bind one reservation and one settled receipt", async () => {
  const db = await setup();
  try {
    await allow(db, true);
    const r = await reserve(db);
    assert(r.reservation_id);
    assertEquals((await reserve(db)).state, "in_progress");
    assertEquals(
      (await reserve(db, owner, "b".repeat(64))).state,
      "payload_mismatch",
    );
    assertEquals(
      await settle(db, r.reservation_id, true, receipt, other),
      false,
    );
    assertEquals(await settle(db, r.reservation_id), true);
    assertEquals(await settle(db, r.reservation_id), true);
    assertEquals(
      await settle(db, r.reservation_id, true, {
        ...receipt,
        response_locale: "en",
      }),
      false,
    );
    assertEquals(await reserve(db), {
      state: "cached",
      response_body: receipt,
    });
    assertEquals(
      await scalar(db, "(select settlements from public.bil_ai_usage_events)"),
      1,
    );
  } finally {
    await db.close();
  }
});

Deno.test("revoking consent erases receipts and invalidates a pending provider response across regrant", async () => {
  const db = await setup();
  try {
    await allow(db, true);
    const r = await reserve(db);
    assert(r.reservation_id);
    await allow(db, false);
    assertEquals((await reserve(db)).state, "consent_required");
    await allow(db, true);
    assertEquals(await settle(db, r.reservation_id), false);
    assertEquals(
      await scalar(db, "(select state from public.bil_ai_usage_events)"),
      "refunded",
    );
    assertEquals((await reserve(db)).state, "request_expired");
    const secondId = "nutrition-label:test-label-qr-000002";
    const second = await scalar<{ reservation_id: string }>(
      db,
      "public.bil_reserve_nutrition_label_v1($1,$2,$3)",
      [owner, secondId, digest],
    );
    assertEquals(
      await scalar(
        db,
        "public.bil_settle_nutrition_label_v1($1,$2,$3,$4,true,$5::jsonb,null,null,null)",
        [
          owner,
          secondId,
          digest,
          second.reservation_id,
          JSON.stringify({ ...receipt, request_id: "test-label-qr-000002" }),
        ],
      ),
      true,
    );
    await allow(db, false);
    assertEquals(
      await scalar(
        db,
        "(select count(response_body)::int from private.bil_nutrition_label_requests)",
      ),
      0,
    );
  } finally {
    await db.close();
  }
});

Deno.test("Boost gating, reserve rejection and unfunded actual cost never publish a receipt", async () => {
  const db = await setup();
  try {
    await allow(db, true, other);
    assertEquals((await reserve(db, other)).state, "boost_required");
    await db.query(
      "insert into public.bil_ai_credit_balances values($1,100,0,0)",
      [other],
    );
    await db.exec("select set_config('test.denial','reserve',false)");
    assertEquals((await reserve(db, other)).state, "quota_exhausted");
    await db.exec("select set_config('test.denial','settle',false)");
    const r = await reserve(db, other);
    assert(r.reservation_id);
    assertEquals(
      await settle(db, r.reservation_id, true, receipt, other),
      false,
    );
    assertEquals(
      await scalar(db, "(select state from public.bil_ai_usage_events)"),
      "refunded",
    );
    assertEquals(
      await scalar(
        db,
        "(select response_body from private.bil_nutrition_label_requests)",
      ),
      null,
    );
  } finally {
    await db.close();
  }
});

Deno.test("expiry removes OCR receipt on schedule and a purged receipt cannot trigger a second charge", async () => {
  const db = await setup();
  try {
    await allow(db, true);
    const r = await reserve(db);
    assert(r.reservation_id);
    assertEquals(await settle(db, r.reservation_id), true);
    await db.exec(
      "update private.bil_nutrition_label_requests set expires_at=now()-interval '1 second'",
    );
    assertEquals((await reserve(db)).state, "request_expired");
    assertEquals(
      await scalar(
        db,
        "(select expression from cron.job where jobname='bil-nutrition-label-receipt-purge')",
      ),
      "* * * * *",
    );
    const purge = await scalar<string>(db, "(select command from cron.job)");
    await db.exec(purge);
    assertEquals(
      await scalar(
        db,
        "(select count(*)::int from private.bil_nutrition_label_requests)",
      ),
      0,
    );
    assertEquals((await reserve(db)).state, "request_expired");
    assertEquals(
      await scalar(db, "(select settlements from public.bil_ai_usage_events)"),
      1,
    );
  } finally {
    await db.close();
  }
});
