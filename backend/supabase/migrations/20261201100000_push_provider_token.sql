-- Push: keep the token that signs in to Apple's push service, so every run of the send-push function uses the same one
-- (issue #435). Apple answered 429 TooManyProviderTokenUpdates when three runs in a row had signed a new token each:
-- every run starts on a fresh instance and the signature is different every time.
--
-- A token is kept for 30 minutes. Apple wants no new token within 20 minutes and refuses one whose issue time is more
-- than 60 minutes old; the issue time is rounded down to 20 minutes, so a token is at most 20 + 30 = 50 minutes old.
-- The function falls back to signing a new one if these calls fail, which is how it worked before.

create table private.apns_provider_token (
  only_row boolean primary key default true check (only_row),
  token text not null,
  saved_at timestamptz not null default now()
);
alter table private.apns_provider_token enable row level security;

-- For the function only (service role): the saved token, or null when there is none or it is older than max_age_seconds.
create function public.get_apns_provider_token(max_age_seconds integer default 1800) returns text
language sql stable security definer set search_path = '' as $$
  select t.token from private.apns_provider_token t where t.saved_at > now() - make_interval(secs => max_age_seconds);
$$;
revoke execute on function public.get_apns_provider_token(integer) from public, anon, authenticated;
grant execute on function public.get_apns_provider_token(integer) to service_role;

-- For the function only: keeps a token that was just signed.
create function public.save_apns_provider_token(new_token text) returns void
language sql volatile security definer set search_path = '' as $$
  insert into private.apns_provider_token (token, saved_at) values (new_token, now())
  on conflict (only_row) do update set token = excluded.token, saved_at = excluded.saved_at;
$$;
revoke execute on function public.save_apns_provider_token(text) from public, anon, authenticated;
grant execute on function public.save_apns_provider_token(text) to service_role;
