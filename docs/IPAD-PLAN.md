# Plan: a native iPad app

Status: phases 0 to 4 are built. Goal: the same Wingspot app, with the same bundle ID and the same App Store listing
(universal purchase is not involved, the app is free), running as a real iPad app: full screen, all orientations, Split
View and Stage Manager, and a layout that uses the space instead of stretching the phone layout. What makes the iPad
app stand out is the **Flight atlas**: one large map of everything you have flown.

## Decided by the owner (2026-12-07)

- The stand-out feature is the Flight atlas.
- The iPad is used mainly **at home**, looking back. Live logging at the airport stays the iPhone's job.
- **iPad first.** Android tablets follow later with the same phases.
- The owner has an iPad for real-device tests.

## Where we start

- iPhone only: `TARGETED_DEVICE_FAMILY: "1"`, portrait only, iOS 18 minimum (`ios/project.yml`). On an iPad the app now runs
  as a small iPhone window. On Apple Silicon Macs it runs as an iPhone app.
- Navigation: one `TabView` with five `Tab`s in `RootView` (Feed, Explore, Check in, Badges, Profile). The Check-in tab is
  not a destination: it opens a sheet. about a dozen `NavigationStack`s and many sheets and full-screen covers.
- Phone-shaped layouts: lists and forms everywhere, a fixed 360 x 450 share card, a full-width map in Explore.
- Things that behave differently on an iPad: the share sheet (`UIActivityViewController` in `ShareSheet`, fine inside a
  sheet, but a crash if ever shown as a popover without an anchor), the camera for boarding passes (`BoardingPassScanning`),
  location (Wi-Fi iPads have no GPS, so "nearby airport" may be coarse or missing), full-screen covers for onboarding.
- Nothing in the backend, the contracts or the Swift packages changes. Push, Sign in with Apple, SwiftData, MapKit and the
  photo picker work on iPad as they are.

## Flight atlas

