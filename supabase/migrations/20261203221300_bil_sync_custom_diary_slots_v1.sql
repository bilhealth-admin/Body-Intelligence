-- Custom diary slots use a dedicated encrypted namespace and independent cursor.
-- Existing cloud V1, V2, and nutrition sidecar readers never see these records.
create table private.bil_custom_diary_slot_records_v1 (
  owner_id uuid not null references auth.users(id) on delete cascade,
  record_kind text not null,
  record_id text not null check (record_id ~ '^[0-9a-f]{64}$'),
  server_revision bigint not null check (server_revision > 0),
  change_sequence bigint not null check (change_sequence > 0),
  mutation text not null,
  payload jsonb not null check (jsonb_typeof(payload) = 'object'),
  updated_at timestamptz not null,
  key_version integer not null check (key_version > 0),
  device_id text not null check (length(device_id) between 8 and 200),
  primary key (owner_id, record_kind, record_id),
  check (
    (record_kind = 'slot_layout' and mutation = 'set')
    or (record_kind = 'slot_meal' and mutation in ('set','clear'))
  )
);

create unique index bil_custom_diary_slot_pull_v1
  on private.bil_custom_diary_slot_records_v1 (owner_id, change_sequence);

create table private.bil_custom_diary_slot_operations_v1 (
  owner_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  request_sha256 text not null check (length(request_sha256) = 64),
  receipt jsonb not null,
  recorded_at timestamptz not null,
  primary key (owner_id, operation_id)
);

alter table private.bil_custom_diary_slot_records_v1 enable row level security;
alter table private.bil_custom_diary_slot_operations_v1 enable row level security;

create policy bil_custom_diary_slot_record_owner_v1
  on private.bil_custom_diary_slot_records_v1 for select to authenticated
  using (owner_id = (select auth.uid()));
create policy bil_custom_diary_slot_operation_owner_v1
  on private.bil_custom_diary_slot_operations_v1 for select to authenticated
  using (owner_id = (select auth.uid()));

revoke all on private.bil_custom_diary_slot_records_v1,
  private.bil_custom_diary_slot_operations_v1
  from public, anon, authenticated, service_role;

-- Authenticated capability discovery takes no device ID and reads no rows.
-- Exchange requires the existing cloud-sync and nutrition consents and device
-- registry. No table grant can bypass their checks.
create function private.bil_sync_custom_diary_slots_impl_v1(
  p_device_id text,
  p_cursor bigint,
  p_operations jsonb,
  p_limit integer,
  p_key_id text
) returns jsonb language plpgsql security definer
set search_path = pg_catalog as $$
declare
  v_owner uuid := auth.uid();
  v_operation jsonb;
  v_operation_id uuid;
  v_kind text;
  v_id text;
  v_mutation text;
  v_payload jsonb;
  v_expected bigint;
  v_revision bigint;
  v_hash text;
  v_current private.bil_custom_diary_slot_records_v1;
  v_prior private.bil_custom_diary_slot_operations_v1;
  v_receipt jsonb;
  v_receipts jsonb := '[]'::jsonb;
  v_records jsonb;
  v_cursor bigint;
  v_write_sequence bigint;
  v_more boolean;
  v_key_version integer;
  v_key_fingerprint text;
  v_vault_key text;
  v_key_bytes bytea;
