begin;

-- Separate opt-in backup of the confirmed diary-day setting. The client must
-- authenticate and validate the decrypted policy schema and owner binding.
-- Database storage accepts only an opaque, bounded AES-256-GCM envelope.
create schema bil_diary_policy_private;
revoke all on schema bil_diary_policy_private from public, anon, authenticated, service_role;
grant usage on schema bil_diary_policy_private to authenticated;

create table bil_diary_policy_private.state (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  consent_revision bigint not null check (consent_revision > 0),
  consent_epoch uuid,
  record_revision bigint not null default 0 check (record_revision >= 0),
  payload jsonb,
  check ((record_revision = 0) = (payload is null)),
  check (consent_epoch is not null or payload is null)
);

create table bil_diary_policy_private.operations (
  owner_id uuid not null references bil_diary_policy_private.state(owner_id) on delete cascade,
  operation_id uuid not null,
  record_revision bigint not null check (record_revision > 0),
  payload_digest bytea not null check (octet_length(payload_digest) = 32),
  primary key (owner_id, operation_id),
  unique (owner_id, record_revision)
);

alter table bil_diary_policy_private.state enable row level security;
alter table bil_diary_policy_private.operations enable row level security;
revoke all on bil_diary_policy_private.state, bil_diary_policy_private.operations
  from public, anon, authenticated, service_role;

create function bil_diary_policy_private.lock_owner()
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  v_owner uuid := auth.uid();
begin
  if v_owner is null
    or (auth.jwt()->>'role') is distinct from 'authenticated'
    or coalesce(auth.jwt()->>'is_anonymous', 'false') <> 'false' then
    raise exception 'diary_policy_authentication_required' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'bil.diary_day_policy.v1.' || v_owner::text, 0
  ));
  return v_owner;
end;
$$;

create function bil_diary_policy_private.read_state()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_policy_private.lock_owner();
  v_row bil_diary_policy_private.state;
begin
  select * into v_row from bil_diary_policy_private.state where owner_id = v_owner;
  return pg_catalog.jsonb_build_object(
    'protocol_version', 1, 'scope', 'diary_day_policy',
    'consent_policy_version', '1', 'granted', v_row.consent_epoch is not null,
    'consent_revision', coalesce(v_row.consent_revision, 0), 'consent_epoch', v_row.consent_epoch,
    'record_revision', coalesce(v_row.record_revision, 0), 'payload', v_row.payload
  );
end;
$$;

