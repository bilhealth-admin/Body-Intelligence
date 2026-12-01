-- BIL specialist consent boundary. Private, owner-authorized snapshots.
-- The public functions are invoker-only entry points for authenticated callers.
begin;

create schema bil_specialist_private;
revoke all on schema bil_specialist_private from public, anon, authenticated;
grant usage on schema bil_specialist_private to authenticated;

create table bil_specialist_private.grants (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  request_sha256 bytea not null,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  scopes text[] not null,
  data_from date not null,
  data_through date not null,
  created_at timestamptz not null,
  invite_expires_at timestamptz not null,
  access_expires_at timestamptz not null,
  accepted_at timestamptz,
  revoked_at timestamptz,
  constraint specialist_grant_request_unique unique (owner_id, request_id),
  check (owner_id <> recipient_id and data_from <= data_through),
  check (created_at < invite_expires_at and invite_expires_at <= access_expires_at)
);
create index specialist_grants_owner_idx
  on bil_specialist_private.grants(owner_id, id);
create index specialist_grants_recipient_idx
  on bil_specialist_private.grants(recipient_id, id);

create table bil_specialist_private.daily_snapshot (
  grant_id uuid not null references bil_specialist_private.grants(id) on delete cascade,
  local_day date not null,
  scope text not null,
  metrics jsonb not null,
  primary key (grant_id, local_day, scope)
);

create table bil_specialist_private.proposals (
  id bigint generated always as identity primary key,
  grant_id uuid not null references bil_specialist_private.grants(id) on delete cascade,
  request_id uuid not null,
  kind text not null check (kind in ('recipe', 'plan')),
  payload jsonb not null,
  created_at timestamptz not null,
  constraint specialist_proposal_request_unique unique (grant_id, request_id)
);
create index specialist_proposals_grant_idx
  on bil_specialist_private.proposals(grant_id, id);

alter table bil_specialist_private.grants enable row level security;
alter table bil_specialist_private.daily_snapshot enable row level security;
alter table bil_specialist_private.proposals enable row level security;
revoke all on all tables in schema bil_specialist_private from public, anon, authenticated;
revoke all on all sequences in schema bil_specialist_private from public, anon, authenticated;

create function bil_specialist_private.actor()
returns uuid language plpgsql stable security invoker set search_path = ''
as $$
declare actor_id uuid := auth.uid();
begin
  if actor_id is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'sign-in required' using errcode = '42501';
  end if;
  return actor_id;
end;
$$;

