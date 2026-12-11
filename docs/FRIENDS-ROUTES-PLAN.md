# Friends' routes in the Flight atlas (E3)

Status: built on both apps. The migration `20261211100000_friend_flights.sql` is deployed after the merge.
Part of [the atlas plan](ATLAS-AND-ANDROID-TABLETS.md).

## What it is

In the atlas the person can switch on someone they follow. Then that person's flown routes appear on the map as thin
shortest-way lines, in a second colour, next to their own. Both apps, the same way.

## Rules

- **Off by default**, per person. The switches are kept on the device only.
- **Only shortest-way lines.** Real tracks never leave the device, so a friend's real route can never show.
- **Only what the viewer may see.** The server decides, with the same rule as the feed and Compare
  (`private.can_view_profile_content` and `private.can_view_checkin`). A private check-in never reaches the app, so it
  cannot show up in a line, a count or a year.
- **Their routes are never added to your totals**, your route list or your picture (E1). The totals stay yours.
- The year filter and the replay (E2) apply to their lines too.
- A short note under the switches: "Only the flights this person shares with you."

## Why the feed is not enough

The feed holds a few recent check-ins, and an airport id only comes with a single check-in. A map built from it would be
incomplete and change while scrolling. So the server gets one small function.

## Server

One new function, `public.get_friend_flights(p_target uuid)`, in a new migration:

- Returns `occurred_at, origin_id, destination_id` of the flown check-ins of `p_target` that the caller may see
  (`kind = 'flown'`, both airports known, `private.can_view_checkin(id)`), newest first, at most 2000 rows.
- Returns nothing when `private.can_view_profile_content(p_target)` is false, when the target is the caller, or when the
  caller is not signed in. No error text that tells the cases apart.
- `security definer`, `set search_path = ''`, execute for `authenticated` only, like `compare_with`.
- A test in `backend/api-tests`: own id, a stranger, a private person, a friend with one private and one shared flight
  (only the shared one comes back).

Old app versions do not call it, so no minimum version change is needed.

## Apps

- Core: no new rule. The rows are turned into flights without codes and go through `FlightAtlas`, so the year, the replay
  and the grouping (both directions together) are the same as for your own flights.
- Atlas panel: a section "People" under the totals with the people the person follows, a switch each. Switching on loads
  the flights once and keeps them while the atlas is open. A failed load turns the switch back off and says so.
- Map: their lines are thinner, dashed, in blue; the person's own are unchanged. Tapping a friend's line selects
  nothing.
- No picture, no sharing, no push for this feature.

## Steps

1. Migration, test and a dry run on the Supabase branch. **Deploy only after the owner says yes.**
2. Core rule and test vectors on both apps.
3. iPad and Android atlas, in one step.
4. Docs: a line in the privacy text that followers' shared flights can be drawn as shortest-way lines for the people who
   may see them (nothing new is shared).

## Not in this feature

Real tracks of friends, friends in the shared picture, and a "all friends" map.
