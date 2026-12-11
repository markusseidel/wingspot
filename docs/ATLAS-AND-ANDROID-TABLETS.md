# Plan: atlas extras and Android tablets

Status: planned, nothing built. Follows [the iPad plan](IPAD-PLAN.md), where phases 0 to 4 are built.

Rule for everything here: **iOS and Android get the same functionality and the same look.** A feature is done when both
apps have it. The rules live in `contracts/test-vectors/` and both apps pass the same vectors.

## Where we are

- iPad: the Flight atlas (globe, route list, year filter, totals, real routes, selection) is built.
- Android: no atlas yet and no tablet layout. The map is Google Maps (flat, no globe).
- The atlas extras need the atlas, so **Android gets its atlas first**; then each extra lands on both apps together.

## Order

1. **T1, atlas rules on Android.** The route list, year filter and totals in `core` (Kotlin), from
   `contracts/test-vectors/flight-atlas.json`. Tests only, no screen.
2. **T2, Android tablet layout.** Navigation rail from 600 dp, wide screens use the width with the same readable widths as
   the iPad (700, 1040), list and detail from 840 dp where it helps. Decided by window size class, never by device type.
3. **T3, the atlas screen on Android.** Same panel as the iPad: year filter, totals, route list sorted by how often
   flown, tap a route or a row to highlight it and list its flights, tap a flight to open it. Solid line for a stored
   route, dashed for the shortest way. Same note about backup and restore.
4. **E1, share the atlas as a picture** (both apps in one step).
5. **E2, replay by year** (both apps in one step).
6. **E3, friends' routes** only if the owner wants it (see below).
7. **Release.** Play Store tablet screenshots (7 and 10 inch), beta notes, one build per platform.

## E1: share the atlas as a picture

- A share button in the atlas. The picture has a fixed size (like the flight share card), the routes of the chosen year or
  of all time, and the totals: flights, distance, airports, countries.
- Default: the picture shows only the **shortest-way lines**, never real tracks. Imported tracks can come from a flight
  tracker, and a picture is public once it is shared (see the note in #422).
- Only the user's own flights.

## E2: replay by year

- A play button. The routes appear year by year, oldest first, and stay; the year and the totals count up. About one second
  per year, then it stops on all time.
- With "Reduce Motion" there is no animation: the button steps one year at a time.
- Rules from `flight-atlas.json`: which flights belong to a year, and the running totals per year. Both apps use them.

## E3: friends' routes (needs the owner's decision)

- Real tracks never leave the device, so friends' routes can only be shortest-way lines between the airports of check-ins
  that the friend shared with you in the feed.
- Default: **not built.** If wanted: a switch per friend in the atlas, off by default, never real tracks.

## Open decisions

- **The Android map.** Google Maps has no globe and a flat map shows half the world at most (#436). Options: (a) flat
  Google map with the same panel, the only difference is the projection; (b) a globe with a map library such as MapLibre,
  which adds a dependency and a tile source with its own key and terms. Default: (a).
- Friends' routes: build or not. Default: not.
