begin;

create schema bil_diary_events_private;
revoke all on schema bil_diary_events_private from public, anon, authenticated, service_role;

create table bil_diary_events_private.grants (
  owner_id uuid not null references auth.users(id) on delete cascade,
  scope text not null check (scope in ('water_evidence', 'exercise_history')),
  policy_version smallint not null default 1 check (policy_version = 1),
  consent_revision bigint not null check (consent_revision between 1 and 9007199254740991),
  consent_epoch uuid,
  vault_secret_id uuid unique,
  water_progress_granted_at timestamptz,
  next_change_sequence bigint not null default 0 check (next_change_sequence between 0 and 9007199254740991),
  record_count integer not null default 0 check (record_count between 0 and 10000),
  operation_count integer not null default 0 check (operation_count between 0 and 50000),
  changed_at timestamptz not null default now(),
  primary key (owner_id, scope),
  unique (owner_id, scope, consent_epoch),
  check ((scope = 'water_evidence' and consent_epoch is not null) = (water_progress_granted_at is not null)),
  check (consent_epoch is not null or (
    vault_secret_id is null and next_change_sequence = 0 and record_count = 0 and operation_count = 0
  ))
);

create table bil_diary_events_private.event_records (
  owner_id uuid not null,
  scope text not null,
  consent_epoch uuid not null,
  record_key bytea not null check (octet_length(record_key) = 32),
  record_revision bigint not null check (record_revision between 1 and 9007199254740991),
  change_sequence bigint not null check (change_sequence between 1 and 9007199254740991),
  tombstone boolean not null,
  sealed jsonb,
  committed_at timestamptz not null default now(),
  primary key (owner_id, scope, consent_epoch, record_key),
  unique (owner_id, scope, consent_epoch, change_sequence),
  foreign key (owner_id, scope, consent_epoch)
    references bil_diary_events_private.grants(owner_id, scope, consent_epoch) on delete cascade,
  check (tombstone = (sealed is null))
);

create table bil_diary_events_private.operations (
  owner_id uuid not null,
  scope text not null,
  consent_epoch uuid not null,
  operation_id uuid not null,
  request_digest bytea not null check (octet_length(request_digest) = 32),
  disposition text not null check (disposition in ('applied', 'conflict', 'tombstoned')),
  record_revision bigint not null check (record_revision between 0 and 9007199254740991),
  change_sequence bigint not null check (change_sequence between 0 and 9007199254740991),
  created_at timestamptz not null default now(),
  primary key (owner_id, scope, consent_epoch, operation_id),
  foreign key (owner_id, scope, consent_epoch)
    references bil_diary_events_private.grants(owner_id, scope, consent_epoch) on delete cascade
);

create index bil_diary_events_water_cleanup_v1 on bil_diary_events_private.grants (owner_id)
  where scope = 'water_evidence' and consent_epoch is not null;

alter table bil_diary_events_private.grants enable row level security;
alter table bil_diary_events_private.event_records enable row level security;
alter table bil_diary_events_private.operations enable row level security;
revoke all on all tables in schema bil_diary_events_private from public, anon, authenticated, service_role;

create function bil_diary_events_private.owner_scope(p_scope text)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  v_owner uuid := (select auth.uid());
begin
  if v_owner is null
    or (auth.jwt()->>'role') is distinct from 'authenticated'
    or coalesce(auth.jwt()->>'is_anonymous', 'false') <> 'false' then
    raise exception 'diary_event_authentication_required' using errcode = '42501';
  end if;
  if p_scope is null or p_scope not in ('water_evidence', 'exercise_history') then
    raise exception 'invalid_diary_event_scope' using errcode = '22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.diary-events.v1.' || v_owner::text || '.' || p_scope, 0
  ));
  return v_owner;
end;
$$;

create function bil_diary_events_private.water_progress_stamp(p_owner uuid)
returns timestamptz language sql security invoker set search_path = '' as $$
  select case when receipt.granted and receipt.policy_version = '1' then receipt.recorded_at end
  from public.bil_consent_receipts receipt
  where receipt.user_id = p_owner and receipt.purpose = 'cloud_sync'
  order by receipt.recorded_at desc, receipt.granted asc, receipt.policy_version desc
  limit 1 for share
$$;

create function bil_diary_events_private.state_json(p_scope text, p_grant bil_diary_events_private.grants)
returns jsonb language sql security invoker set search_path = '' as $$
  select pg_catalog.jsonb_build_object(
    'protocol_version', 1, 'scope', p_scope, 'consent_policy_version', 1,
    'granted', p_grant.consent_epoch is not null,
    'consent_revision', coalesce(p_grant.consent_revision, 0), 'consent_epoch', p_grant.consent_epoch
  )
