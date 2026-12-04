-- Operator-only ingestion for explicitly shared QA launch snapshots.
-- The published application does not call this API. No health values,
-- application account identifiers, device IDs or raw participant codes are stored.
create schema if not exists private;

create table private.bil_qa_launch_cohorts_v1 (
  cohort text primary key check (cohort ~ '^[a-z0-9][a-z0-9_-]{1,63}$'),
  source text not null check (source in ('syntheticQa', 'deviceQa')),
  opened_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null check (expires_at > opened_at)
);

create table private.bil_qa_launch_snapshots_v1 (
  cohort text not null references private.bil_qa_launch_cohorts_v1(cohort) on delete cascade,
  participant_digest bytea not null check (octet_length(participant_digest) = 32),
  captured_at timestamptz not null,
  payload_digest bytea not null check (octet_length(payload_digest) = 32),
  first_open_at timestamptz,
  activated boolean not null,
  retained_7 boolean not null,
  retained_30 boolean not null,
  primary key (cohort, participant_digest, captured_at),
  check (first_open_at is null or first_open_at <= captured_at),
  check (first_open_at is not null or not (activated or retained_7 or retained_30))
);

create table private.bil_qa_launch_withdrawals_v1 (
  cohort text not null references private.bil_qa_launch_cohorts_v1(cohort) on delete cascade,
  participant_digest bytea not null check (octet_length(participant_digest) = 32),
  primary key (cohort, participant_digest)
);

-- An expired cohort ID cannot be recycled to re-admit old withdrawn exports.
-- Keep only a hash of the cohort ID here; no participant rows survive expiry.
create table private.bil_qa_launch_retired_cohorts_v1 (
  cohort_digest bytea primary key check (octet_length(cohort_digest) = 32)
);

alter table private.bil_qa_launch_retired_cohorts_v1 enable row level security;
alter table private.bil_qa_launch_cohorts_v1 enable row level security;
alter table private.bil_qa_launch_snapshots_v1 enable row level security;
alter table private.bil_qa_launch_withdrawals_v1 enable row level security;
revoke all on table
  private.bil_qa_launch_cohorts_v1,
  private.bil_qa_launch_snapshots_v1,
  private.bil_qa_launch_withdrawals_v1,
  private.bil_qa_launch_retired_cohorts_v1
from public, anon, authenticated, service_role;

create function private.bil_qa_launch_create_cohort_v1(
  p_cohort text, p_source text, p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if p_cohort is null or p_cohort !~ '^[a-z0-9][a-z0-9_-]{1,63}$'
    or p_source is null or p_source not in ('syntheticQa','deviceQa')
    or p_expires_at is null or p_expires_at <= statement_timestamp()
    or p_expires_at > statement_timestamp() + interval '90 days'
  then raise exception 'invalid_qa_launch_cohort' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('bil.qa.launch.cohort.v1.' || p_cohort,0));
  if exists(select 1 from private.bil_qa_launch_retired_cohorts_v1
    where cohort_digest=sha256(convert_to('bil.qa.launch.cohort.v1.' || p_cohort,'UTF8')))
  then raise exception 'qa_launch_cohort_retired' using errcode = '22023';
  end if;
  insert into private.bil_qa_launch_cohorts_v1(cohort,source,expires_at)
    values(p_cohort,p_source,p_expires_at);
  return true;
end;
$$;

create function private.bil_qa_launch_import_v1(
  p_cohort text, p_snapshot jsonb
) returns text language plpgsql security definer set search_path = '' set timezone = 'UTC' as $$
declare
  v_source text;
  v_participant bytea;
  v_captured timestamptz;
  v_consent text;
  v_trace jsonb;
  v_events jsonb;
  v_event jsonb;
  v_name text;
  v_at timestamptz;
  v_previous timestamptz;
  v_first timestamptz;
  v_meal timestamptz;
  v_day7 timestamptz;
  v_day30 timestamptz;
  v_index integer := 0;
  v_offset integer;
  v_digest bytea;
  v_existing bytea;
  v_stamp_pattern constant text := '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?Z$';
