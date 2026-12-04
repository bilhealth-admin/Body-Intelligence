-- Community phone push quiet hours. App reminders, durable community events,
-- and account push delivery are outside the scope of this preference.
begin;
set local lock_timeout = '5s';

create table private.bil_community_push_quiet_hours_v1 (
  user_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null,
  start_minute integer not null check (start_minute between 0 and 1439),
  end_minute integer not null check (end_minute between 0 and 1439),
  revision bigint not null default 1 check (revision > 0),
  check (not enabled or start_minute <> end_minute)
);
alter table private.bil_community_push_quiet_hours_v1 enable row level security;
revoke all on table private.bil_community_push_quiet_hours_v1
  from public, anon, authenticated, service_role;

-- Distinguish intentional terminal skips from provider responses and backoff.
alter table public.bil_push_delivery_attempts
  add column quiet_hours_suppressed boolean not null default false,
  add constraint bil_push_quiet_hours_terminal check (
    not quiet_hours_suppressed or (
      terminal_at is not null and delivered_at is null
      and leased_until is null and not permanent_token_failure
      and failure_code is null
    )
  );

create function public.bil_get_my_community_push_quiet_hours_v1()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $function$
declare
  v_owner uuid := auth.uid();
  v_preference private.bil_community_push_quiet_hours_v1%rowtype;
begin
  if v_owner is null or (auth.jwt() ->> 'is_anonymous') = 'true' then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select * into v_preference
  from private.bil_community_push_quiet_hours_v1
  where user_id = v_owner;

  return pg_catalog.jsonb_build_object(
    'enabled', coalesce(v_preference.enabled, false),
    'start_minute', coalesce(v_preference.start_minute, 1320),
    'end_minute', coalesce(v_preference.end_minute, 420),
    'revision', coalesce(v_preference.revision, 0)
  );
end
$function$;

create function public.bil_set_my_community_push_quiet_hours_v1(
  p_enabled boolean,
  p_start_minute integer,
  p_end_minute integer,
  p_expected_revision bigint
)
returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_owner uuid := auth.uid();
  v_revision bigint;
  v_preference private.bil_community_push_quiet_hours_v1%rowtype;
begin
  if v_owner is null or (auth.jwt() ->> 'is_anonymous') = 'true' then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_enabled is null or p_start_minute is null or p_end_minute is null
    or p_expected_revision is null or p_expected_revision < 0
    or p_start_minute not between 0 and 1439
    or p_end_minute not between 0 and 1439
    or (p_enabled and p_start_minute = p_end_minute) then
    raise exception 'invalid community push quiet hours' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.push.delivery.owner:' || v_owner::text, 0));
  select revision into v_revision
  from private.bil_community_push_quiet_hours_v1
  where user_id = v_owner;
  if p_expected_revision <> coalesce(v_revision, 0) then
    raise exception 'community_push_quiet_hours_conflict' using errcode = '40001';
  end if;

  insert into private.bil_community_push_quiet_hours_v1 as preference (
    user_id, enabled, start_minute, end_minute
  ) values (v_owner, p_enabled, p_start_minute, p_end_minute)
  on conflict (user_id) do update set
    enabled = excluded.enabled,
    start_minute = excluded.start_minute,
    end_minute = excluded.end_minute,
    revision = preference.revision + 1
  where (preference.enabled, preference.start_minute, preference.end_minute)
    is distinct from (excluded.enabled, excluded.start_minute, excluded.end_minute)
  returning * into v_preference;

  -- The guarded UPSERT returns no row when the persisted selection is unchanged.
  if not found then
    return public.bil_get_my_community_push_quiet_hours_v1();
  end if;
  return pg_catalog.jsonb_build_object(
    'enabled', v_preference.enabled,
    'start_minute', v_preference.start_minute,
    'end_minute', v_preference.end_minute,
    'revision', v_preference.revision
  );
end
$function$;

-- Resolve a UTC instant with the registered device's exact zone. Unknown or
-- machine-local timezone aliases cannot authorize delivery when quiet is on.
create function private.bil_community_push_is_quiet_v1(
  p_timezone text,
  p_start_minute integer,
  p_end_minute integer,
  p_delivery_at timestamptz
)
returns boolean
language plpgsql stable set search_path = ''
as $function$
declare
  v_local timestamp;
  v_minute integer;