create function bil_diary_policy_private.set_consent(
  p_granted boolean, p_policy_version text, p_expected_consent_revision bigint
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_policy_private.lock_owner();
  v_row bil_diary_policy_private.state;
  v_revision bigint;
begin
  if p_granted is null or p_policy_version is distinct from '1'
    or p_expected_consent_revision is null or p_expected_consent_revision < 0 then
    raise exception 'invalid_diary_policy_consent' using errcode = '22023';
  end if;
  select * into v_row from bil_diary_policy_private.state where owner_id = v_owner;
  v_revision := coalesce(v_row.consent_revision, 0);
  if p_expected_consent_revision <> v_revision then
    raise exception 'diary_policy_consent_conflict' using errcode = '40001';
  end if;
  if (v_row.consent_epoch is not null) = p_granted then
    return bil_diary_policy_private.read_state();
  end if;

  -- Revoke clears both encrypted state and replay history in one transaction.
  -- The consent revision fences stale opt-ins even after the record is gone.
  delete from bil_diary_policy_private.operations where owner_id = v_owner;
  insert into bil_diary_policy_private.state (
    owner_id, consent_revision, consent_epoch
  ) values (
    v_owner, v_revision + 1, case when p_granted then pg_catalog.gen_random_uuid() end
  )
  on conflict (owner_id) do update
    set consent_revision = excluded.consent_revision,
        consent_epoch = excluded.consent_epoch,
        record_revision = 0, payload = null;
  return bil_diary_policy_private.read_state();
end;
$$;

create function bil_diary_policy_private.write_policy(
  p_consent_epoch uuid, p_operation_id uuid, p_expected_revision bigint, p_payload jsonb
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := bil_diary_policy_private.lock_owner();
  v_row bil_diary_policy_private.state;
  v_prior bil_diary_policy_private.operations;
  v_digest bytea;
  v_revision bigint;
begin
  select * into v_row from bil_diary_policy_private.state where owner_id = v_owner;
  if v_row.consent_epoch is null or v_row.consent_epoch is distinct from p_consent_epoch then
    raise exception 'diary_policy_consent_required' using errcode = '42501';
  end if;

  if p_operation_id is null or p_expected_revision is null or p_expected_revision < 0
    or pg_catalog.jsonb_typeof(p_payload) is distinct from 'object'
    or pg_catalog.octet_length(p_payload::text) > 1200 then
    raise exception 'invalid_diary_policy_write' using errcode = '22023';
  end if;
  if p_payload - array['_bil_cipher_v', 'alg', 'nonce', 'ciphertext'] <> '{}'::jsonb
    or p_payload->'_bil_cipher_v' is distinct from '1'::jsonb
    or p_payload->'alg' is distinct from '"A256GCM"'::jsonb
    or pg_catalog.jsonb_typeof(p_payload->'nonce') is distinct from 'string'
    or (p_payload->>'nonce') !~ '^[A-Za-z0-9_-]{16}$'
    or pg_catalog.jsonb_typeof(p_payload->'ciphertext') is distinct from 'string'
    or pg_catalog.length(p_payload->>'ciphertext') not between 24 and 1024
    or pg_catalog.mod(pg_catalog.length(p_payload->>'ciphertext'), 4) <> 0
    or (p_payload->>'ciphertext') !~ '^[A-Za-z0-9_-]+={0,2}$' then
    raise exception 'invalid_diary_policy_envelope' using errcode = '22023';
  end if;

  v_digest := pg_catalog.sha256(pg_catalog.convert_to(p_payload::text, 'UTF8'));
  select * into v_prior from bil_diary_policy_private.operations
  where owner_id = v_owner and operation_id = p_operation_id;
  if found then
    if v_prior.payload_digest <> v_digest or v_prior.record_revision - 1 <> p_expected_revision then
      raise exception 'diary_policy_operation_mismatch' using errcode = '22023';
    end if;
    return pg_catalog.jsonb_build_object('record_revision', v_prior.record_revision);
  end if;
  if p_expected_revision <> v_row.record_revision then
    raise exception 'diary_policy_record_conflict' using errcode = '40001';
  end if;
  v_revision := v_row.record_revision + 1;
  update bil_diary_policy_private.state
    set record_revision = v_revision, payload = p_payload where owner_id = v_owner;
  insert into bil_diary_policy_private.operations (owner_id, operation_id, record_revision, payload_digest)
    values (v_owner, p_operation_id, v_revision, v_digest);

  -- Only the latest 64 committed receipts are retained per grant. An older
  -- original request fails its CAS after pruning and cannot repeat its write.
  delete from bil_diary_policy_private.operations
  where owner_id = v_owner and record_revision <= v_revision - 64;
  return pg_catalog.jsonb_build_object('record_revision', v_revision);
end;
$$;

create function public.bil_diary_day_policy_state_v1()
returns jsonb language sql security invoker set search_path = '' as $$
  select bil_diary_policy_private.read_state()
$$;

create function public.bil_record_diary_day_policy_consent_v1(
  p_granted boolean, p_policy_version text, p_expected_consent_revision bigint
)
returns jsonb language sql security invoker set search_path = '' as $$
  select bil_diary_policy_private.set_consent(p_granted, p_policy_version, p_expected_consent_revision)
$$;

create function public.bil_write_diary_day_policy_v1(
  p_consent_epoch uuid, p_operation_id uuid, p_expected_revision bigint, p_payload jsonb
)
returns jsonb language sql security invoker set search_path = '' as $$
  select bil_diary_policy_private.write_policy(p_consent_epoch, p_operation_id, p_expected_revision, p_payload)
$$;

revoke all on all functions in schema bil_diary_policy_private
  from public, anon, authenticated, service_role;
grant execute on function bil_diary_policy_private.read_state(),
  bil_diary_policy_private.set_consent(boolean, text, bigint),
  bil_diary_policy_private.write_policy(uuid, uuid, bigint, jsonb) to authenticated;

revoke all on function public.bil_diary_day_policy_state_v1(),
  public.bil_record_diary_day_policy_consent_v1(boolean, text, bigint),
  public.bil_write_diary_day_policy_v1(uuid, uuid, bigint, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.bil_diary_day_policy_state_v1(),
  public.bil_record_diary_day_policy_consent_v1(boolean, text, bigint),
  public.bil_write_diary_day_policy_v1(uuid, uuid, bigint, jsonb) to authenticated;

commit;
