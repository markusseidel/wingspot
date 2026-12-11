-- Friends' routes in the Flight atlas (docs/FRIENDS-ROUTES-PLAN.md): the flights of one person that the caller may see,
-- only the date and the two airports, so the app can draw shortest-way lines. Nothing else leaves the server, and never
-- a stored route. The caller's own flights are not returned: the atlas has those on the device.
create function public.get_friend_flights(p_target uuid)
returns table (occurred_at timestamptz, origin_id integer, destination_id integer)
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or p_target is null or p_target = auth.uid() then return; end if;
  if not private.can_view_profile_content(p_target) then return; end if;
  return query
    select c.occurred_at, c.origin_id, c.destination_id
    from public.checkins c
    where c.user_id = p_target
      and c.kind = 'flown'
      and c.origin_id is not null and c.destination_id is not null and c.origin_id <> c.destination_id
      and private.can_view_checkin(c.id)
    order by c.occurred_at desc
    limit 2000;
end;
$$;
revoke execute on function public.get_friend_flights(uuid) from public, anon;
grant execute on function public.get_friend_flights(uuid) to authenticated;
