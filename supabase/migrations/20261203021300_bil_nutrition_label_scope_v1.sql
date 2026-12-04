begin;

-- Keep the current consent constraint's entire accepted domain and add one purpose.
lock table public.bil_consent_receipts in access exclusive mode;
do $$
declare
  v_prior text;
begin
  select pg_catalog.pg_get_expr(c.conbin, c.conrelid) into strict v_prior
  from pg_catalog.pg_constraint c
  where c.conrelid = 'public.bil_consent_receipts'::regclass
    and c.conname = 'bil_consent_receipts_purpose_check' and c.contype = 'c';

  alter table public.bil_consent_receipts
    drop constraint bil_consent_receipts_purpose_check;
  execute pg_catalog.format(
    'alter table public.bil_consent_receipts add constraint bil_consent_receipts_purpose_check check ((%s) or purpose = %L)',
    v_prior, 'nutrition_label_ocr'
  );
end;
$$;

create table private.bil_nutrition_label_requests (
  owner_id uuid not null references auth.users(id) on delete cascade,
  request_id text not null,
  payload_digest text not null check (payload_digest ~ '^[a-f0-9]{64}$'),
  reservation_id uuid not null default pg_catalog.gen_random_uuid(),
  consent_recorded_at timestamptz not null,
  expires_at timestamptz not null,
  response_body jsonb,
  primary key (owner_id, request_id)
);
alter table private.bil_nutrition_label_requests enable row level security;
revoke all on private.bil_nutrition_label_requests from public, anon, authenticated, service_role;
create index bil_nutrition_label_requests_expiry_idx
  on private.bil_nutrition_label_requests(expires_at);

create function private.bil_lock_nutrition_label_consent(p_owner_id uuid)
returns void language sql set search_path = '' as $$
  select pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.consent.nutrition_label_ocr.' || p_owner_id::text, 0
  ));
$$;

create function private.bil_nutrition_label_granted_at(p_owner_id uuid)
returns timestamptz language sql stable set search_path = '' as $$
  select case when c.granted and c.policy_version = '1' then c.recorded_at end
  from public.bil_consent_receipts c
  where c.user_id = p_owner_id and c.purpose = 'nutrition_label_ocr'
  order by c.recorded_at desc, c.policy_version desc
  limit 1;
$$;

create function public.bil_record_nutrition_label_consent_v1(
  p_allowed boolean, p_policy_version text
) returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := auth.uid();
begin
  if v_owner is null or (auth.jwt()->>'role') is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_allowed is null or p_policy_version is distinct from '1' then
    raise exception 'invalid_nutrition_label_consent' using errcode = '22023';
  end if;

  perform private.bil_lock_nutrition_label_consent(v_owner);
  insert into public.bil_consent_receipts as receipt (
    user_id, purpose, policy_version, granted, recorded_at
  ) values (v_owner, 'nutrition_label_ocr', '1', p_allowed, pg_catalog.clock_timestamp())
  on conflict (user_id, purpose, policy_version) do update
    set granted = excluded.granted, recorded_at = excluded.recorded_at
    where receipt.granted is distinct from excluded.granted;

  if not p_allowed then
    delete from private.bil_nutrition_label_requests
    where owner_id = v_owner and response_body is not null;
  end if;
  return true;
end;
$$;

create function public.bil_is_nutrition_label_consent_current_v1(
  p_owner_id uuid, p_policy_version text
) returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((auth.jwt()->>'role') = 'service_role' and p_policy_version = '1'
    and private.bil_nutrition_label_granted_at(p_owner_id) is not null, false);
$$;

