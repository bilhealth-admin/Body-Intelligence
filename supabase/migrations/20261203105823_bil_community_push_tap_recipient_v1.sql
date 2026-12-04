-- Source only. Resolves an already-delivered private Community notification.
-- Neither the outbox, provider token nor delivery history is exposed.
begin;

create function private.bil_resolve_my_community_push_tap_v1(
  p_outbox_id uuid,
  p_device_token_fingerprint text
)
returns text
language sql
stable
strict
security definer
set search_path = ''
as $$
  with request as (
    select auth.uid() as owner,
           pg_catalog.statement_timestamp() as observed_at,
           '[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}' as content_id
    where pg_catalog.octet_length(p_device_token_fingerprint) = 64
      and p_device_token_fingerprint ~ '^[0-9a-f]{64}$'
      and (auth.jwt() ->> 'is_anonymous') is distinct from 'true'
  )
  select outbox.deep_link
  from request
  join public.bil_push_outbox as outbox
    on outbox.id = p_outbox_id and outbox.recipient_id = request.owner
  join public.bil_push_device_tokens as device
    on device.user_id = request.owner
   and device.token_fingerprint = p_device_token_fingerprint
   and device.enabled
  join public.bil_push_delivery_attempts as delivery
    on delivery.outbox_id = outbox.id and delivery.device_token_id = device.id
  where outbox.category in ('community', 'friend_request', 'message')
    -- Match the producer's 72-hour delivery window rather than extending it
    -- after a retry. Clocks and all evidence come from the database.
    and outbox.created_at > request.observed_at - interval '72 hours'
    and delivery.delivered_at between outbox.created_at and request.observed_at
    -- A positive delivery for this device remains usable while another
    -- device retries or after partial delivery; retired events stay closed.
    and coalesce(outbox.failure_code, '') not in (
      'stale_before_push_activation', 'stale_delivery_window_expired', 'web_only_destination'
    )
    and (
      outbox.deep_link in (
        'bil://community', 'bil://community/connections',
        'bil://community/messages', 'bil://community/notifications'
      )
      or outbox.deep_link ~ ('^bil://community/(chat|post)/' || request.content_id || '$')
      or outbox.deep_link ~ (
        '^bil://community/content/' || request.content_id ||
        '([?]comment=' || request.content_id || ')?$'
      )
    );
$$;

-- Parse the private function reference at migration time. The public wrapper
-- uses the caller's privileges and needs no new grant on the private schema.
create function public.bil_resolve_my_community_push_tap_v1(
  p_outbox_id uuid,
  p_device_token_fingerprint text
)
returns text
language sql
stable
strict
security invoker
set search_path = ''
return private.bil_resolve_my_community_push_tap_v1(p_outbox_id, p_device_token_fingerprint);

revoke all on function private.bil_resolve_my_community_push_tap_v1(uuid, text),
  public.bil_resolve_my_community_push_tap_v1(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function private.bil_resolve_my_community_push_tap_v1(uuid, text),
  public.bil_resolve_my_community_push_tap_v1(uuid, text)
  to authenticated;

comment on function public.bil_resolve_my_community_push_tap_v1(uuid, text) is
  'Returns only the canonical Community route of a recent delivery to the current recipient on the enabled device whose provider token fingerprint matches.';

commit;
