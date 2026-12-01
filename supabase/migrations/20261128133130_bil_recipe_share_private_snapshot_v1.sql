begin;

create schema bil_recipe_share_private;
revoke all on schema bil_recipe_share_private from public, anon, authenticated;
grant usage on schema bil_recipe_share_private to service_role;

create table bil_recipe_share_private.snapshots (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  token_sha256 bytea not null unique check (octet_length(token_sha256) = 32),
  recipe jsonb,
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null default (statement_timestamp() + interval '720 hours'),
  revoked_at timestamptz,
  unique (owner_id, request_id),
  check (expires_at > created_at and expires_at <= created_at + interval '720 hours'),
  check ((recipe is null) = (revoked_at is not null))
);

alter table bil_recipe_share_private.snapshots enable row level security;
revoke all on bil_recipe_share_private.snapshots from public, anon, authenticated;
grant select, insert on bil_recipe_share_private.snapshots to service_role;
grant update (recipe, revoked_at) on bil_recipe_share_private.snapshots to service_role;
create policy recipe_share_service_access on bil_recipe_share_private.snapshots
  for all to service_role using (true) with check (true);
create index recipe_share_owner_active_order
  on bil_recipe_share_private.snapshots(owner_id, created_at desc, id desc)
  where revoked_at is null;
create index recipe_share_pending_expiration_order
  on bil_recipe_share_private.snapshots(expires_at, id)
  where revoked_at is null;

-- This is an export of an individual recipe, never an account, diary, daily
-- history or a saved-recipe row. Client and Edge validation should also enforce
-- the parser's recipe rules. This allowlist guards the storage boundary itself.
create function bil_recipe_share_private.is_export(p_recipe jsonb)
returns boolean language plpgsql stable security invoker set search_path = ''
as $$
declare
  item jsonb;
  facts jsonb;
  provenance jsonb;
  optional_facts jsonb;
