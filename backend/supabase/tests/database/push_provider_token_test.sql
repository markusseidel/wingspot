-- Push: the token for Apple's push service is kept and reused (issue #435).
-- Run with: supabase test db --workdir backend
begin;
create extension if not exists pgtap with schema extensions;
select * from no_plan();

delete from private.apns_provider_token;
select is(public.get_apns_provider_token(), null, 'no token saved: nothing is returned');

select public.save_apns_provider_token('first-token');
select is(public.get_apns_provider_token(), 'first-token', 'a saved token comes back');

select public.save_apns_provider_token('second-token');
select is(public.get_apns_provider_token(), 'second-token', 'saving again replaces it');
select is((select count(*)::int from private.apns_provider_token), 1, 'there is only ever one');

update private.apns_provider_token set saved_at = now() - interval '31 minutes';
select is(public.get_apns_provider_token(), null, 'a token older than 30 minutes is not returned');
select is(public.get_apns_provider_token(7200), 'second-token', 'unless a longer age is allowed');

select is(has_function_privilege('authenticated', 'public.get_apns_provider_token(integer)', 'execute'), false, 'signed-in users cannot read it');
select is(has_function_privilege('anon', 'public.save_apns_provider_token(text)', 'execute'), false, 'visitors cannot save one');
select is(has_function_privilege('service_role', 'public.get_apns_provider_token(integer)', 'execute'), true, 'the function can read it');

select * from finish();
rollback;