begin
  if p_timezone is null or p_timezone in ('localtime', 'posixrules', 'Factory')
    or p_timezone like 'posix/%' or p_timezone like 'right/%'
    or not exists (
      select 1 from pg_catalog.pg_timezone_names zone where zone.name = p_timezone
    ) then
    return true;
  end if;

  v_local := pg_catalog.timezone(p_timezone, p_delivery_at);
  v_minute := extract(hour from v_local)::integer * 60
    + extract(minute from v_local)::integer;
  if p_start_minute < p_end_minute then
    return v_minute >= p_start_minute and v_minute < p_end_minute;
  end if;
  return v_minute >= p_start_minute or v_minute < p_end_minute;
end
$function$;

revoke all on function public.bil_get_my_community_push_quiet_hours_v1(),
  public.bil_set_my_community_push_quiet_hours_v1(boolean, integer, integer, bigint),
  private.bil_community_push_is_quiet_v1(text, integer, integer, timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_get_my_community_push_quiet_hours_v1(),
  public.bil_set_my_community_push_quiet_hours_v1(boolean, integer, integer, bigint)
  to authenticated;

CREATE OR REPLACE FUNCTION public.bil_claim_push_deliveries(p_outbox_id uuid, p_lease_seconds integer DEFAULT 60)
 RETURNS TABLE(device_token_id uuid, provider_token text, platform text, sensitive_preview_allowed boolean, delivery_key text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_recipient_id uuid;
  v_category text;
  v_copy_key text;
  v_max_attempts integer;
  v_categories private.bil_push_delivery_preferences_v1%rowtype;
  v_quiet_start integer;
  v_quiet_end integer;
  v_quiet_at timestamptz;
  v_lease_seconds integer:=least(greatest(coalesce(p_lease_seconds,60),15),300);
begin
  select policy.max_attempts into v_max_attempts
  from public.bil_push_delivery_policy policy where policy.singleton;
  if v_max_attempts is null then raise exception 'push_delivery_policy_unavailable'; end if;

  select outbox.recipient_id,outbox.category,outbox.copy_key
  into v_recipient_id,v_category,v_copy_key
  from public.bil_push_outbox outbox
  where outbox.id=p_outbox_id and outbox.dispatched_at is null
  for update;
  if v_recipient_id is null then return; end if;

  -- Serialize a claim against committed owner opt-outs and token registration.
  -- Already-sent provider requests cannot be recalled by a database preference.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.push.delivery.owner:'||v_recipient_id::text,0));
  select * into v_categories from private.bil_push_delivery_preferences_v1
  where user_id=v_recipient_id;

  insert into public.bil_push_delivery_attempts(outbox_id,device_token_id)
  select p_outbox_id,token.id
  from public.bil_push_device_tokens token
  where token.user_id=v_recipient_id
    and token.enabled
    and case
      when v_category='message' then token.message_enabled and coalesce(v_categories.message_enabled,true)
      when v_category='friend_request' then token.friend_request_enabled and coalesce(v_categories.friend_request_enabled,true)
      when v_category='community' and v_copy_key='friend_accepted_v1'
        then token.friend_accepted_enabled and coalesce(v_categories.friend_accepted_enabled,true)
      else true
    end
  on conflict on constraint bil_push_delivery_attempts_pkey do nothing;

  if v_category in ('message', 'friend_request', 'community') then
    select preference.start_minute, preference.end_minute
    into v_quiet_start, v_quiet_end
    from private.bil_community_push_quiet_hours_v1 preference
    where preference.user_id = v_recipient_id and preference.enabled;

    if found then
      v_quiet_at := pg_catalog.clock_timestamp();
      with quiet_attempts as (
        select attempt.device_token_id
        from public.bil_push_delivery_attempts attempt
        join public.bil_push_device_tokens token on token.id = attempt.device_token_id
        where attempt.outbox_id = p_outbox_id
          and token.user_id = v_recipient_id
          and token.enabled
          and token.platform in ('apns', 'fcm')
          and case
            when v_category='message' then token.message_enabled and coalesce(v_categories.message_enabled,true)
            when v_category='friend_request' then token.friend_request_enabled and coalesce(v_categories.friend_request_enabled,true)
            when v_category='community' and v_copy_key='friend_accepted_v1'
              then token.friend_accepted_enabled and coalesce(v_categories.friend_accepted_enabled,true)
            else true
          end
          and attempt.delivered_at is null
          and attempt.terminal_at is null
          and attempt.attempt_count < v_max_attempts
          and (attempt.leased_until is null or attempt.leased_until <= v_quiet_at)
          and private.bil_community_push_is_quiet_v1(
            token.timezone, v_quiet_start, v_quiet_end, v_quiet_at)
        for update of attempt skip locked
      )
      update public.bil_push_delivery_attempts attempt
      set terminal_at = v_quiet_at,
          leased_until = null,
          failure_code = null,
          quiet_hours_suppressed = true
      from quiet_attempts quiet
      where attempt.outbox_id = p_outbox_id
        and attempt.device_token_id = quiet.device_token_id;
    end if;
  end if;

  return query
  with eligible as (
    select attempt.outbox_id,attempt.device_token_id
    from public.bil_push_delivery_attempts attempt
    join public.bil_push_device_tokens token on token.id=attempt.device_token_id
    where attempt.outbox_id=p_outbox_id
      and token.user_id=v_recipient_id
      and token.enabled
      and case
        when v_category='message' then token.message_enabled and coalesce(v_categories.message_enabled,true)
        when v_category='friend_request' then token.friend_request_enabled and coalesce(v_categories.friend_request_enabled,true)
        when v_category='community' and v_copy_key='friend_accepted_v1'
          then token.friend_accepted_enabled and coalesce(v_categories.friend_accepted_enabled,true)
        else true
      end
      and attempt.delivered_at is null
      and attempt.terminal_at is null
      and attempt.attempt_count<v_max_attempts
      -- A concurrently locked attempt might not be marked by the sweep.
      -- It still cannot be claimed while its device is quiet.
      and case
        when v_quiet_at is not null and token.platform in ('apns', 'fcm')
          then not private.bil_community_push_is_quiet_v1(
            token.timezone, v_quiet_start, v_quiet_end, v_quiet_at)
        else true
      end
      and attempt.next_attempt_at<=pg_catalog.clock_timestamp()
      and (attempt.leased_until is null or attempt.leased_until<=pg_catalog.clock_timestamp())
    order by attempt.device_token_id
    limit 100
    for update of attempt skip locked
  ),
  claimed as (
    update public.bil_push_delivery_attempts attempt
    set leased_until=pg_catalog.clock_timestamp()+pg_catalog.make_interval(secs=>v_lease_seconds),
        last_attempt_at=pg_catalog.clock_timestamp(),
        attempt_count=attempt.attempt_count+1
    from eligible
    where attempt.outbox_id=eligible.outbox_id
      and attempt.device_token_id=eligible.device_token_id
    returning attempt.device_token_id
  )
  select token.id,token.token_ciphertext,token.platform,
         token.sensitive_preview_allowed,
         p_outbox_id::text||':'||token.id::text
  from claimed
  join public.bil_push_device_tokens token on token.id=claimed.device_token_id;
end
$function$
;

create or replace function public.bil_record_push_delivery_result(
  p_outbox_id uuid,
  p_device_token_id uuid,
  p_delivered boolean,
  p_failure_code text default null,
  p_permanent_token_failure boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attempt_count integer;
  v_existing_delivered_at timestamptz;
  v_quiet_hours_suppressed boolean;
  v_max_attempts integer;
  v_base_backoff_seconds integer;
  v_max_backoff_seconds integer;
  v_backoff_seconds integer;
  v_terminal boolean;
  v_failure_code text;
begin
  select
    policy.max_attempts,
    policy.base_backoff_seconds,
    policy.max_backoff_seconds
    into v_max_attempts, v_base_backoff_seconds, v_max_backoff_seconds
  from public.bil_push_delivery_policy policy
  where policy.singleton;

  if v_max_attempts is null then
    raise exception 'push_delivery_policy_unavailable';
  end if;

  select attempt.attempt_count, attempt.delivered_at, attempt.quiet_hours_suppressed
    into v_attempt_count, v_existing_delivered_at, v_quiet_hours_suppressed
  from public.bil_push_delivery_attempts attempt
  where attempt.outbox_id = p_outbox_id
    and attempt.device_token_id = p_device_token_id
  for update;

  -- A worker whose lease expired before an intentional skip cannot
  -- reopen the attempt or disable its device based on a late result.
  if not found or v_existing_delivered_at is not null or v_quiet_hours_suppressed then
    return;
  end if;

  if coalesce(p_delivered, false) then
    update public.bil_push_delivery_attempts attempt
       set delivered_at = pg_catalog.clock_timestamp(),
           terminal_at = null,
           permanent_token_failure = false,
           failure_code = null,
           leased_until = null
     where attempt.outbox_id = p_outbox_id
       and attempt.device_token_id = p_device_token_id;
    return;
  end if;

  v_failure_code := pg_catalog.left(
    coalesce(
      nullif(pg_catalog.btrim(p_failure_code), ''),
      'provider_failure'
    ),
    120
  );
  v_terminal := coalesce(p_permanent_token_failure, false)
    or v_attempt_count >= v_max_attempts;
  v_backoff_seconds := least(
    v_max_backoff_seconds,
    (
      v_base_backoff_seconds * pg_catalog.power(
        2::numeric,
        greatest(v_attempt_count - 1, 0)
      )
    )::integer
  );

  update public.bil_push_delivery_attempts attempt
     set terminal_at = case
           when v_terminal then pg_catalog.clock_timestamp()
           else null
         end,
         permanent_token_failure =
           coalesce(p_permanent_token_failure, false),
         failure_code = v_failure_code,
         leased_until = null,
         next_attempt_at = case
           when v_terminal then attempt.next_attempt_at
           else pg_catalog.clock_timestamp() +
             pg_catalog.make_interval(secs => v_backoff_seconds)
         end
   where attempt.outbox_id = p_outbox_id
     and attempt.device_token_id = p_device_token_id;

  -- Only the trusted provider gateway can assert this flag. A plain HTTP
  -- status is deliberately insufficient, preventing a bad gateway URL from
  -- disabling every device token. Exhausting retries terminates this delivery
  -- only and does not disable the token for future outbox rows.
  if coalesce(p_permanent_token_failure, false) then
    update public.bil_push_device_tokens token
       set enabled = false
     where token.id = p_device_token_id
       and exists (
         select 1
         from public.bil_push_outbox outbox
         where outbox.id = p_outbox_id
           and outbox.recipient_id = token.user_id
       );
  end if;
end
$$;

create or replace function public.bil_finalize_push_outbox(p_outbox_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_recipient_id uuid;
  v_category text;
  v_copy_key text;
  v_enabled_tokens integer:=0;
  v_enabled_without_attempt integer:=0;
  v_unresolved_enabled integer:=0;
  v_attempted_tokens integer:=0;
  v_delivered_tokens integer:=0;
  v_terminal_tokens integer:=0;
  v_quiet_tokens integer:=0;
  v_failure_code text;
  v_reason text;
begin
  select o.recipient_id,o.category,o.copy_key
  into v_recipient_id,v_category,v_copy_key
  from public.bil_push_outbox o
  where o.id=p_outbox_id and o.dispatched_at is null
  for update;

  if v_recipient_id is null then
    return jsonb_build_object('finalized',true,'reason','already_finalized');
  end if;

  select count(*)::integer into v_enabled_tokens
  from public.bil_push_device_tokens token
  where token.user_id=v_recipient_id and token.enabled
    and case
      when v_category='message' then token.message_enabled
      when v_category='friend_request' then token.friend_request_enabled
      when v_category='community' and v_copy_key='friend_accepted_v1'
        then token.friend_accepted_enabled
      else true
    end;

  select count(*)::integer,
         count(*) filter(where attempt.delivered_at is not null)::integer,
         count(*) filter(where attempt.delivered_at is null and attempt.terminal_at is not null)::integer,
         count(*) filter(where attempt.quiet_hours_suppressed)::integer
  into v_attempted_tokens,v_delivered_tokens,v_terminal_tokens,v_quiet_tokens
  from public.bil_push_delivery_attempts attempt
  join public.bil_push_device_tokens token on token.id=attempt.device_token_id
  where attempt.outbox_id=p_outbox_id
    and token.user_id=v_recipient_id
    and case
      when v_category='message' then token.message_enabled
      when v_category='friend_request' then token.friend_request_enabled
      when v_category='community' and v_copy_key='friend_accepted_v1'
        then token.friend_accepted_enabled
      else true
    end;

  select count(*)::integer into v_enabled_without_attempt
  from public.bil_push_device_tokens token
  where token.user_id=v_recipient_id and token.enabled
    and case
      when v_category='message' then token.message_enabled
      when v_category='friend_request' then token.friend_request_enabled
      when v_category='community' and v_copy_key='friend_accepted_v1'
        then token.friend_accepted_enabled
      else true
    end
    and not exists(
      select 1 from public.bil_push_delivery_attempts attempt
      where attempt.outbox_id=p_outbox_id and attempt.device_token_id=token.id
    );

  select count(*)::integer into v_unresolved_enabled
  from public.bil_push_delivery_attempts attempt
  join public.bil_push_device_tokens token on token.id=attempt.device_token_id
  where attempt.outbox_id=p_outbox_id
    and token.user_id=v_recipient_id
    and token.enabled
    and case
      when v_category='message' then token.message_enabled
      when v_category='friend_request' then token.friend_request_enabled
      when v_category='community' and v_copy_key='friend_accepted_v1'
        then token.friend_accepted_enabled
      else true
    end
    and attempt.delivered_at is null
    and attempt.terminal_at is null;

  if v_enabled_tokens=0 and v_attempted_tokens=0 then
    update public.bil_push_outbox
    set dispatched_at=pg_catalog.clock_timestamp(),
        failure_code='no_eligible_tokens'
    where id=p_outbox_id;
    return jsonb_build_object(
      'finalized',true,'reason','no_eligible_tokens','delivered',0,'expected',0
    );
  end if;

  if v_enabled_without_attempt=0 and v_unresolved_enabled=0 then
    v_reason:=case
      when v_quiet_tokens > 0 and v_quiet_tokens = v_attempted_tokens
        then 'quiet_hours_suppressed'
      when v_delivered_tokens + v_quiet_tokens = v_attempted_tokens then 'delivered'
      when v_delivered_tokens>0 then 'partial_delivery'
      else 'delivery_failed'
    end;
    update public.bil_push_outbox
    set dispatched_at=pg_catalog.clock_timestamp(),
        failure_code=case when v_reason in ('delivered', 'quiet_hours_suppressed')
          then null else v_reason end
    where id=p_outbox_id;
    return jsonb_build_object(
      'finalized',true,'reason',v_reason,'delivered',v_delivered_tokens,
      'terminal',v_terminal_tokens,'expected',v_attempted_tokens
    );
  end if;

  select attempt.failure_code into v_failure_code
  from public.bil_push_delivery_attempts attempt
  join public.bil_push_device_tokens token on token.id=attempt.device_token_id
  where attempt.outbox_id=p_outbox_id
    and token.user_id=v_recipient_id
    and token.enabled
    and attempt.delivered_at is null
    and attempt.terminal_at is null
    and attempt.failure_code is not null
  order by attempt.last_attempt_at desc nulls last
  limit 1;

  update public.bil_push_outbox
  set dispatched_at=null,failure_code=coalesce(v_failure_code,'delivery_pending')
  where id=p_outbox_id;

  return jsonb_build_object(
    'finalized',false,'reason',coalesce(v_failure_code,'delivery_pending'),
    'delivered',v_delivered_tokens,'terminal',v_terminal_tokens,
    'expected',v_attempted_tokens+v_enabled_without_attempt
  );
end
$$;

-- Keep existing dispatcher RPC signatures and their audited service-only ACL.
revoke all on function public.bil_claim_push_deliveries(uuid, integer),
  public.bil_record_push_delivery_result(uuid, uuid, boolean, text, boolean),
  public.bil_finalize_push_outbox(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_claim_push_deliveries(uuid, integer),
  public.bil_record_push_delivery_result(uuid, uuid, boolean, text, boolean),
  public.bil_finalize_push_outbox(uuid)
  to service_role;

commit;