create function bil_specialist_private.valid_metrics(p_scope text, p_metrics jsonb)
returns boolean language plpgsql immutable security invoker set search_path = ''
as $$
declare allowed text[];
declare metric record;
begin
  if p_metrics is null or pg_catalog.jsonb_typeof(p_metrics) <> 'object'
     or p_metrics = '{}'::jsonb then return false; end if;

  allowed := case p_scope
    when 'nutrition' then array['energy_kcal', 'protein_g', 'carbohydrate_g', 'fat_g', 'fiber_g']
    when 'activity' then array['steps', 'active_minutes']
    when 'sleep' then array['sleep_minutes']
    when 'progress' then array['weight_kg']
  end;
  if allowed is null then return false; end if;

  for metric in select key, value from pg_catalog.jsonb_each(p_metrics) loop
    if not metric.key = any(allowed) or pg_catalog.jsonb_typeof(metric.value) <> 'number' then
      return false;
    end if;
    if (metric.value #>> '{}')::numeric not between 0 and 1000000000 then return false; end if;
  end loop;
  return true;
end;
$$;

create function bil_specialist_private.invite(
  p_request_id uuid, p_recipient_id uuid, p_scopes text[], p_data_from date, p_data_through date,
  p_invite_expires_at timestamptz, p_access_expires_at timestamptz, p_days jsonb
)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare owner_id uuid := bil_specialist_private.actor();
declare created_at timestamptz := pg_catalog.clock_timestamp();
declare request_hash bytea;
declare grant_id uuid;
declare entry jsonb;
declare entry_date date;
declare entry_scope text;
begin
  if p_request_id is null or p_recipient_id is null or p_recipient_id = owner_id
     or not exists (select 1 from auth.users u where u.id = p_recipient_id)
     or p_data_from is null or not pg_catalog.isfinite(p_data_from)
     or p_data_through is null or not pg_catalog.isfinite(p_data_through)
     or p_data_from > p_data_through
     or p_invite_expires_at is null or not pg_catalog.isfinite(p_invite_expires_at)
     or p_access_expires_at is null or not pg_catalog.isfinite(p_access_expires_at)
     or p_access_expires_at < p_invite_expires_at
     or pg_catalog.array_ndims(p_scopes) is distinct from 1
     or p_scopes <@ array['nutrition', 'activity', 'sleep', 'progress'] is not true
     or pg_catalog.cardinality(p_scopes) <> (
       select count(distinct scope) from pg_catalog.unnest(p_scopes) as scope
     )
     or p_days is null or pg_catalog.jsonb_typeof(p_days) <> 'array'
     or pg_catalog.pg_column_size(p_days) > 524288 then
    raise exception 'invalid specialist share' using errcode = '22023';
  end if;
  if pg_catalog.jsonb_array_length(p_days) > 2048 then
    raise exception 'invalid specialist share' using errcode = '22023';
  end if;

  request_hash := pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.jsonb_build_array(
    p_recipient_id, p_scopes, p_data_from - date '2000-01-01', p_data_through - date '2000-01-01',
    extract(epoch from p_invite_expires_at), extract(epoch from p_access_expires_at),
    p_days
  )::text, 'UTF8'));
  insert into bil_specialist_private.grants as g (
    owner_id, request_id, request_sha256, recipient_id, scopes, data_from, data_through, created_at,
    invite_expires_at, access_expires_at
  ) select
    owner_id, p_request_id, request_hash, p_recipient_id, p_scopes, p_data_from, p_data_through,
    created_at, p_invite_expires_at, p_access_expires_at
  where p_invite_expires_at > created_at
  on conflict on constraint specialist_grant_request_unique do nothing
  returning g.id into grant_id;
  if not found then
    select g.id into grant_id from bil_specialist_private.grants g
    where g.owner_id = bil_specialist_private.actor() and g.request_id = p_request_id
      and g.request_sha256 = request_hash and g.revoked_at is null
      and g.access_expires_at > pg_catalog.clock_timestamp()
      and (g.accepted_at is not null or g.invite_expires_at > pg_catalog.clock_timestamp());
    if not found then
      raise exception 'invalid specialist share' using errcode = '22023';
    end if;
    return grant_id;
  end if;

  for entry in select value from pg_catalog.jsonb_array_elements(p_days) loop
    if pg_catalog.jsonb_typeof(entry) <> 'object' then
      raise exception 'invalid specialist report row' using errcode = '22023';
    end if;
    entry_scope := entry->>'scope';
    if (entry - array['day','scope','metrics']) <> '{}'::jsonb
       or not coalesce((entry->>'day') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$', false)
       or not coalesce(entry_scope = any(p_scopes), false)
       or not bil_specialist_private.valid_metrics(entry_scope, entry->'metrics') then
      raise exception 'invalid specialist report row' using errcode = '22023';
    end if;

    begin
      entry_date := (entry->>'day')::date;
    exception when invalid_datetime_format or datetime_field_overflow then
      raise exception 'invalid specialist report row' using errcode = '22023';
    end;
    if entry_date not between p_data_from and p_data_through then
      raise exception 'invalid specialist report row' using errcode = '22023';
    end if;
    insert into bil_specialist_private.daily_snapshot (grant_id, local_day, scope, metrics)
    values (grant_id, entry_date, entry_scope, entry->'metrics')
    on conflict on constraint daily_snapshot_pkey do nothing;
    if not found then
      raise exception 'invalid specialist report row' using errcode = '22023';
    end if;
  end loop;
  return grant_id;
end;
$$;

create function bil_specialist_private.accept_invite(p_grant_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare actor_id uuid := bil_specialist_private.actor();
declare grant_row bil_specialist_private.grants;
declare checked_at timestamptz;
begin
  select g.* into grant_row from bil_specialist_private.grants g
  where g.id = p_grant_id and g.recipient_id = actor_id for update;
  checked_at := pg_catalog.clock_timestamp();
  if not found or grant_row.revoked_at is not null
     or grant_row.access_expires_at <= checked_at
     or (grant_row.accepted_at is null and grant_row.invite_expires_at <= checked_at) then
    raise exception 'specialist share unavailable' using errcode = '42501';
  end if;
  if grant_row.accepted_at is null then
    update bil_specialist_private.grants g set accepted_at = checked_at where g.id = p_grant_id;
  end if;
end;
$$;

-- The parent-row lock orders access against accept/revoke, including proposal writes.
-- Check wall-clock expiry after obtaining that lock.
create function bil_specialist_private.lock_active(p_grant_id uuid, p_recipient boolean)
returns bil_specialist_private.grants language plpgsql security invoker set search_path = ''
as $$
declare actor_id uuid := bil_specialist_private.actor();
declare grant_row bil_specialist_private.grants;
begin
  select g.* into grant_row from bil_specialist_private.grants g
  where g.id = p_grant_id
    and actor_id = case when p_recipient then g.recipient_id else g.owner_id end
  for share;
  if not found or grant_row.revoked_at is not null or grant_row.accepted_at is null
     or grant_row.access_expires_at <= pg_catalog.clock_timestamp() then
    raise exception 'specialist share unavailable' using errcode = '42501';
  end if;
  return grant_row;
end;
$$;

create function bil_specialist_private.read_report(p_grant_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare grant_row bil_specialist_private.grants;
declare report_days jsonb;
begin
  grant_row := bil_specialist_private.lock_active(p_grant_id, true);
  select coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object('day', d.local_day, 'scope', d.scope, 'metrics', d.metrics)
    order by d.local_day, d.scope
  ), '[]'::jsonb) into report_days from bil_specialist_private.daily_snapshot d
  where d.grant_id = grant_row.id
    and d.scope = any(grant_row.scopes)
    and d.local_day between grant_row.data_from and grant_row.data_through;
  return pg_catalog.jsonb_build_object(
    'scopes', grant_row.scopes, 'data_from', grant_row.data_from,
    'data_through', grant_row.data_through, 'access_expires_at', grant_row.access_expires_at,
    'days', report_days
  );
end;
$$;

create function bil_specialist_private.revoke_grant(p_grant_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare actor_id uuid := bil_specialist_private.actor();
begin
  update bil_specialist_private.grants as g
    set revoked_at = coalesce(g.revoked_at, pg_catalog.clock_timestamp())
  where g.id = p_grant_id and g.owner_id = actor_id;
  if not found then raise exception 'specialist share unavailable' using errcode = '42501'; end if;
  delete from bil_specialist_private.daily_snapshot d where d.grant_id = p_grant_id;
  delete from bil_specialist_private.proposals p where p.grant_id = p_grant_id;
end;
$$;

create function bil_specialist_private.valid_text(p_value jsonb, p_max integer)
returns boolean language sql immutable security invoker set search_path = ''
as $$
  select coalesce(pg_catalog.jsonb_typeof(p_value) = 'string'
    and pg_catalog.char_length(pg_catalog.btrim(p_value #>> '{}')) between 1 and p_max, false)
$$;

create function bil_specialist_private.valid_lines(p_values jsonb, p_count integer)
returns boolean language plpgsql immutable security invoker set search_path = ''
as $$
declare entry jsonb;
begin
  if p_values is null or pg_catalog.jsonb_typeof(p_values) <> 'array' then return false; end if;
  if pg_catalog.jsonb_array_length(p_values) not between 1 and p_count then return false; end if;
  for entry in select value from pg_catalog.jsonb_array_elements(p_values) loop
    if not bil_specialist_private.valid_text(entry, 500) then return false; end if;
  end loop;
  return true;
end;
$$;

create function bil_specialist_private.send_proposal(p_grant_id uuid, p_request_id uuid, p_kind text, p_payload jsonb)
returns bigint language plpgsql security definer set search_path = ''
as $$
declare grant_row bil_specialist_private.grants;
declare proposal_id bigint;
begin
  grant_row := bil_specialist_private.lock_active(p_grant_id, true);
  if p_request_id is null or p_kind is null or p_kind not in ('recipe', 'plan') or p_payload is null
     or pg_catalog.jsonb_typeof(p_payload) <> 'object'
     or pg_catalog.pg_column_size(p_payload) > 32768
     or not bil_specialist_private.valid_text(p_payload->'title', 160) then
    raise exception 'invalid specialist proposal' using errcode = '22023';
  end if;
  if p_kind = 'recipe' then
    if (p_payload - array['title','ingredients','steps']) <> '{}'::jsonb
       or not bil_specialist_private.valid_lines(p_payload->'ingredients', 30)
       or not bil_specialist_private.valid_lines(p_payload->'steps', 30) then
      raise exception 'invalid specialist proposal' using errcode = '22023';
    end if;
  elsif (p_payload - array['title','actions']) <> '{}'::jsonb
       or not bil_specialist_private.valid_lines(p_payload->'actions', 40) then
    raise exception 'invalid specialist proposal' using errcode = '22023';
  end if;

  insert into bil_specialist_private.proposals as p (grant_id, request_id, kind, payload, created_at)
  values (grant_row.id, p_request_id, p_kind, p_payload, pg_catalog.clock_timestamp())
  on conflict on constraint specialist_proposal_request_unique do nothing returning p.id into proposal_id;
  if not found then
    select p.id into proposal_id from bil_specialist_private.proposals p
    where p.grant_id = grant_row.id and p.request_id = p_request_id
      and p.kind = p_kind and p.payload = p_payload;
    if not found then
      raise exception 'invalid specialist proposal' using errcode = '22023';
    end if;
  end if;
  return proposal_id;
end;
$$;

create function bil_specialist_private.read_proposals(p_grant_id uuid, p_after bigint)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare grant_row bil_specialist_private.grants;
declare items jsonb;
begin
  grant_row := bil_specialist_private.lock_active(p_grant_id, false);
  if p_after is null or p_after < 0 then
    raise exception 'invalid proposal cursor' using errcode = '22023';
  end if;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(p) order by p.id), '[]'::jsonb)
    into items from (
      select id, kind, payload, created_at from bil_specialist_private.proposals
      where grant_id = grant_row.id and id > p_after order by id limit 50
    ) p;
  return items;
end;
$$;

create function bil_specialist_private.list_grants(p_after uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare actor_id uuid := bil_specialist_private.actor();
declare checked_at timestamptz := pg_catalog.clock_timestamp();
declare items jsonb;
begin
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(item) order by item.id), '[]'::jsonb)
    into items from (
      select g.id, g.scopes, g.data_from, g.data_through, g.invite_expires_at, g.access_expires_at,
        case when g.owner_id = actor_id then 'owner' else 'recipient' end as relationship,
        case when g.revoked_at is not null then 'revoked'
             when g.access_expires_at <= checked_at
               or (g.accepted_at is null and g.invite_expires_at <= checked_at) then 'expired'
             when g.accepted_at is null then 'pending' else 'active' end as status
      from bil_specialist_private.grants g
      where (p_after is null or g.id > p_after)
        and (g.owner_id = actor_id or (
          g.recipient_id = actor_id and g.revoked_at is null and g.access_expires_at > checked_at
          and (g.accepted_at is not null or g.invite_expires_at > checked_at)
        ))
      order by g.id limit 50
    ) item;
  return items;
end;
$$;

revoke all on all functions in schema bil_specialist_private from public, anon, authenticated;
grant execute on function bil_specialist_private.invite(uuid,uuid,text[],date,date,timestamptz,timestamptz,jsonb),
  bil_specialist_private.accept_invite(uuid), bil_specialist_private.read_report(uuid),
  bil_specialist_private.revoke_grant(uuid), bil_specialist_private.send_proposal(uuid,uuid,text,jsonb),
  bil_specialist_private.read_proposals(uuid,bigint), bil_specialist_private.list_grants(uuid) to authenticated;

create function public.bil_specialist_invite_v1(
  p_request_id uuid, p_recipient_id uuid, p_scopes text[], p_data_from date, p_data_through date,
  p_invite_expires_at timestamptz, p_access_expires_at timestamptz, p_days jsonb
)
returns uuid language sql security invoker set search_path = ''
as $$
  select bil_specialist_private.invite(
    p_request_id,p_recipient_id,p_scopes,p_data_from,p_data_through,p_invite_expires_at,p_access_expires_at,p_days
  )
$$;

create function public.bil_specialist_accept_v1(p_grant_id uuid)
returns void language sql security invoker set search_path = ''
as $$ select bil_specialist_private.accept_invite(p_grant_id) $$;

create function public.bil_specialist_report_v1(p_grant_id uuid)
returns jsonb language sql security invoker set search_path = ''
as $$ select bil_specialist_private.read_report(p_grant_id) $$;

create function public.bil_specialist_revoke_v1(p_grant_id uuid)
returns void language sql security invoker set search_path = ''
as $$ select bil_specialist_private.revoke_grant(p_grant_id) $$;

create function public.bil_specialist_send_proposal_v1(p_grant_id uuid, p_request_id uuid, p_kind text, p_payload jsonb)
returns bigint language sql security invoker set search_path = ''
as $$ select bil_specialist_private.send_proposal(p_grant_id,p_request_id,p_kind,p_payload) $$;

create function public.bil_specialist_proposals_v1(p_grant_id uuid, p_after bigint default 0)
returns jsonb language sql security invoker set search_path = ''
as $$ select bil_specialist_private.read_proposals(p_grant_id,p_after) $$;

create function public.bil_specialist_grants_v1(p_after uuid default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select bil_specialist_private.list_grants(p_after) $$;

revoke all on function public.bil_specialist_invite_v1(uuid,uuid,text[],date,date,timestamptz,timestamptz,jsonb),
  public.bil_specialist_accept_v1(uuid), public.bil_specialist_report_v1(uuid), public.bil_specialist_revoke_v1(uuid),
  public.bil_specialist_send_proposal_v1(uuid,uuid,text,jsonb), public.bil_specialist_proposals_v1(uuid,bigint),
  public.bil_specialist_grants_v1(uuid) from public, anon, authenticated;
grant execute on function public.bil_specialist_invite_v1(uuid,uuid,text[],date,date,timestamptz,timestamptz,jsonb),
  public.bil_specialist_accept_v1(uuid), public.bil_specialist_report_v1(uuid), public.bil_specialist_revoke_v1(uuid),
  public.bil_specialist_send_proposal_v1(uuid,uuid,text,jsonb), public.bil_specialist_proposals_v1(uuid,bigint),
  public.bil_specialist_grants_v1(uuid) to authenticated;

commit;

