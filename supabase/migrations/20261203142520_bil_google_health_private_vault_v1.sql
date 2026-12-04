-- Private server-side custody for Google Health activity-only QA.
-- The deployment provides a dedicated login with membership in this role.
-- Authorization codes, PKCE verifiers and OAuth tokens are never stored in cleartext.
begin;

create schema if not exists bil_google_health_private;
revoke all on schema bil_google_health_private
  from public, anon, authenticated, service_role;

do $$
begin
  if not exists (
    select 1 from pg_catalog.pg_roles where rolname = 'bil_google_health_vault'
  ) then
    create role bil_google_health_vault nologin nobypassrls nocreatedb nocreaterole;
  end if;
end
$$;

create table if not exists bil_google_health_private.vault (
  owner_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null check (char_length(client_id) between 1 and 255),
  kind text not null check (kind in ('grant', 'state')),
  state_hash text not null default '',
  sealed bytea not null check (octet_length(sealed) between 28 and 65536),
  revision uuid not null default gen_random_uuid(),
  expires_at timestamptz,
  primary key (owner_id, client_id, kind, state_hash),
  constraint bil_google_health_vault_state_check check (
    (kind = 'grant' and state_hash = '' and expires_at is null)
    or
    (kind = 'state' and state_hash ~ '^[A-Za-z0-9_-]{43}$' and expires_at is not null)
  )
);

alter table bil_google_health_private.vault enable row level security;
alter table bil_google_health_private.vault force row level security;
revoke all on table bil_google_health_private.vault
  from public, anon, authenticated, service_role;
grant usage on schema bil_google_health_private to bil_google_health_vault;
grant select, insert, delete on table bil_google_health_private.vault
  to bil_google_health_vault;
grant update (sealed, revision) on table bil_google_health_private.vault
  to bil_google_health_vault;

drop policy if exists google_health_verified_owner on bil_google_health_private.vault;
create policy google_health_verified_owner
  on bil_google_health_private.vault
  to bil_google_health_vault
  using (owner_id = nullif(current_setting('bil.google_health_owner', true), '')::uuid)
  with check (owner_id = nullif(current_setting('bil.google_health_owner', true), '')::uuid);

commit;