$$;

-- Shares the owner/scope lock with grant, key and exchange. The function is
-- private and called only after holding that lock or the referenced row lock.
create function bil_diary_events_private.retire_epoch(p_grant bil_diary_events_private.grants)
returns bil_diary_events_private.grants language plpgsql security invoker set search_path = '' as $$
declare
  v_retired bil_diary_events_private.grants;
begin
  delete from bil_diary_events_private.operations
  where owner_id = p_grant.owner_id and scope = p_grant.scope and consent_epoch = p_grant.consent_epoch;
  delete from bil_diary_events_private.event_records
  where owner_id = p_grant.owner_id and scope = p_grant.scope and consent_epoch = p_grant.consent_epoch;
  update bil_diary_events_private.grants
    set consent_revision = p_grant.consent_revision + 1,
        consent_epoch = null, vault_secret_id = null, water_progress_granted_at = null,
        next_change_sequence = 0, record_count = 0, operation_count = 0, changed_at = pg_catalog.now()
    where owner_id = p_grant.owner_id and scope = p_grant.scope
    returning * into v_retired;
  if p_grant.vault_secret_id is not null then
    delete from vault.secrets where id = p_grant.vault_secret_id;
  end if;
  return v_retired;
end;
$$;

create function bil_diary_events_private.delete_owner_scope_key()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.vault_secret_id is not null then
    delete from vault.secrets where id = old.vault_secret_id;
  end if;
  return old;
end;
$$;

create trigger bil_diary_events_delete_scope_key
after delete on bil_diary_events_private.grants for each row
execute function bil_diary_events_private.delete_owner_scope_key();