begin
  if jsonb_typeof(p_recipe) is distinct from 'object'
      or octet_length(p_recipe::text) > 71680
      or not (p_recipe ?& array['name','servings','prepMinutes','cookMinutes','ingredients','steps'])
      or (p_recipe - array['name','servings','prepMinutes','cookMinutes','ingredients','steps','cookedWeightGrams','sourceUrl','nutrition']) <> '{}'::jsonb
      or jsonb_typeof(p_recipe->'name') <> 'string'
      or length(btrim(p_recipe->>'name')) not between 1 and 120
      or jsonb_typeof(p_recipe->'servings') <> 'number'
      or jsonb_typeof(p_recipe->'prepMinutes') <> 'number'
      or jsonb_typeof(p_recipe->'cookMinutes') <> 'number'
      or jsonb_typeof(p_recipe->'ingredients') <> 'array'
      or jsonb_typeof(p_recipe->'steps') <> 'array'
  then
    return false;
  end if;
  if (p_recipe->>'servings')::numeric not between 1 and 100
      or (p_recipe->>'prepMinutes')::numeric not between 0 and 1440
      or (p_recipe->>'cookMinutes')::numeric not between 0 and 2880
      or (p_recipe->>'servings')::numeric % 1 <> 0
      or (p_recipe->>'prepMinutes')::numeric % 1 <> 0
      or (p_recipe->>'cookMinutes')::numeric % 1 <> 0
      or jsonb_array_length(p_recipe->'ingredients') not between 1 and 100
      or jsonb_array_length(p_recipe->'steps') not between 1 and 100
  then
    return false;
  end if;
  if p_recipe ? 'cookedWeightGrams' then
    if jsonb_typeof(p_recipe->'cookedWeightGrams') <> 'number' then
      return false;
    end if;
    if (p_recipe->>'cookedWeightGrams')::numeric not between 0.001 and 100000 then
      return false;
    end if;
  end if;
  if p_recipe ? 'sourceUrl' and (
      jsonb_typeof(p_recipe->'sourceUrl') <> 'string'
      or length(p_recipe->>'sourceUrl') > 2048
      or p_recipe->>'sourceUrl' !~ '^https://[a-zA-Z0-9.-]+(/[[:graph:]]*)?$'
      or p_recipe->>'sourceUrl' ~ '[?@#]'
  ) then
    return false;
  end if;
  for item in select value from jsonb_array_elements(p_recipe->'ingredients') loop
    if jsonb_typeof(item) <> 'object' then
      return false;
    end if;
    if not (item ?& array['name','quantity','unit'])
        or (item - array['name','quantity','unit','sourceRecordId']) <> '{}'::jsonb
        or jsonb_typeof(item->'name') <> 'string'
        or length(btrim(item->>'name')) not between 1 and 120
        or jsonb_typeof(item->'quantity') <> 'number'
        or jsonb_typeof(item->'unit') <> 'string'
        or item->>'unit' not in ('g','kg','mg','ml','l','tsp','tbsp','cup','piece','slice','oz')
        or (item ? 'sourceRecordId' and (
          jsonb_typeof(item->'sourceRecordId') <> 'string'
          or item->>'sourceRecordId' !~ '^usda:[0-9]{1,195}$'
        ))
    then
      return false;
    end if;
    if (item->>'quantity')::numeric <= 0 or (item->>'quantity')::numeric > 100000 then
      return false;
    end if;
  end loop;
  for item in select value from jsonb_array_elements(p_recipe->'steps') loop
    if jsonb_typeof(item) <> 'string' or length(btrim(item #>> '{}')) not between 1 and 1000 then
      return false;
    end if;
  end loop;
  if p_recipe ? 'nutrition' then
    facts := p_recipe->'nutrition';
    provenance := facts->'provenance';
    if jsonb_typeof(facts) <> 'object'
        or jsonb_typeof(provenance) is distinct from 'object'
    then
      return false;
    end if;
    if not (facts ?& array['caloriesKcal','proteinG','carbohydrateG','fatG','provenance'])
        or (facts - array['caloriesKcal','proteinG','carbohydrateG','fatG','fiberG','sugarG','sodiumMg','potassiumMg','calciumMg','magnesiumMg','phosphorusMg','ironMg','vitaminCMg','provenance','additionalNutrients']) <> '{}'::jsonb
        or not (provenance ?& array['source','recordId','verifiedAt'])
        or (provenance - array['source','recordId','verifiedAt']) <> '{}'::jsonb
        or jsonb_typeof(provenance->'source') <> 'string'
        or jsonb_typeof(provenance->'recordId') <> 'string'
        or jsonb_typeof(provenance->'verifiedAt') <> 'string'
        or length(btrim(provenance->>'source')) not between 1 and 200
        or length(btrim(provenance->>'recordId')) not between 1 and 200
        or provenance->>'recordId' ~ '^local:'
        or provenance->>'verifiedAt' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z$'
    then
      return false;
    end if;
    begin
      if (provenance->>'verifiedAt')::timestamptz > statement_timestamp() + interval '5 minutes' then
        return false;
      end if;
    exception when datetime_field_overflow or invalid_datetime_format then
      return false;
    end;
    for item in select value from jsonb_each(facts - array['provenance','additionalNutrients']) loop
      if jsonb_typeof(item) <> 'number' then
        return false;
      end if;
      if (item #>> '{}')::numeric not between 0 and 100000 then
        return false;
      end if;
    end loop;
    if facts ? 'additionalNutrients' then
      optional_facts := facts->'additionalNutrients';
      if jsonb_typeof(optional_facts) <> 'object' then
        return false;
      end if;
      if (optional_facts - array['saturatedFat','polyunsaturatedFat','monounsaturatedFat','transFat','cholesterol','vitaminA']) <> '{}'::jsonb then
        return false;
      end if;
      for item in select value from jsonb_each(optional_facts) loop
        if jsonb_typeof(item) not in ('number','null') then
          return false;
        end if;
        if (item #>> '{}')::numeric not between 0 and 10000000 then
          return false;
        end if;
      end loop;
    end if;
  end if;
  return true;
end;
$$;

create function public.bil_recipe_share_create_v1(
  p_owner uuid, p_request uuid, p_token text, p_recipe jsonb
) returns uuid language plpgsql security invoker set search_path = ''
as $$
declare
  token_hash bytea;
  share_id uuid;
begin
  if p_owner is null or p_request is null or p_token is null
      or p_token !~ '^[A-Za-z0-9_-]{43}$'
      or not bil_recipe_share_private.is_export(p_recipe)
  then
    raise exception 'invalid recipe export' using errcode = '22023';
  end if;
  token_hash := sha256(convert_to(p_token, 'UTF8'));
  insert into bil_recipe_share_private.snapshots(owner_id, request_id, token_sha256, recipe)
  values (p_owner, p_request, token_hash, p_recipe)
  on conflict (owner_id, request_id) do nothing;

  select id into share_id from bil_recipe_share_private.snapshots
  where owner_id = p_owner and request_id = p_request and token_sha256 = token_hash
    and recipe = p_recipe and revoked_at is null
    and expires_at > statement_timestamp();
  if not found then
    if exists (
      select from bil_recipe_share_private.snapshots
      where owner_id = p_owner and request_id = p_request and token_sha256 = token_hash
        and (revoked_at is not null or expires_at <= statement_timestamp())
    ) then
      raise exception 'recipe share request retired' using errcode = 'PT410';
    end if;
    raise exception 'recipe share request already used' using errcode = '22023';
  end if;
  return share_id;
end;
$$;

create function public.bil_recipe_share_resolve_v1(p_token text)
returns jsonb language sql stable security invoker set search_path = ''
as $$
  select recipe from bil_recipe_share_private.snapshots
  where p_token ~ '^[A-Za-z0-9_-]{43}$'
    and token_sha256 = sha256(convert_to(p_token, 'UTF8'))
    and revoked_at is null
    and expires_at > statement_timestamp();
$$;

-- A second device can revoke any active link without recovering its raw
-- capability. Only the owner-scoped identifiers and names leave this query.
create function public.bil_recipe_share_list_v1(p_owner uuid, p_after uuid)
returns jsonb language plpgsql stable security invoker set search_path = ''
as $$
declare
  cursor_time timestamptz;
  result jsonb;
begin
  if p_after is not null then
    select created_at into cursor_time
    from bil_recipe_share_private.snapshots
    where owner_id = p_owner and id = p_after;
    if not found then
      raise exception 'invalid recipe share cursor' using errcode = '22023';
    end if;
  end if;
  with page as (
    select id, recipe->>'name' as name, created_at, expires_at,
      row_number() over (order by created_at desc, id desc) as position
    from bil_recipe_share_private.snapshots
    where owner_id = p_owner and revoked_at is null
      and expires_at > statement_timestamp()
      and (p_after is null or (created_at, id) < (cursor_time, p_after))
    order by created_at desc, id desc
    limit 51
  )
  select jsonb_build_object(
    'shares', coalesce(jsonb_agg(
      jsonb_build_object(
        'id', id, 'name', name, 'createdAt', created_at, 'expiresAt', expires_at
      )
      order by position
    ) filter (where position <= 50), '[]'::jsonb),
    'next', case when count(*) = 51
      then max(id::text) filter (where position = 50) end
  ) into result from page;
  return result;
end;
$$;

create function public.bil_recipe_share_revoke_v1(p_owner uuid, p_id uuid)
returns boolean language plpgsql security invoker set search_path = ''
as $$
begin
  update bil_recipe_share_private.snapshots
  set recipe = null, revoked_at = statement_timestamp()
  where owner_id = p_owner and id = p_id and revoked_at is null;
  if found then
    return true;
  end if;
  return exists (
    select 1 from bil_recipe_share_private.snapshots
    where owner_id = p_owner and id = p_id and revoked_at is not null
  );
end;
$$;

-- The deadline immediately closes access in the read functions. A trusted
-- maintenance runner clears the expired content in bounded batches. Keep only
-- the tombstone needed to reject replay of an earlier create operation.
create function public.bil_recipe_share_purge_expired_v1(p_limit integer default 250)
returns integer language plpgsql security invoker set search_path = ''
as $$
declare
  removed integer;
begin
  if p_limit is null or p_limit not between 1 and 1000 then
    raise exception 'invalid recipe share purge batch' using errcode = '22023';
  end if;
  with due as (
    select id from bil_recipe_share_private.snapshots
    where revoked_at is null and expires_at <= statement_timestamp()
    order by expires_at, id
    limit p_limit
    for update skip locked
  )
  update bil_recipe_share_private.snapshots as snapshot
  set recipe = null, revoked_at = statement_timestamp()
  from due
  where snapshot.id = due.id;
  get diagnostics removed = row_count;
  return removed;
end;
$$;

revoke all on function bil_recipe_share_private.is_export(jsonb) from public, anon, authenticated;
grant execute on function bil_recipe_share_private.is_export(jsonb) to service_role;
revoke all on function public.bil_recipe_share_create_v1(uuid,uuid,text,jsonb),
  public.bil_recipe_share_resolve_v1(text),
  public.bil_recipe_share_list_v1(uuid,uuid),
  public.bil_recipe_share_revoke_v1(uuid,uuid),
  public.bil_recipe_share_purge_expired_v1(integer) from public, anon, authenticated;
grant execute on function public.bil_recipe_share_create_v1(uuid,uuid,text,jsonb),
  public.bil_recipe_share_resolve_v1(text),
  public.bil_recipe_share_list_v1(uuid,uuid),
  public.bil_recipe_share_revoke_v1(uuid,uuid),
  public.bil_recipe_share_purge_expired_v1(integer) to service_role;

commit;
