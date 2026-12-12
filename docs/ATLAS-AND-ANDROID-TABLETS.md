# Plan: atlas extras and Android tablets

Status: T1 to T3 are built, the rest is planned. Follows [the iPad plan](IPAD-PLAN.md), where phases 0 to 4 are built.

Rule for everything here: **iOS and Android get the same functionality and the same look.** A feature is done when both
apps have it. The rules live in `contracts/test-vectors/` and both apps pass the same vectors.

## Where we are

- iPad: the Flight atlas (globe, route list, year filter, totals, real routes, selection) is built.
- Android: no atlas yet and no tablet layout. The map is Google Maps (flat, no globe).
- The atlas extras need the atlas, so **Android gets its atlas first**; then each extra lands on both apps together.

## Order

1. **T1, atlas rules on Android (built).** The route list, year filter and totals in `core` (Kotlin), from
   `contracts/test-vectors/flight-atlas.json`. Tests only, no screen.
2. **T2, Android tablet layout (built).** Navigation rail from 600 dp, the same readable widths as the iPad (700, 1040 for
   badges, the whole width for Explore and the maps), badges in columns. Decided by the window width, never by device
   type. List and detail side by side (Feed and Explore, from 840 dp wide) came later, on both apps.
3. **T3, the atlas screen on Android (built).** Same panel as the iPad: year filter, totals, route list sorted by how often
   flown, tap a route or a row to highlight it and list its flights, tap a flight to open it. Solid line for a stored
   route, dashed for the shortest way. Same note about backup and restore.
4. **E1, share the atlas as a picture (built)** (both apps in one step).
5. **E2, replay by year (built)** (both apps in one step).
6. **E3, friends' routes (built)**, see [the plan](FRIENDS-ROUTES-PLAN.md).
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

## Decided by the owner (2026-12-11)

- The Android atlas starts as a **flat Google map** with the same panel. The only difference to the iPad is the projection.
- An **Android globe** is planned as a later step (below), so the two apps can look the same.

## Later: the Android globe (G1 to G3)

The full plan is in `ANDROID-GLOBE-PLAN.md`. The sketch below is kept for context.

Google Maps has no globe, so this needs another map library. Nothing here is decided until G1 is done.

- **G1, a spike (about half a day), no product code.** A throwaway screen, as phase 0 was on iOS. Answer four things:
  1. Does MapLibre Native for Android draw a globe today? Its globe support was still new on mobile when this was written,
     so check the current release, not the docs of an older one.
  2. Is there a satellite style with place names, like the iPad's, and who provides the tiles?
  3. What does it cost for a small app, and what are the terms (key, attribution, caching, limits)?
  4. Are geodesic lines, dashed lines, circles on the surface and the date line drawn correctly?
  Other options to compare if MapLibre fails: Mapbox's Android SDK (globe, paid above a free tier) or a web globe in a
  `WebView` (works everywhere, but a second map engine to keep).
- **G2, if G1 says yes:** the atlas map moves to the globe on Android. The panel, the rules and the tests do not change,
  because they never depended on the map. Flat Google stays for every other map in the app.
- **G3, if G1 says no:** the atlas stays flat on Android, and the plan says so. Then the iPad globe and the Android flat map
  are a known and accepted difference.

## Open decisions

- Friends' routes: build or not. Default: not.