create function public.bil_nutrition_label_eligible_v1(p_owner_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((auth.jwt()->>'role') = 'service_role' and p_owner_id is not null and (
    exists (
      select 1 from public.bil_ai_credit_config c
      where c.plan_id = public.bil_resolve_ai_allowance_plan(p_owner_id)
        and c.plan_id <> 'free' and c.weekly_limit > 0 and c.monthly_limit > 0
    ) or exists (
      select 1 from public.bil_ai_credit_balances b
      where b.owner_id = p_owner_id and b.granted - b.used - b.reserved + coalesce((
        select sum(e.credit_paid_debit) from public.bil_ai_usage_events e
        where e.owner_id = p_owner_id and e.state = 'reserved'
          and e.reservation_expires_at <= pg_catalog.now()
      ), 0) >= 100
    )
  ), false);
$$;

create function public.bil_reserve_nutrition_label_v1(
  p_owner_id uuid, p_request_id text, p_payload_digest text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_consent timestamptz;
  v_event_expiry timestamptz;
  v_event_state text;
  v_existing private.bil_nutrition_label_requests%rowtype;
  v_result jsonb;
  v_reservation_id uuid;
begin
  if (auth.jwt()->>'role') is distinct from 'service_role' then
    raise exception 'service_role_required' using errcode = '42501';
  end if;
  if p_owner_id is null or p_request_id is null
    or p_request_id !~ '^nutrition-label:[A-Za-z0-9_-]{16,96}$'
    or p_payload_digest is null or p_payload_digest !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_nutrition_label_request' using errcode = '22023';
  end if;

  -- All label calls order consent first, then the existing shared AI meter.
  perform private.bil_lock_nutrition_label_consent(p_owner_id);
  v_consent := private.bil_nutrition_label_granted_at(p_owner_id);
  if v_consent is null then
    return pg_catalog.jsonb_build_object('state', 'consent_required');
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.ai.' || p_owner_id::text, 0
  ));

  select * into v_existing from private.bil_nutrition_label_requests r
  where r.owner_id = p_owner_id and r.request_id = p_request_id;
  if found then
    if v_existing.payload_digest <> p_payload_digest then
      return pg_catalog.jsonb_build_object('state', 'payload_mismatch');
    end if;
    if v_existing.consent_recorded_at <> v_consent
      or v_existing.expires_at <= pg_catalog.clock_timestamp() then
      return pg_catalog.jsonb_build_object('state', 'request_expired');
    end if;
    select e.state into v_event_state from public.bil_ai_usage_events e
    where e.owner_id = p_owner_id and e.request_id = p_request_id and e.capability = 'vision';
    if v_event_state = 'succeeded' and v_existing.response_body is not null then
      return pg_catalog.jsonb_build_object('state', 'cached', 'response_body', v_existing.response_body);
    end if;
    return pg_catalog.jsonb_build_object('state',
      case when v_event_state = 'reserved' then 'in_progress' else 'request_expired' end);
  end if;

  -- Replays after purge still cannot buy the same request again.
  if exists (select 1 from public.bil_ai_usage_events e
    where e.owner_id = p_owner_id and e.request_id = p_request_id and e.capability = 'vision') then
    return pg_catalog.jsonb_build_object('state', 'request_expired');
  end if;
  if not public.bil_nutrition_label_eligible_v1(p_owner_id) then
    return pg_catalog.jsonb_build_object('state', 'boost_required');
  end if;
  begin
    v_result := public.bil_reserve_ai_usage(p_owner_id, p_request_id, 'vision', 1);
  exception when raise_exception then
    if sqlerrm not in ('ai_usage_exhausted', 'ai_monthly_usage_exhausted') then raise; end if;
    return pg_catalog.jsonb_build_object('state', 'quota_exhausted');
  end;
  if v_result->>'duplicate' = 'true' or v_result->>'state' is distinct from 'reserved' then
    raise exception 'invalid_nutrition_label_reservation';
  end if;

  select e.reservation_expires_at into strict v_event_expiry from public.bil_ai_usage_events e
  where e.owner_id = p_owner_id and e.request_id = p_request_id and e.capability = 'vision';
  insert into private.bil_nutrition_label_requests (
    owner_id, request_id, payload_digest, consent_recorded_at, expires_at
  ) values (p_owner_id, p_request_id, p_payload_digest, v_consent, v_event_expiry)
  returning reservation_id into v_reservation_id;
  return pg_catalog.jsonb_build_object('state', 'reserved', 'reservation_id', v_reservation_id);
end;
$$;

create function public.bil_settle_nutrition_label_v1(
  p_owner_id uuid, p_request_id text, p_payload_digest text, p_reservation_id uuid,
  p_succeeded boolean, p_response_body jsonb, p_input_tokens integer,
  p_output_tokens integer, p_cost_usd numeric
) returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_existing private.bil_nutrition_label_requests%rowtype;
  v_publish boolean;
  v_result jsonb;