begin
  if v_owner is null or auth.jwt()->>'is_anonymous' = 'true' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_cursor is null or p_cursor < 0 or p_limit is null
    or p_limit not between 1 and 100
    or jsonb_typeof(p_operations) is distinct from 'array' then
    raise exception 'invalid_custom_diary_slot_batch' using errcode = '22023';
  end if;
  if jsonb_array_length(p_operations) > 100 or octet_length(p_operations::text) > 4194304 then
    raise exception 'invalid_custom_diary_slot_batch' using errcode = '22023';
  end if;
  if p_device_id is null then
    if p_cursor <> 0 or p_operations <> '[]'::jsonb or p_key_id is not null then
      raise exception 'invalid_device_id' using errcode = '22023';
    end if;
    return jsonb_build_object(
      'protocol_version', 1, 'scope', 'nutrition',
      'consent_policy_version', '1',
      'record_kinds', jsonb_build_array('slot_layout','slot_meal'),
      'max_batch_size', 100, 'max_batch_bytes', 4194304, 'max_page_size', 100,
      'max_record_bytes', 65536
    );
  end if;
  if length(p_device_id) not between 8 and 200 or p_device_id <> btrim(p_device_id) then
    raise exception 'invalid_device_id' using errcode = '22023';
  end if;

  if p_key_id is null or p_key_id !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_custom_diary_slot_key_id' using errcode = '22023';
  end if;

  -- Serialize with the existing writers for both consent receipts, base V2
  -- rows and device revocation. There is no new grant or opt-in on upgrade.
  perform pg_advisory_xact_lock(hashtextextended('bil.sync.' || v_owner::text, 0));
  if not private.bil_cloud_restore_base_consent_v2(v_owner) then
    raise exception 'cloud_sync_consent_required' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.bil_cloud_restore_consents_v2
    where owner_id = v_owner and scope = 'nutrition' and granted and policy_version = '1'
  ) then
    raise exception 'cloud_restore_scope_consent_required' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.bil_cloud_devices
    where owner_id = v_owner and device_id = p_device_id and revoked_at is not null
  ) then
    raise exception 'device_revoked' using errcode = '42501';
  end if;
  insert into public.bil_cloud_devices (owner_id, device_id, last_seen_at)
    values (v_owner, p_device_id, clock_timestamp())
    on conflict (owner_id, device_id) do update set last_seen_at = excluded.last_seen_at;
  perform 1 from public.bil_cloud_devices
    where owner_id = v_owner and device_id = p_device_id for share;
  -- A direct authorized registry edit may have committed while waiting.
  if exists (
    select 1 from public.bil_cloud_devices
    where owner_id = v_owner and device_id = p_device_id and revoked_at is not null
  ) then
    raise exception 'device_revoked' using errcode = '42501';
  end if;

  -- Use the existing account Vault key and revision. The raw key is never
  -- returned, journaled, or created here. The row lock orders key ref updates.
  perform pg_advisory_xact_lock(hashtextextended(v_owner::text, 0));
  select key_ref.key_version, secret.decrypted_secret
    into v_key_version, v_vault_key
  from public.bil_cloud_key_refs key_ref
  join vault.decrypted_secrets secret on secret.id = key_ref.vault_secret_id
  where key_ref.owner_id = v_owner
  for share of key_ref;
  if v_key_version is null or v_vault_key is null then
    raise exception 'cloud_key_unavailable' using errcode = '42501';
  end if;
  begin
    v_key_bytes := decode(v_vault_key, 'base64');
  exception when invalid_parameter_value or data_exception then
    raise exception 'cloud_key_unavailable' using errcode = '42501';
  end;
  if octet_length(v_key_bytes) <> 32 then
    raise exception 'cloud_key_unavailable' using errcode = '42501';
  end if;
  v_key_fingerprint := encode(sha256(v_key_bytes), 'hex');
  if p_key_id <> v_key_fingerprint then
    raise exception 'cloud_key_revision_mismatch' using errcode = '42501';
  end if;

  for v_operation in select value from jsonb_array_elements(p_operations) loop
    if jsonb_typeof(v_operation) is distinct from 'object'
      or v_operation - array['operation_id','record_kind','record_id','expected_revision','mutation','payload'] <> '{}'::jsonb then
      raise exception 'invalid_custom_diary_slot_operation' using errcode = '22023';
    end if;
    v_kind := v_operation->>'record_kind';
    v_id := v_operation->>'record_id';
    v_mutation := v_operation->>'mutation';
    v_payload := v_operation->'payload';
    if jsonb_typeof(v_operation->'operation_id') is distinct from 'string'
      or (v_operation->>'operation_id') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      or jsonb_typeof(v_operation->'record_kind') is distinct from 'string'
      or v_kind not in ('slot_layout','slot_meal')
      or jsonb_typeof(v_operation->'mutation') is distinct from 'string'
      or not (
        (v_kind = 'slot_layout' and v_mutation = 'set')
        or (v_kind = 'slot_meal' and v_mutation in ('set','clear'))
      )
      or jsonb_typeof(v_operation->'record_id') is distinct from 'string'
      or v_id !~ '^[0-9a-f]{64}$'
      or jsonb_typeof(v_operation->'expected_revision') is distinct from 'number'
      or (v_operation->>'expected_revision') !~ '^[0-9]{1,18}$'
      or jsonb_typeof(v_payload) is distinct from 'object' then
      raise exception 'invalid_custom_diary_slot_operation' using errcode = '22023';
    end if;
    if octet_length(v_payload::text) > 65536
      or v_payload - array['_bil_cipher_v','alg','key_id','nonce','ciphertext'] <> '{}'::jsonb
      or (v_payload->'_bil_cipher_v') is distinct from '1'::jsonb
      or (v_payload->>'alg') is distinct from 'A256GCM'
      or jsonb_typeof(v_payload->'key_id') is distinct from 'string'
      or (v_payload->>'key_id') is distinct from v_key_fingerprint
      or jsonb_typeof(v_payload->'nonce') is distinct from 'string'
      or (v_payload->>'nonce') !~ '^[A-Za-z0-9_-]{16}$'
      or jsonb_typeof(v_payload->'ciphertext') is distinct from 'string'
      or (v_payload->>'ciphertext') !~ '^[A-Za-z0-9_-]{23,}={0,2}$' then
      raise exception 'invalid_custom_diary_slot_ciphertext' using errcode = '22023';
    end if;

    v_operation_id := (v_operation->>'operation_id')::uuid;
    v_expected := (v_operation->>'expected_revision')::bigint;
    v_hash := encode(sha256(convert_to(
      jsonb_build_object('device', p_device_id, 'key_version', v_key_version,
         'operation', v_operation)::text, 'UTF8'
    )), 'hex');
    select * into v_prior from private.bil_custom_diary_slot_operations_v1
      where owner_id = v_owner and operation_id = v_operation_id;
    if found then
      if v_prior.request_sha256 <> v_hash then
        raise exception 'custom_diary_slot_idempotency_conflict' using errcode = '22023';
      end if;
      v_receipts := v_receipts || jsonb_build_array(v_prior.receipt || jsonb_build_object('replayed', true));
      continue;
    end if;

    select * into v_current from private.bil_custom_diary_slot_records_v1
      where owner_id = v_owner and record_kind = v_kind and record_id = v_id
        and key_version = v_key_version and payload->>'key_id' = v_key_fingerprint;
    v_revision := coalesce(v_current.server_revision, 0);
    if v_expected <> v_revision then
      v_receipt := jsonb_build_object(
        'operation_id', v_operation_id, 'outcome', 'conflict',
        'server_revision', v_revision, 'replayed', false,
        'current_record', case when v_revision = 0 then null else to_jsonb(v_current) - 'device_id' - 'key_version' end
      );
    else
      -- The owner lock serializes writes. The current max never regresses
      -- because clear replaces a row and account deletion removes all rows.
      if v_write_sequence is null then
        select coalesce(max(change_sequence), 0) into v_write_sequence
        from private.bil_custom_diary_slot_records_v1 where owner_id = v_owner;
      end if;
      v_write_sequence := v_write_sequence + 1;
      v_revision := v_revision + 1;
      insert into private.bil_custom_diary_slot_records_v1 (
        owner_id, record_kind, record_id, server_revision, change_sequence,
        mutation, payload, updated_at, device_id, key_version
      ) values (
        v_owner, v_kind, v_id, v_revision,
        v_write_sequence, v_mutation, v_payload, clock_timestamp(), p_device_id, v_key_version
      ) on conflict (owner_id, record_kind, record_id) do update set
        server_revision = excluded.server_revision,
        change_sequence = excluded.change_sequence,
        mutation = excluded.mutation,
        payload = excluded.payload,
        updated_at = excluded.updated_at,
        device_id = excluded.device_id,
        key_version = excluded.key_version;
      v_receipt := jsonb_build_object(
        'operation_id', v_operation_id, 'outcome', 'accepted',
        'server_revision', v_revision, 'replayed', false
      );
    end if;
    insert into private.bil_custom_diary_slot_operations_v1 values (
      v_owner, v_operation_id, v_hash, v_receipt, clock_timestamp()
    );
    v_receipts := v_receipts || jsonb_build_array(v_receipt);
  end loop;

  with page as (
    select * from private.bil_custom_diary_slot_records_v1
    where owner_id = v_owner and key_version = v_key_version
      and payload->>'key_id' = v_key_fingerprint and change_sequence > p_cursor
    order by change_sequence
    limit p_limit
  )
  select coalesce(jsonb_agg(to_jsonb(page) - 'device_id' - 'key_version' order by change_sequence), '[]'::jsonb),
    coalesce(max(change_sequence), p_cursor) into v_records, v_cursor from page;
  select exists (
    select 1 from private.bil_custom_diary_slot_records_v1
    where owner_id = v_owner and key_version = v_key_version
      and payload->>'key_id' = v_key_fingerprint and change_sequence > v_cursor
  ) into v_more;
  return jsonb_build_object(
    'protocol_version', 1, 'scope', 'nutrition', 'key_version', v_key_version,
    'receipts', v_receipts,
    'records', v_records, 'cursor', v_cursor, 'has_more', v_more
  );
end $$;

revoke all on function private.bil_sync_custom_diary_slots_impl_v1(text,bigint,jsonb,integer,text)
  from public, anon, authenticated, service_role;
grant execute on function private.bil_sync_custom_diary_slots_impl_v1(text,bigint,jsonb,integer,text)
  to authenticated;

-- PostgREST exposes the public invoker only. The private implementation
-- independently checks the same session even when invoked by an SQL grantee.
-- The definition-time bound SQL body calls the implementation without granting
-- callers USAGE on the private schema.
create function public.bil_sync_custom_diary_slots_v1(
  p_device_id text default null,
  p_cursor bigint default 0,
  p_operations jsonb default '[]'::jsonb,
  p_limit integer default 100,
  p_key_id text default null
) returns jsonb language sql security invoker
set search_path = pg_catalog
begin atomic
  select private.bil_sync_custom_diary_slots_impl_v1(
    p_device_id, p_cursor, p_operations, p_limit, p_key_id
  );
end;

revoke all on function public.bil_sync_custom_diary_slots_v1(text,bigint,jsonb,integer,text)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_sync_custom_diary_slots_v1(text,bigint,jsonb,integer,text)
  to authenticated;