create function public.bil_diary_event_state_v1(p_scope text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_events_private.owner_scope(p_scope);
  v_grant bil_diary_events_private.grants;
begin
  select * into v_grant from bil_diary_events_private.grants where owner_id = v_owner and scope = p_scope;
  if p_scope = 'water_evidence' and v_grant.consent_epoch is not null
    and v_grant.water_progress_granted_at is distinct from bil_diary_events_private.water_progress_stamp(v_owner) then
    v_grant := bil_diary_events_private.retire_epoch(v_grant);
  end if;
  return bil_diary_events_private.state_json(p_scope, v_grant);
end;
$$;

create function public.bil_set_diary_event_consent_v1(
  p_scope text, p_granted boolean, p_policy_version smallint, p_expected_consent_revision bigint
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_events_private.owner_scope(p_scope);
  v_grant bil_diary_events_private.grants;
  v_water_stamp timestamptz;
  v_revision bigint;
begin
  if p_granted is null or p_policy_version is distinct from 1
    or p_expected_consent_revision is null or p_expected_consent_revision < 0
    or p_expected_consent_revision > 9007199254740990 then
    raise exception 'invalid_diary_event_consent' using errcode = '22023';
  end if;
  select * into v_grant from bil_diary_events_private.grants where owner_id = v_owner and scope = p_scope;
  v_revision := coalesce(v_grant.consent_revision, 0);
  if p_expected_consent_revision <> v_revision then
    raise exception 'diary_event_consent_conflict' using errcode = '40001';
  end if;
  if not p_granted then
    if v_grant.consent_epoch is not null then
      v_grant := bil_diary_events_private.retire_epoch(v_grant);
    end if;
    return bil_diary_events_private.state_json(p_scope, v_grant);
  end if;
  if p_scope = 'water_evidence' then
    v_water_stamp := bil_diary_events_private.water_progress_stamp(v_owner);
    if v_water_stamp is null then
      raise exception 'diary_water_progress_consent_required' using errcode = '42501';
    end if;
  end if;
  if v_grant.consent_epoch is not null then
    if v_grant.water_progress_granted_at is distinct from v_water_stamp then
      -- Recheck state to retire the invalid epoch before explicitly opting in again.
      raise exception 'diary_event_consent_conflict' using errcode = '40001';
    end if;
    return bil_diary_events_private.state_json(p_scope, v_grant);
  end if;
  insert into bil_diary_events_private.grants (owner_id, scope, consent_revision, consent_epoch, water_progress_granted_at)
  values (v_owner, p_scope, v_revision + 1, pg_catalog.gen_random_uuid(), v_water_stamp)
  on conflict (owner_id, scope) do update set
    consent_revision = excluded.consent_revision, consent_epoch = excluded.consent_epoch,
    water_progress_granted_at = excluded.water_progress_granted_at, changed_at = pg_catalog.now()
  returning * into v_grant;
  return bil_diary_events_private.state_json(p_scope, v_grant);
end;
$$;

create function bil_diary_events_private.active_grant(p_owner uuid, p_scope text, p_epoch uuid)
returns bil_diary_events_private.grants language plpgsql security invoker set search_path = '' as $$
declare
  v_grant bil_diary_events_private.grants;
begin
  select * into v_grant from bil_diary_events_private.grants where owner_id = p_owner and scope = p_scope;
  if v_grant.consent_epoch is null or v_grant.consent_epoch is distinct from p_epoch then
    raise exception 'diary_event_consent_required' using errcode = '42501';
  end if;
  if p_scope = 'water_evidence'
    and v_grant.water_progress_granted_at is distinct from bil_diary_events_private.water_progress_stamp(p_owner) then
    raise exception 'diary_water_progress_consent_required' using errcode = '42501';
  end if;
  return v_grant;
end;
$$;

create function public.bil_diary_event_scope_key_v1(p_scope text, p_epoch uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_events_private.owner_scope(p_scope);
  v_grant bil_diary_events_private.grants := bil_diary_events_private.active_grant(v_owner, p_scope, p_epoch);
  v_key_material text;
  v_secret uuid := v_grant.vault_secret_id;
begin
  if v_secret is null then
    v_key_material := pg_catalog.encode(extensions.gen_random_bytes(32), 'base64');
    v_secret := vault.create_secret(v_key_material, null, 'BIL diary event epoch key v1', null);
    update bil_diary_events_private.grants set vault_secret_id = v_secret
    where owner_id = v_owner and scope = p_scope and consent_epoch = p_epoch;
    if not found then
      -- An account-delete cascade can retire this row outside the scope lock.
      -- Raising rolls back the newly created Vault secret with the failed claim.
      raise exception 'diary_event_consent_required' using errcode = '42501';
    end if;
  else
    select decrypted_secret into v_key_material from vault.decrypted_secrets where id = v_secret;
  end if;
  if v_key_material is null or v_key_material !~ '^[A-Za-z0-9+/]{43}=$' then
    raise exception 'diary_event_key_unavailable' using errcode = '55000';
  end if;
  return pg_catalog.jsonb_build_object(
    'protocol_version', 1, 'scope', p_scope, 'consent_epoch', p_epoch, 'key_material', v_key_material
  );
end;
$$;

create function bil_diary_events_private.valid_sealed_v1(p_sealed jsonb)
returns boolean language sql immutable security invoker set search_path = '' as $$
  select case when pg_catalog.jsonb_typeof(p_sealed) is distinct from 'object' then false else
    pg_catalog.octet_length(p_sealed::text) <= 16384
    and p_sealed - array['_bil_cipher_v','alg','nonce','ciphertext'] = '{}'::jsonb
    and p_sealed->'_bil_cipher_v' is not distinct from '1'::jsonb
    and p_sealed->'alg' is not distinct from '"A256GCM"'::jsonb
    and pg_catalog.jsonb_typeof(p_sealed->'nonce') is not distinct from 'string'
    and p_sealed->>'nonce' ~ '^[A-Za-z0-9_-]{16}$'
    and pg_catalog.jsonb_typeof(p_sealed->'ciphertext') is not distinct from 'string'
    and pg_catalog.length(p_sealed->>'ciphertext') >= 24
    and pg_catalog.mod(pg_catalog.length(p_sealed->>'ciphertext'),4) = 0
    and p_sealed->>'ciphertext' ~ '^[A-Za-z0-9_-]+={0,2}$' end
$$;

create function public.bil_diary_event_exchange_v1(
  p_scope text, p_epoch uuid, p_device_id uuid, p_cursor bigint, p_operations jsonb, p_limit integer
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_events_private.owner_scope(p_scope);
  v_grant bil_diary_events_private.grants := bil_diary_events_private.active_grant(v_owner, p_scope, p_epoch);
  v_op jsonb;
  v_operation_id uuid;
  v_key bytea;
  v_expected bigint;
  v_delete boolean;
  v_digest bytea;
  v_prior bil_diary_events_private.operations;
  v_event bil_diary_events_private.event_records;
  v_revision bigint;
  v_sequence bigint;
  v_disposition text;
  v_replayed boolean;
  v_receipts jsonb := '[]'::jsonb;
  v_records jsonb;
  v_next bigint;
  v_has_more boolean;
begin
  if v_grant.vault_secret_id is null then
    raise exception 'diary_event_key_unavailable' using errcode = '55000';
  end if;
  if p_device_id is null or p_cursor is null or p_cursor < 0 or p_cursor > v_grant.next_change_sequence
    or p_limit is null or p_limit not between 1 and 50
    or pg_catalog.jsonb_typeof(p_operations) is distinct from 'array' then
    raise exception 'invalid_diary_event_batch' using errcode = '22023';
  end if;
  if pg_catalog.jsonb_array_length(p_operations) > 50 or pg_catalog.octet_length(p_operations::text) > 850000 then
    raise exception 'invalid_diary_event_batch' using errcode = '22023';
  end if;

  for v_op in select value from pg_catalog.jsonb_array_elements(p_operations) loop
    if pg_catalog.jsonb_typeof(v_op) is distinct from 'object' then
      raise exception 'invalid_diary_event_operation' using errcode = '22023';
    end if;
    if v_op - array['operation_id','record_key','expected_revision','mutation','sealed'] <> '{}'::jsonb
      or pg_catalog.jsonb_typeof(v_op->'operation_id') is distinct from 'string'
      or v_op->>'operation_id' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      or pg_catalog.jsonb_typeof(v_op->'record_key') is distinct from 'string'
      or v_op->>'record_key' !~ '^[0-9a-f]{64}$'
      or pg_catalog.jsonb_typeof(v_op->'expected_revision') is distinct from 'number'
      or v_op->>'expected_revision' !~ '^(0|[1-9][0-9]{0,15})$'
      or pg_catalog.jsonb_typeof(v_op->'mutation') is distinct from 'string'
      or v_op->>'mutation' not in ('put','delete')
      or not (v_op ? 'sealed') then
      raise exception 'invalid_diary_event_operation' using errcode = '22023';
    end if;

    v_operation_id := (v_op->>'operation_id')::uuid;
    v_key := pg_catalog.decode(v_op->>'record_key','hex');
    v_expected := (v_op->>'expected_revision')::bigint;
    v_delete := v_op->>'mutation' = 'delete';
    if v_expected > 9007199254740990
      or (v_delete and v_op->'sealed' is distinct from 'null'::jsonb)
      or (not v_delete and bil_diary_events_private.valid_sealed_v1(v_op->'sealed') is distinct from true) then
      raise exception 'invalid_diary_event_envelope' using errcode = '22023';
    end if;
    v_digest := pg_catalog.sha256(pg_catalog.convert_to(v_op::text, 'UTF8'));
    select * into v_prior from bil_diary_events_private.operations
    where owner_id = v_owner and scope = p_scope and consent_epoch = p_epoch and operation_id = v_operation_id;
    v_replayed := found;
    if v_replayed then
      if v_prior.request_digest <> v_digest then
        raise exception 'diary_event_idempotency_conflict' using errcode = '22023';
      end if;
      v_disposition := v_prior.disposition;
      v_revision := v_prior.record_revision;
      v_sequence := v_prior.change_sequence;
    else
      if v_grant.operation_count >= 50000 then
        raise exception 'diary_event_scope_limit' using errcode = '54000';
      end if;
      select * into v_event from bil_diary_events_private.event_records
      where owner_id = v_owner and scope = p_scope and consent_epoch = p_epoch and record_key = v_key;
      v_revision := coalesce(v_event.record_revision, 0);
      v_sequence := coalesce(v_event.change_sequence, 0);
      if v_event.tombstone then
        v_disposition := 'tombstoned';
      elsif v_expected <> v_revision then
        v_disposition := 'conflict';
      else
        if v_revision = 0 then
          if v_grant.record_count >= 10000 then
            raise exception 'diary_event_scope_limit' using errcode = '54000';
          end if;
          v_grant.record_count := v_grant.record_count + 1;
        end if;
        v_grant.next_change_sequence := v_grant.next_change_sequence + 1;
        v_sequence := v_grant.next_change_sequence;
        v_revision := v_revision + 1;
        v_disposition := 'applied';
        insert into bil_diary_events_private.event_records (
          owner_id, scope, consent_epoch, record_key, record_revision, change_sequence, tombstone, sealed
        ) values (
          v_owner, p_scope, p_epoch, v_key, v_revision, v_sequence, v_delete,
          case when v_delete then null else v_op->'sealed' end
        ) on conflict (owner_id, scope, consent_epoch, record_key) do update set
          record_revision = excluded.record_revision, change_sequence = excluded.change_sequence,
          tombstone = excluded.tombstone, sealed = excluded.sealed, committed_at = pg_catalog.now();
      end if;
      insert into bil_diary_events_private.operations (
        owner_id, scope, consent_epoch, operation_id, request_digest, disposition, record_revision, change_sequence
      ) values (v_owner, p_scope, p_epoch, v_operation_id, v_digest, v_disposition, v_revision, v_sequence);
      v_grant.operation_count := v_grant.operation_count + 1;
    end if;

    v_receipts := v_receipts || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'operation_id', v_operation_id, 'record_key', pg_catalog.encode(v_key, 'hex'),
      'disposition', v_disposition, 'record_revision', v_revision,
      'change_sequence', v_sequence, 'replayed', v_replayed
    ));
  end loop;

  update bil_diary_events_private.grants
  set next_change_sequence = v_grant.next_change_sequence,
      record_count = v_grant.record_count, operation_count = v_grant.operation_count
  where owner_id = v_owner and scope = p_scope and operation_count <> v_grant.operation_count;

  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'record_key', pg_catalog.encode(rows.record_key, 'hex'), 'record_revision', rows.record_revision,
    'change_sequence', rows.change_sequence, 'tombstone', rows.tombstone, 'sealed', rows.sealed
  ) order by rows.change_sequence), '[]'::jsonb), coalesce(pg_catalog.max(rows.change_sequence), p_cursor)
  into v_records, v_next
  from (
    select record_key, record_revision, change_sequence, tombstone, sealed
    from bil_diary_events_private.event_records
    where owner_id = v_owner and scope = p_scope and consent_epoch = p_epoch and change_sequence > p_cursor
    order by change_sequence limit p_limit
  ) rows;
  v_has_more := exists (
    select 1 from bil_diary_events_private.event_records
    where owner_id = v_owner and scope = p_scope and consent_epoch = p_epoch and change_sequence > v_next
  );
  return pg_catalog.jsonb_build_object(
    'protocol_version', 1, 'scope', p_scope, 'consent_epoch', p_epoch,
    'receipts', v_receipts, 'records', v_records, 'next_cursor', v_next, 'has_more', v_has_more
  );
