# Fly this route and tilted route view in the atlas (F1)

Status: plan, nothing built. Needs a yes from the owner before building.
Part of [the atlas plan](ATLAS-AND-ANDROID-TABLETS.md). It answers the tester's wish for more 3D with take-off and
landing, see [the feedback analysis](ATLAS-3D-FEEDBACK.md), options A and B.

## What it is

1. **Fly this route.** In the panel of a chosen route there is a button, "Fly this route". The camera follows a small
   plane along the line from the first to the last airport: it starts low and close (take-off), rises to a wide view
   (cruise), and comes down close to the end (landing). The part already flown turns solid, the rest stays dashed.
2. **Tilted route view.** Choosing a route turns the map to it with a tilt, not straight from above. The tilt gesture is
   on, so the person can tilt by hand.

Both apps, the same way, on every window size (phone too).

## Rules (one set, both apps)

- **The line** is the one the atlas draws for that route: your own real track if the device has one, else the shortest
  way. Nothing else is used, so no real track of a friend can show.
- **Direction:** as the route was last flown (the atlas already knows it).
- **Time:** 6 s plus 1 s for every 2,000 km, at most 12 s.
- **Progress** follows the line by length with an ease in and out (smoothstep).
- **Camera centre** is the plane. **Heading** is the line's direction a little ahead of the plane (5 % of the line), so
  the camera does not jerk at bends.
- **Phases:** take-off is the first 20 %, landing the last 20 %, cruise between.
  - Camera distance: 300 km at both ends, the route overview distance in cruise (the same as today, 2.5 times the
    route length, between 1,000 and 20,000 km), eased between.
  - Tilt: 65° at both ends, 35° in cruise, eased the same way.
- **The route overview** (before and after the flight, and when only choosing a route) uses 40° tilt.
- **Stops** when the person taps the map, chooses another route, goes back to all routes, changes the year, leaves the
  atlas, or taps "Stop". Then the map turns back to the overview.
- **Reduce Motion (iOS) / animations off (Android):** no flight. The button is not shown. The overview still tilts, because
  that is a still view.
- A route of one airport (a round trip) cannot be flown: the button is not shown.
- Nothing leaves the device and nothing changes on the server. Friends' routes are not flown, only your own.

## Shared rule and test vectors

One small rule in each core, `FlyRoute`, written once in Swift and once in Kotlin and checked against
`contracts/test-vectors/fly-route.json`: from the line points and the route length it gives the duration, and for a
progress value from 0 to 1 the plane's position, the heading, the camera distance and the tilt. The vectors cover a short
and a long line, both ends, the middle, a bend, and the two caps of the time. This keeps the two apps from drifting.

## iOS

`MapCamera` with centre, heading, pitch and distance, set about 30 times a second from a task while the flight runs
(no animation between frames, the rule gives every frame). The plane is a map annotation with an SF Symbol, turned to the
heading. The flown part is a second `MapPolyline`. The existing `onTapGesture` stops the flight.

## Android

Google Maps camera moves (`CameraPosition` with target, bearing, tilt and zoom, zoom worked out from the distance) about
30 times a second. The plane is a marker with a rotated vector icon. The flown part is a second `Polyline`. The map is flat,
so the 3D is tilt and rise only; there is no globe, as today (the Android globe is a separate plan, G1 to G3).

## Steps

1. **F1a, rule and vectors** in both cores. Tests only.
2. **F1b, iOS:** button, flight, tilted overview.
3. **F1c, Android:** the same.
4. Docs and tester text. Click-through on the iPad simulator and the Android tablet emulator before asking to merge.

## How it is checked, and what cannot be

The rule is checked by the vectors on both apps. The iOS flight can be watched on the simulator. **The Android map does not
draw in local builds** (no Google Maps key), so the Android flight can only be checked by the rule tests and by a test
build on a device with the key. That is a limit of the setup, not of the feature.

## Not in this plan

Raised arcs (needs our own globe), a switch to hide the shortest-way lines (waits for what the tester meant by "straight
lines"), flying a friend's route, recording the flight as a video, sound.

## Open questions for the owner

1. The 6 to 12 second length: fine, or shorter?
2. Should "Fly this route" also be in the Flight atlas share picture? (No: it is a picture. Listed so it is a decision.)
3. Reply to the tester: what exactly did "straight lines" mean?