An item of its own in the iPad sidebar. In a narrow window it is not shown; there the same routes come as a switch on
the Explore map (#422), later, from the same code.

**The screen**
- A large map of the user's own flights, with a panel beside it.
- Flights with a stored route (KML import) are drawn as the real route. All others are a great-circle line, drawn dashed
  so the two are easy to tell apart.
- A route flown several times is drawn once and a bit thicker. Airports are dots on top of the lines.
- Panel: a year filter (all time or one year), totals for the selection (flights, distance, airports, countries), and the
  list of routes sorted by how often they were flown.
- Tapping a line or a row highlights the route and lists its flights. Tapping a flight opens it.

**Data**
- Nothing new on the server. Origin and destination of every flight are already synced, so the atlas is full on a new
  iPad after signing in.
- Real routes stay on the device that imported them and are never uploaded. To get them to the iPad: save a backup on the
  iPhone and restore it on the iPad (restore adds routes to flights that are already there). The atlas says this once,
  when it finds no stored route.
- Only the user's own flights, never anyone else's.

**Drawing**
- Great circles with MapKit's geodesic lines. Stored routes simplified more coarsely than on the flight page (1 to 2 km),
  computed once per route and kept in memory.
- Flights across the date line must draw correctly.

**The map is a globe** (tested 2026-12-07, decided by the owner). A flat Apple map shows half the world at most (#436),
and the standard style stays flat. The satellite style with place names (`.hybrid(elevation: .realistic)`) gives a globe
that turns with a finger.
- Not everything is visible at once. The atlas opens centred on the most used airport, and choosing a route turns the
  globe to it.
- Airports are drawn onto the surface (`MapCircle`). Map annotations landed in the wrong places on the globe.
- The globe follows the real sun, so it is dark where it is night.
- Not tested: a real iPad, and speed with hundreds of routes.

**Not in the first version:** sharing the atlas as a picture, an animated replay by year, friends' routes.

## Defaults (change them if you disagree)

- The app stays available on Apple Silicon Macs, now as the iPad app. Tested once.
- Split View and Stage Manager from the first release: all four orientations, layouts by size class.
- Minimum iOS stays 18.

## Phases (each is its own small PR, the app stays shippable after each)

### Phase 0: try the map (done)
- Result above: globe.

### Phase 1: runs well as an iPad app (about 1 day)
- `TARGETED_DEVICE_FAMILY: "1,2"`, add all orientations for iPad (`UISupportedInterfaceOrientations_iPad`), keep the
  iPhone portrait only.
- Click through every screen on a 13-inch and an 11-inch iPad in both orientations and fix what breaks: forms and lists
  stretched edge to edge (cap the readable width, about 700 pt), sheets that open full height (use form sheet sizing for
  Check-in, Add a place, Review places), alerts, popovers, the photo viewer, the celebration sheet.
- Share sheet and any menu or confirmation dialog get an anchor (`confirmationDialog` and `ShareLink` do this by
  themselves, the `UIViewControllerRepresentable` ones need a check).
- Boarding pass scanner: check `DataScannerViewController.isSupported`, fall back to manual entry when not.
- Location: handle "no or coarse location" on a Wi-Fi iPad (the airport list simply shows without a nearest one).
- CI: add an iPad simulator build to the iOS job (compile check only).

### Phase 2: adaptive navigation (about 1 day, made smaller by the owner on 2026-12-08)
- 2a: `TabView` with `.tabViewStyle(.sidebarAdaptable)`: a top tab bar or a sidebar on iPad, the tab bar on iPhone. The
  Check-in entry stays an action that opens the sheet (also in the sidebar). The spotting session bar stays at the bottom
  of the content.
- 2b: use the width: badges in two or more columns; Profile, Settings and forms centred. Narrow windows look like the
  iPhone. Everything is decided by `horizontalSizeClass`, never by `UIDevice.current.userInterfaceIdiom`.
- Left out for now: two panes side by side in Feed and Explore. Add them if real use on the iPad asks for it.

### Phase 3: Flight atlas (about 3 to 4 days)
- 3a: the route list from the local check-ins (group by airport pair, year, totals) as plain code in `WingspotCore` with
  tests. Android and #422 use the same rules later, from `contracts/test-vectors/flight-atlas.json`: both directions are
  one route; equal counts go by the latest flight, then the name; a flight with an unknown airport counts without a
  distance.
- 3b: the map and the panel, the sidebar item (built; every line is a great circle until 3c).
- 3c: stored routes, selection and opening a flight, the note about backup and restore (built). A route with several
  flights is drawn as its newest stored route; it is dashed only if none has one. MapKit has no taps on lines, so the
  nearest line to the tap is taken.

### Phase 4: iPad polish (about 1 day)
- Hardware keyboard: command-N for a new check-in, command-F for search, escape closes sheets. Pointer hover on rows
  and buttons.
- Drag and drop of photos into a check-in; drag a registration or airport out as text.
- Share cards and the invite QR code sized for the larger screen; the share card keeps its fixed export size.
- Larger Dynamic Type sizes and German text checked in the wide layouts.
- Built. Command-period closes sheets like escape. The flight share card is never shown on screen and the year card
  already fits its sheet, so only the QR code grew. The tab titles make room for the window buttons of a windowed app.
- Still to try on a real iPad: the escape key, the pointer, dragging photos in and text out.

### Phase 5: release (about 1 day)
- Required App Store Connect iPad screenshots (13-inch; 11-inch is optional) in English and German, new App Review
  notes (nothing new: same demo account), TestFlight group for iPad testers, the tester text says what to try.
- Version and build number bump as usual, one iPhone, iPad and Android build at the end.

## How we test

- Simulators: iPad Pro 13-inch and 11-inch, iPad mini; portrait and landscape; Split View at one third, one half and two
  thirds; Slide Over; Stage Manager with a resized window; light and dark; German; the largest Dynamic Type.
- Click through the same flows as on the iPhone: sign in, check-in (airport, spotted, flown, scan), feed and comments,
  explore and the map, badges and the celebration, people and compare, spotting places (suggest, review for the founder),
  settings and data export (share sheet).
- A real iPad before the first TestFlight: camera scan, location, push, the share sheet.
- Unit tests do not change; the packages are platform independent.

## Risks

- Once an iPad is supported in a release, dropping it later is awkward, and every later UI change has to work at both
  sizes. That is the main cost, not the first build.
- Screens that assume portrait (fixed frames, `GeometryReader` heights) will need work; the first full click-through
  (phase 1) is what tells us how much.
- Sidebar-adaptable tab bars and the Check-in action tab need testing on every iPadOS 18 and 26 size; the fallback is the
  plain top tab bar.
- App Review looks at iPad separately: screenshots and a working demo account on iPad are mandatory.

## Later

- Android tablets: navigation rail from 600 dp, list and detail from 840 dp, and the atlas with the same rules.
- iPhone and Android phones: the routes switch on the Explore map (#422).