end;
$$;

-- Legacy Progress Backup writes remain untouched. A revoked or replaced
-- legacy receipt denies new traffic immediately, even before this cleanup.
create function bil_diary_events_private.purge_stale_water(p_limit int default 50)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_candidate uuid;
  v_grant bil_diary_events_private.grants;
  v_retired integer := 0;
begin
  if p_limit is null or p_limit not between 1 and 100 then
    raise exception 'invalid_diary_event_cleanup_limit' using errcode = '22023';
  end if;
  for v_candidate in
    select g.owner_id from bil_diary_events_private.grants g
    where g.scope = 'water_evidence' and g.consent_epoch is not null
      and g.water_progress_granted_at is distinct from (
        select case when c.granted and c.policy_version = '1' then c.recorded_at end
        from public.bil_consent_receipts c where c.user_id = g.owner_id and c.purpose = 'cloud_sync'
        order by c.recorded_at desc, c.granted asc, c.policy_version desc limit 1
      )
    order by g.owner_id limit p_limit
  loop
    if not pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended(
      'bil.diary-events.v1.' || v_candidate::text || '.water_evidence', 0
    )) then continue; end if;
    select * into v_grant from bil_diary_events_private.grants
    where owner_id = v_candidate and scope = 'water_evidence';
    if v_grant.consent_epoch is not null and v_grant.water_progress_granted_at is distinct from
      bil_diary_events_private.water_progress_stamp(v_candidate) then
      perform bil_diary_events_private.retire_epoch(v_grant);
      v_retired := v_retired + 1;
    end if;
  end loop;
  return v_retired;
end;
$$;

revoke all on all functions in schema bil_diary_events_private from public, anon, authenticated, service_role;
revoke all on function public.bil_diary_event_state_v1(text),
  public.bil_set_diary_event_consent_v1(text,boolean,smallint,bigint),
  public.bil_diary_event_scope_key_v1(text,uuid),
  public.bil_diary_event_exchange_v1(text,uuid,uuid,bigint,jsonb,integer)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_diary_event_state_v1(text),
  public.bil_set_diary_event_consent_v1(text,boolean,smallint,bigint),
  public.bil_diary_event_scope_key_v1(text,uuid),
  public.bil_diary_event_exchange_v1(text,uuid,uuid,bigint,jsonb,integer)
  to authenticated;

-- On installations without pg_cron, a trusted maintenance scheduler can
-- invoke the same bounded cleanup. Read state also retires stale water epochs.
do $$
begin
  if pg_catalog.to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('bil_diary_events_stale_water_v1', '25 * * * *',
                          'select bil_diary_events_private.purge_stale_water(100)');
  end if;
end;
$$;

commit;