begin
  -- Lock the cohort through consent transitions, insertion and expiry cleanup.
  select source into v_source from private.bil_qa_launch_cohorts_v1
    where cohort = p_cohort and expires_at > statement_timestamp()
    for update;
  if not found then raise exception 'qa_launch_cohort_unavailable' using errcode = '22023'; end if;
  if jsonb_typeof(p_snapshot) is distinct from 'object' or octet_length(p_snapshot::text) > 4096
    or not (p_snapshot ?& array['schema','source','participant_code','captured_at_utc','consent','trace'])
    or p_snapshot - array['schema','source','participant_code','captured_at_utc','consent','trace'] <> '{}'::jsonb
    or p_snapshot->>'schema' is distinct from 'BIL_QA_LAUNCH_SNAPSHOT_V1'
    or p_snapshot->>'source' is distinct from v_source
    or jsonb_typeof(p_snapshot->'participant_code') is distinct from 'string'
    or p_snapshot->>'participant_code' !~ '^qa_[a-f0-9]{32}$'
    or jsonb_typeof(p_snapshot->'captured_at_utc') is distinct from 'string'
    or p_snapshot->>'captured_at_utc' !~ v_stamp_pattern
  then raise exception 'invalid_qa_launch_snapshot' using errcode = '22023';
  end if;
  v_captured := (p_snapshot->>'captured_at_utc')::timestamptz;
  if v_captured > statement_timestamp() + interval '5 minutes'
  then raise exception 'invalid_qa_launch_capture_time' using errcode = '22023';
  end if;
  -- The issued code has 128 bits of entropy and is domain-separated per cohort.
  v_participant := sha256(convert_to(jsonb_build_array(
    'bil.qa.launch.participant.v1',p_cohort,p_snapshot->>'participant_code'
  )::text,'UTF8'));
  v_consent := p_snapshot->>'consent';
  v_trace := p_snapshot->'trace';
  if v_consent = 'withdrawn' and v_trace = 'null'::jsonb then
    insert into private.bil_qa_launch_withdrawals_v1(cohort,participant_digest)
      values(p_cohort,v_participant) on conflict do nothing;
    delete from private.bil_qa_launch_snapshots_v1
      where cohort = p_cohort and participant_digest = v_participant;
    return 'withdrawn';
  end if;
  if v_consent is distinct from 'opted_in'
    or jsonb_typeof(v_trace) is distinct from 'object'
    or not (v_trace ?& array['schema','events'])
    or v_trace - array['schema','events'] <> '{}'::jsonb
    or v_trace->>'schema' is distinct from 'BIL_QA_FOOD_LOG_TRACE_V1'
    or jsonb_typeof(v_trace->'events') is distinct from 'array'
  then raise exception 'invalid_qa_launch_trace' using errcode = '22023';
  end if;
  if exists(select 1 from private.bil_qa_launch_withdrawals_v1
    where cohort = p_cohort and participant_digest = v_participant)
  then raise exception 'qa_launch_participant_withdrawn' using errcode = '22023';
  end if;
  v_events := v_trace->'events';
  if jsonb_array_length(v_events) > 4
  then raise exception 'invalid_qa_launch_event_count' using errcode = '22023';
  end if;
  for v_event in select value from jsonb_array_elements(v_events) loop
    if jsonb_typeof(v_event) is distinct from 'object'
      or not (v_event ?& array['name','at'])
      or v_event - array['name','at'] <> '{}'::jsonb
      or jsonb_typeof(v_event->'name') is distinct from 'string'
      or jsonb_typeof(v_event->'at') is distinct from 'string'
      or v_event->>'at' !~ v_stamp_pattern
    then raise exception 'invalid_qa_launch_event' using errcode = '22023';
    end if;
    v_name := v_event->>'name';
    v_at := (v_event->>'at')::timestamptz;
    v_index := v_index + 1;
    if v_at > v_captured or (v_previous is not null and v_at < v_previous)
    then raise exception 'invalid_qa_launch_event_order' using errcode = '22023';
    end if;
    v_previous := v_at;
    if v_index = 1 and v_name = 'firstDayOpened' then v_first := v_at;
    elsif v_index = 2 and v_name = 'firstMealCommitted' then v_meal := v_at;
    elsif v_index >= 3 and v_name = 'returnVisitMealCommitted' then
      v_offset := (v_at at time zone 'UTC')::date - (v_first at time zone 'UTC')::date;
      if v_offset = 7 and v_day7 is null then v_day7 := v_at;
      elsif v_offset = 30 and v_day30 is null then v_day30 := v_at;
      else raise exception 'invalid_qa_launch_return_day' using errcode = '22023';
      end if;
    else raise exception 'invalid_qa_launch_event_order' using errcode = '22023';
    end if;
  end loop;
  -- Hash the canonical UTC instants to detect a conflicting replay without
  -- retaining the exact meal timestamps or accepting arbitrary properties.
  v_digest := sha256(convert_to(jsonb_build_array(v_first,v_meal,v_day7,v_day30)::text,'UTF8'));
  select payload_digest into v_existing from private.bil_qa_launch_snapshots_v1
    where cohort = p_cohort and participant_digest = v_participant and captured_at = v_captured;
  if found then
    if v_existing = v_digest then return 'replayed'; end if;
    raise exception 'conflicting_qa_launch_snapshots' using errcode = '22023';
  end if;
  if (select count(*) from private.bil_qa_launch_snapshots_v1
      where cohort = p_cohort and participant_digest = v_participant) >= 128
    or (select count(*) from private.bil_qa_launch_snapshots_v1 where cohort = p_cohort) >= 10000
  then raise exception 'qa_launch_cohort_capacity' using errcode = '54000';
  end if;
  insert into private.bil_qa_launch_snapshots_v1(
    cohort,participant_digest,captured_at,payload_digest,first_open_at,activated,retained_7,retained_30
  ) values(
    p_cohort,v_participant,v_captured,v_digest,v_first,
    coalesce(v_meal < v_first + interval '24 hours',false),v_day7 is not null,v_day30 is not null
  );
  return 'stored';
