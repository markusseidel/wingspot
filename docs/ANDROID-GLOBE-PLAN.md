# Android globe plan (G1 to G3)

Status: plan only. Nothing is built or decided. This fills in the short sketch in `ATLAS-AND-ANDROID-TABLETS.md`.

## Why

- The iPad Flight atlas is a globe (`IPAD-PLAN.md`). The Android atlas is a flat Google map.
- Google Maps has no globe. A flat map shows half the world at most, and flights over the Pacific look cut in two.
- Raised arcs ("more 3D", `ATLAS-3D-FEEDBACK.md`, option D) need our own globe. Doing them on one app only would break parity.

## What the map is used for today

Only `FlightAtlasScreen.kt` (about lines 340 to 420) talks to the map. Everything else in the atlas does not care:
the panel, the year filter, the totals, the route list, the rules and their test vectors.

The map code does six things. A new map must do all six:

1. Geodesic lines (real tracks, and the shortest-way lines between airports). We already compute the points ourselves
   (`GreatCircle.points`), so the new map only needs to draw a line through points.
2. Dashed lines (friends' routes).
3. Airport dots that stay round on the surface and grow with the zoom.
4. A moving plane marker with a heading (Fly this route).
5. A camera with zoom, tilt and heading, moved every frame (Fly this route, the 40 degree overview).
6. Routes that cross the date line without a stripe across the map.

Every other map in the app (check-in, discover) stays on Google Maps. Only the atlas moves.

## What we know (searched 2026-12-12, to be checked in G1)

- **MapLibre Native** (open source, no key needed for the library). Its roadmap page still lists Globe View as not
  available for MapLibre Native. Maven Central has Android builds with a `-globe` suffix (2026.10.19 and 2026.11.2).
  We do not know if they are stable, or only experimental. Read their release notes first.
- **Mapbox Maps SDK for Android** has a globe. It is billed per monthly active user. The free amount and the price are on
  their pricing page. We did not find the numbers.
- **A web globe in a `WebView`** (for example MapLibre GL JS, which has a globe) works on any phone, but it is a second map
  engine, and the camera loop of Fly this route would have to cross the WebView boundary every frame.
- Tiles are a separate question from the library. The iPad uses Apple's satellite style with place names. On Android we
  need a satellite source with place names, and its terms and cost.

## G1: a spike (half a day, no product code)

A throwaway screen on a throwaway branch. It is not merged. The result is a short note in this file.

Answer these. Each one is pass or fail, on the Android tablet emulator and one phone emulator:

1. Does the library draw a globe today (stable release, not a nightly)? How big does the APK get (per ABI)?
2. Is there a satellite style with place names? Who provides the tiles? Key, price for a small app, limits,
   attribution, whether we may cache tiles.
3. Do the six things above work? Draw a LAX to FRA line, a dashed line, an airport dot, a plane that moves with the
   Fly this route camera, and the Sydney to Los Angeles route over the date line.
4. Is it smooth with all of someone's flights (about 200 lines) while the camera moves? Compare to the Google map.
5. Privacy: what does the tile provider learn (IP address, area on screen)? We would have to add this to the privacy text.

Time box: if it is not clear after one day, the answer is "no", and we do G3.

## G2: if G1 says yes

- **G2a.** The atlas map becomes a globe on Android. Same panel, same rules, same look as the iPad as far as the engine
  allows. Fly this route and the overview keep working with the same `FlyRoute` frames.
- **G2b.** Privacy text and the tile provider's attribution on both apps' pages that need them. Update
  `THIRD-PARTY-NOTICES.md`.
- **G2c.** Test on the Android tablet emulator and a phone emulator: select a route, sort, year filter, play, Fly this
  route, date line. Send screenshots.
- Raised arcs are a separate plan after G2.

## G3: if G1 says no

The atlas stays flat on Android. The iPad globe and the Android flat map become a known and accepted difference, and
this file says so. We look again when MapLibre Native ships a stable globe.

## Decisions for the owner

1. OK to spend half a day on G1? Default: yes.
2. What may the tiles cost per month? Default: nothing. A free tier that is enough for a small app is fine, a paid plan
   is not, without asking.
3. Night shading (the iPad globe follows the real sun): needed on Android too, or is a lit globe fine? Default: a lit
   globe is fine.
4. If only the paid option works, is the globe still worth it? Default: no, do G3.

## G1 result (2026-12-12)

The spike is on branch `g1-globe-spike` (a throwaway screen, never merged). Run on an Android emulator only, no real device.

| Question | Result |
|---|---|
| 1. Draws a globe? | **Yes, but only in a pre-release.** `org.maplibre.gl:android-sdk:2026.11.2-globe`. Its pull request (maplibre-native #4533) is still open. The native library adds about 13 MB per ABI (arm64: 13.2 MB). |
| 2. Satellite with place names? | The globe draws satellite tiles plus a place-name layer. The spike used Esri's free public tiles, which **we may not ship**: Esri wants an ArcGIS subscription for apps, forbids caching tiles, and requires attribution. A licensed source is still to be found. MapTiler's free plan is non-commercial only. Mapbox is billed per monthly user (numbers not checked). |
| 3. The six jobs | Geodesic line: works. Dashed line: works. Airport dot on the surface: works. Sydney to Los Angeles over the date line: works with unwrapped longitudes (no stripe). Camera with tilt, bearing and zoom each frame: works. **Plane marker with heading: not tested.** |
| 4. Smooth? | Not settled. The emulator ran the flight at about 24 frames a second (worst frame 276 ms), but emulators are slow at 3D. A real tablet must be tested. A close-up at high tilt looked blurry while tiles loaded. |
| 5. Privacy | The tile server sees the phone's IP address and the map area. It must be named in the privacy text for any provider. |

### Reading of the result

- The globe itself works. The blockers are **not the engine**: they are a **stable release** and a **tile source we may use**.
- Until MapLibre ships a stable globe, shipping means pinning a pre-release in a store app.

### Next (needs the owner)

1. **Wait or go?** Option W: wait for a stable MapLibre globe, then do G2. Option P: go now on the pre-release, after the two open points below.
2. **Tile source.** Find one that allows commercial use at a price the owner accepts (default: free). Candidates to check: a paid MapTiler or Mapbox plan, Sentinel-2 cloudless from EOX (check its licence), or tiles we host ourselves.
3. **Real-device check.** Smoothness on a real tablet and the plane marker, before G2 starts.