begin
  if (auth.jwt()->>'role') is distinct from 'service_role' then
    raise exception 'service_role_required' using errcode = '42501';
  end if;
  if p_owner_id is null or p_reservation_id is null or p_succeeded is null then return false; end if;

  perform private.bil_lock_nutrition_label_consent(p_owner_id);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.ai.' || p_owner_id::text, 0
  ));
  select * into v_existing from private.bil_nutrition_label_requests r
  where r.owner_id = p_owner_id and r.request_id = p_request_id
    and r.reservation_id = p_reservation_id and r.payload_digest = p_payload_digest
  for update;
  if not found then return false; end if;

  v_publish := p_succeeded and v_existing.expires_at > pg_catalog.clock_timestamp()
    and (v_existing.consent_recorded_at is not distinct from
      private.bil_nutrition_label_granted_at(p_owner_id));
  if v_publish then
    v_publish := coalesce(pg_catalog.jsonb_typeof(p_response_body) = 'object'
      and pg_catalog.octet_length(p_response_body::text) <= 131072
      and p_response_body->'schema_version' = '1'::jsonb
      and p_response_body->>'purpose' = 'nutrition_label_ocr'
      and p_response_body->>'request_id' = pg_catalog.substr(p_request_id, 17)
      and pg_catalog.jsonb_typeof(p_response_body->'fields') = 'array'
      and pg_catalog.jsonb_typeof(p_response_body->'response_locale') = 'string'
      and p_response_body - array['schema_version', 'purpose', 'request_id', 'response_locale', 'fields'] = '{}'::jsonb,
      false);
  end if;

  begin
    v_result := public.bil_settle_ai_usage(p_owner_id, p_request_id, 'vision', v_publish,
      'gemini', null, p_input_tokens, p_output_tokens, null, p_cost_usd);
  exception when raise_exception then
    if sqlerrm not in ('ai_usage_exhausted', 'ai_monthly_usage_exhausted') then raise; end if;
    v_result := public.bil_settle_ai_usage(p_owner_id, p_request_id, 'vision', false,
      'gemini', null, p_input_tokens, p_output_tokens, null, p_cost_usd);
  end;
  if v_result->>'state' = 'refunded' then return not p_succeeded; end if;
  if not v_publish or v_result->>'state' is distinct from 'succeeded' then return false; end if;
  if v_result->>'duplicate' = 'true' then
    return coalesce(v_existing.response_body = p_response_body, false);
  end if;

  update private.bil_nutrition_label_requests
  set response_body = p_response_body, expires_at = pg_catalog.clock_timestamp() + interval '15 minutes'
  where owner_id = p_owner_id and request_id = p_request_id;
  return true;
end;
$$;

create function private.bil_purge_nutrition_label_requests()
returns void language sql set search_path = '' as $$
  delete from private.bil_nutrition_label_requests
  where expires_at <= pg_catalog.statement_timestamp();
$$;

revoke all on function private.bil_lock_nutrition_label_consent(uuid),
  private.bil_nutrition_label_granted_at(uuid), private.bil_purge_nutrition_label_requests()
  from public, anon, authenticated, service_role;
revoke all on function public.bil_record_nutrition_label_consent_v1(boolean,text)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_record_nutrition_label_consent_v1(boolean,text) to authenticated;
revoke all on function public.bil_is_nutrition_label_consent_current_v1(uuid,text),
  public.bil_nutrition_label_eligible_v1(uuid),
  public.bil_reserve_nutrition_label_v1(uuid,text,text),
  public.bil_settle_nutrition_label_v1(uuid,text,text,uuid,boolean,jsonb,integer,integer,numeric)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_is_nutrition_label_consent_current_v1(uuid,text),
  public.bil_nutrition_label_eligible_v1(uuid),
  public.bil_reserve_nutrition_label_v1(uuid,text,text),
  public.bil_settle_nutrition_label_v1(uuid,text,text,uuid,boolean,jsonb,integer,integer,numeric)
  to service_role;

-- As with the existing BIL cron jobs, registration happens with the migration owner.
select cron.schedule('bil-nutrition-label-receipt-purge', '* * * * *',
  'select private.bil_purge_nutrition_label_requests();');

commit;