end;
$$;

create function private.bil_qa_launch_aggregate_v1(
  p_cohort text, p_as_of timestamptz
) returns jsonb language plpgsql security definer set search_path = '' set timezone = 'UTC' as $$
declare
  v_source text;
  v_result jsonb;
begin
  select source into v_source from private.bil_qa_launch_cohorts_v1
    where cohort = p_cohort and expires_at > statement_timestamp();
  if not found or p_as_of is null or p_as_of > statement_timestamp() + interval '5 minutes'
  then raise exception 'qa_launch_cohort_or_cutoff_unavailable' using errcode = '22023';
  end if;
  with latest as (
    select distinct on (s.participant_digest)
      s.first_open_at,s.activated,s.retained_7,s.retained_30
    from private.bil_qa_launch_snapshots_v1 s
    where s.cohort = p_cohort and s.captured_at <= p_as_of
      and not exists (
        select 1 from private.bil_qa_launch_withdrawals_v1 w
        where w.cohort=s.cohort and w.participant_digest=s.participant_digest
      )
    order by s.participant_digest,s.captured_at desc
  ), eligible as (
    select *,
      first_open_at + interval '24 hours' <= p_as_of as mature_24h,
      ((first_open_at at time zone 'UTC')::date + 8)::timestamp at time zone 'UTC' <= p_as_of as mature_day_7,
      ((first_open_at at time zone 'UTC')::date + 31)::timestamp at time zone 'UTC' <= p_as_of as mature_day_30
    from latest
  ), totals as (
    select count(*) as participants,
      count(first_open_at) as opened,
      count(*) filter(where mature_24h) as d24,
      count(*) filter(where mature_24h and activated) as n24,
      count(*) filter(where mature_24h and activated and mature_day_7) as d7,
      count(*) filter(where mature_24h and activated and mature_day_7 and retained_7) as n7,
      count(*) filter(where mature_24h and activated and mature_day_30) as d30,
      count(*) filter(where mature_24h and activated and mature_day_30 and retained_30) as n30
    from eligible
  )
  select jsonb_build_object(
    'schema','BIL_QA_LAUNCH_AGGREGATE_V1','source',v_source,
    'as_of_utc',case when extract(microseconds from p_as_of)::bigint % 1000 = 0
      then to_char(p_as_of at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
      else to_char(p_as_of at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    end,
    'consenting_participants',participants,'first_qualified_open',opened,
    'first_meal_within_24h',jsonb_build_object('numerator',n24,'denominator',d24,'rate',n24::numeric/nullif(d24,0)),
    'return_and_save_day_7',jsonb_build_object('numerator',n7,'denominator',d7,'rate',n7::numeric/nullif(d7,0)),
    'return_and_save_day_30',jsonb_build_object('numerator',n30,'denominator',d30,'rate',n30::numeric/nullif(d30,0)),
    'unavailable',jsonb_build_object(
      'store_net_proceeds',jsonb_build_object(
        'apple','Missing settled App Store Connect Extended Partner Share, currency and Sale or Return rows for BIL products.',
        'google_play','Missing Google Play Earnings Report charges, charge refunds, Google fees and fee refunds in the merchant currency.'
      ),
      'billed_provider_cost',jsonb_build_object(
        'voice','Missing reconciled provider billing for consented QA usage in this capability, including charged failures and credits.',
        'image','Missing reconciled provider billing for consented QA usage in this capability, including charged failures and credits.',
        'coach','Missing reconciled provider billing for consented QA usage in this capability, including charged failures and credits.'
      ),
      'trial_to_paid','Missing distinct, consented trials with authoritative settled outcomes.',
      'voluntary_cancellation','Missing separately collected, consented voluntary responses.',
      'failure_rate_and_p95','Missing authorized operation outcomes and durations under a defined load.'
    )
  ) into v_result from totals;
  return v_result;
end;
$$;

create function private.bil_qa_launch_purge_v1()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_cohort text;
  v_count integer := 0;
begin
  for v_cohort in select cohort from private.bil_qa_launch_cohorts_v1
    where expires_at <= statement_timestamp() order by cohort
  loop
    perform pg_advisory_xact_lock(hashtextextended('bil.qa.launch.cohort.v1.' || v_cohort,0));
    delete from private.bil_qa_launch_cohorts_v1
      where cohort=v_cohort and expires_at <= statement_timestamp();
    if found then
      insert into private.bil_qa_launch_retired_cohorts_v1(cohort_digest)
        values(sha256(convert_to('bil.qa.launch.cohort.v1.' || v_cohort,'UTF8')))
        on conflict do nothing;
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

revoke all on function
  private.bil_qa_launch_create_cohort_v1(text,text,timestamptz),
  private.bil_qa_launch_import_v1(text,jsonb),
  private.bil_qa_launch_aggregate_v1(text,timestamptz),
  private.bil_qa_launch_purge_v1()
from public, anon, authenticated, service_role;
grant execute on function
  private.bil_qa_launch_create_cohort_v1(text,text,timestamptz),
  private.bil_qa_launch_import_v1(text,jsonb),
  private.bil_qa_launch_aggregate_v1(text,timestamptz),
  private.bil_qa_launch_purge_v1()
to service_role;

-- This invoker wrapper is the only PostgREST entrypoint. Parse the SQL body at
-- definition time so service_role needs no USAGE grant on the private schema.
create function public.bil_qa_launch_ops_v1(
  p_operation text, p_cohort text default null, p_source text default null,
  p_snapshot jsonb default null, p_at timestamptz default null
) returns jsonb language sql security invoker set search_path = ''
begin atomic
  select case p_operation
    when 'create_cohort' then to_jsonb(private.bil_qa_launch_create_cohort_v1(p_cohort,p_source,p_at))
    when 'import_snapshot' then to_jsonb(private.bil_qa_launch_import_v1(p_cohort,p_snapshot))
    when 'aggregate' then private.bil_qa_launch_aggregate_v1(p_cohort,p_at)
    when 'purge_expired' then to_jsonb(private.bil_qa_launch_purge_v1())
    else jsonb_build_object('error','invalid_qa_launch_operation')
  end;
end;
revoke all on function public.bil_qa_launch_ops_v1(text,text,text,jsonb,timestamptz)
from public, anon, authenticated, service_role;
grant execute on function public.bil_qa_launch_ops_v1(text,text,text,jsonb,timestamptz) to service_role;
