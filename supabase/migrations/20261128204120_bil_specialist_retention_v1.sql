-- Remove sensitive snapshots, proposals, and the associated request digest
-- after access ends. The retained request ID prevents an old retry reopening it.
begin;

alter table bil_specialist_private.grants
  alter column request_sha256 drop not null,
  add column contents_purged_at timestamptz,
  add constraint specialist_grant_contents_digest_state
  check ((contents_purged_at is null) = (request_sha256 is not null));

alter table bil_specialist_private.daily_snapshot
  add constraint specialist_snapshot_metrics_allowlisted
  check (bil_specialist_private.valid_metrics(scope, metrics) is true);
create index specialist_grants_purge_deadline_idx on bil_specialist_private.grants (
  (least(revoked_at, case
    when accepted_at is null then invite_expires_at
    else access_expires_at
  end)), id
) where contents_purged_at is null;

create function bil_specialist_private.purge_expired_contents(p_batch_size integer default 64)
returns integer
language plpgsql security invoker set search_path = ''
as $$
declare
  checked_at timestamptz := pg_catalog.clock_timestamp();
  expired_ids uuid[];
begin
  if p_batch_size is null or p_batch_size < 1 or p_batch_size > 128 then
    raise exception 'invalid specialist purge batch' using errcode = '22023';
  end if;

  select pg_catalog.array_agg(expired.id)
  into expired_ids
  from (
    select g.id
    from bil_specialist_private.grants g
    where g.contents_purged_at is null
      and least(g.revoked_at, case
        when g.accepted_at is null then g.invite_expires_at
        else g.access_expires_at
      end) <= checked_at
    order by least(g.revoked_at, case
      when g.accepted_at is null then g.invite_expires_at
      else g.access_expires_at
    end), g.id
    limit p_batch_size
    for update skip locked
  ) expired;

  if expired_ids is null then
    return 0;
  end if;

  delete from bil_specialist_private.daily_snapshot d where d.grant_id = any(expired_ids);
  delete from bil_specialist_private.proposals p where p.grant_id = any(expired_ids);
  update bil_specialist_private.grants g
     set contents_purged_at = checked_at, request_sha256 = null
     where g.id = any(expired_ids);

  return pg_catalog.cardinality(expired_ids);
end;
$$;

revoke all on function bil_specialist_private.purge_expired_contents(integer)
  from public, anon, authenticated, service_role;

create or replace function bil_specialist_private.revoke_grant(p_grant_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  actor_id uuid := bil_specialist_private.actor();
begin
  update bil_specialist_private.grants g
     set revoked_at = coalesce(g.revoked_at, pg_catalog.clock_timestamp()),
         contents_purged_at = coalesce(g.contents_purged_at, pg_catalog.clock_timestamp()),
         request_sha256 = null
   where g.id = p_grant_id and g.owner_id = actor_id;
  if not found then
    raise exception 'specialist share unavailable' using errcode = '42501';
  end if;

  delete from bil_specialist_private.daily_snapshot d where d.grant_id = p_grant_id;
  delete from bil_specialist_private.proposals p where p.grant_id = p_grant_id;
end;
$$;

commit;
