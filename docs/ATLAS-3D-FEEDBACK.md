# Atlas feedback: more 3D, take-off and landing, no straight lines

Status: analysis only, nothing decided or built.

## The feedback (iOS tester, translated)

"I'd find a bit more 3D cool, with take-off and landing. Turn off straight lines."

## What we think it means

1. **More 3D, take-off and landing:** the lines lie flat on the ground. The tester wants arcs that lift off at one
   airport and come down at the other, or something that moves like a flight.
2. **Straight lines off:** most likely the dashed shortest-way lines. For flights without a real track they are the only
   line, and they can look like plain straight strokes. It could also mean a switch to hide them. We should ask.

## Today

iOS draws `MapPolyline` with the geodesic style on the MapKit globe (realistic elevation). A polyline always lies on the
ground: MapKit has no height for lines. Android uses Google Maps, flat, with the tilt gesture switched off.

## Options

| | What | iOS | Android | Cost |
|---|---|---|---|---|
| A | **Fly this route.** A button on a route: the camera tilts and follows a small plane along the line, climbs after the start and descends before the end, then stops. | MapCamera pitch and heading, a moving annotation | Camera tilt and a moving marker | Small to medium, both apps the same |
| B | **Tilt on by default.** Camera opens with a pitch, so the globe or map looks 3D. Tilt gesture on. | Easy | Easy | Small |
| C | **Option to hide shortest-way lines.** A switch in the atlas panel; with it off only real tracks and airport dots show. | Easy | Easy | Small, but flights without a track then show nothing |
| D | **Raised arcs.** Real height for each line, higher for longer flights. | Needs our own globe (SceneKit or RealityKit), MapKit cannot do it | Not possible on Google Maps; needs the planned Android globe (G1 to G3) | Large, and it would replace the map |

## Recommendation

Do **A and B** first: they give the take-off and landing feeling, keep both apps the same and need no new renderer. Ask
the tester what "straight lines" means before doing **C**. Keep **D** for when the Android globe plan (G1 to G3) goes
ahead, because arcs on one app only would break parity.

## To decide

1. Does the owner want A and B? 2. What did the tester mean by straight lines? 3. D now or only with the Android globe?
