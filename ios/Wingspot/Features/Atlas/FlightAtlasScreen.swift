import Account
import MapKit
import Persistence
import ReferenceData
import SwiftData
import SwiftUI
import WingspotCore

/// The Flight atlas (docs/IPAD-PLAN.md): your own flights on a globe, with a panel beside it. iPad only.
struct FlightAtlasScreen: View {
    @Environment(AccountStore.self) private var account
    @Environment(ReferenceDataStore.self) private var referenceData
    @Environment(\.openCheckIn) private var openCheckIn
    @Query private var all: [LocalCheckIn]
    @AppStorage(DistanceUnit.storageKey) private var unit = DistanceUnit.kilometres
    /// `nil` is all time.
    @State private var year: Int?
    /// While the replay runs or is stepped: the flights up to and including this year count. `nil` when not replaying.
    @State private var replayYear: Int?
    @State private var replay: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Friends' routes (E3): only the people the user switched on, only the flights the server lets them see.
    @Environment(SocialStore.self) private var social
    @Environment(CompareStore.self) private var compare
    @State private var following: [Person] = []
    /// The ids of the people switched on, kept on this device. Off by default.
    @AppStorage("atlasFriends") private var friendsOn = ""
    @State private var friendFlights: [UUID: [FlightAtlas.Flight]] = [:]
    @State private var friendFailed = false
    @State private var airports: [Int: Airport] = [:]
    @State private var countries: [Int: String] = [:]
    @State private var isLoading = true
    @State private var camera: MapCameraPosition = .automatic
    @State private var isCentred = false
    /// The airport dots are drawn onto the globe, so their size follows the zoom.
    @State private var dotRadius: CLLocationDistance = 60_000
    @State private var cameraDistance: CLLocationDistance = 20_000_000
    /// Stored routes by check-in, simplified. They are on this device only.
    @State private var tracks: [UUID: [GeoCoordinate]] = [:]
    @State private var hasReadTracks = false
    /// The route shown in the panel and highlighted on the globe.
    @State private var selected: [Int]?
    /// "Fly this route": the plane and the part of the line already flown, while a flight runs.
    @State private var flight: FlyRoute.Frame?
    @State private var flightTask: Task<Void, Never>?
    @AppStorage("atlasRouteNoteDismissed") private var isRouteNoteDismissed = false

    /// How a route is drawn: the real way if one of its flights has a stored route, the great circle if not.
    private struct Line: Identifiable {
        let id: [Int]
        let points: [GeoCoordinate]
        let isFlown: Bool
        let count: Int
    }

    private struct LoadKey: Hashable {
        let ids: Set<Int>
        let dataVersion: String?
    }

    var body: some View {
        let flights = CheckInStats.counted(all, userID: account.userID).filter { $0.kind == "flown" }.map {
            FlightAtlas.Flight(
                id: $0.id, originID: $0.originID, destinationID: $0.destinationID,
                originCode: $0.originCode, destinationCode: $0.destinationCode, date: $0.occurredAt
            )
        }
        let allYears = FlightAtlas(flights, year: nil, timeZone: .current, coordinate: { _ in nil }, country: { _ in nil }).years
        let friendAirports = Set(friendFlights.values.joined().flatMap { [$0.originID, $0.destinationID].compactMap { $0 } })
        let ids = Set(flights.flatMap { [$0.originID, $0.destinationID].compactMap { $0 } }).union(friendAirports)
        // The replay shows everything up to its year, whatever year is picked.
        let counted = Self.flights(flights, upTo: replayYear)
        let atlas = FlightAtlas(
            counted, year: replayYear == nil ? year : nil, timeZone: .current,
            coordinate: { airports[$0]?.coordinate }, country: { countries[$0] }
        )
        // A navigation stack so that a tapped flight opens over the whole atlas.
        NavigationStack {
            Group {
                if flights.isEmpty {
                    ContentUnavailableView {
                        Label("No flights yet", systemImage: "globe")
                    } description: {
                        Text("Flights you check in appear here.")
                    } actions: {
                        Button("Check in", action: openCheckIn)
                    }
                } else if airports.isEmpty {
                    ContentUnavailableView {
                        Label("Flight atlas", systemImage: "globe")
                    } description: {
                        if isLoading {
                            ProgressView()
                        } else {
                            Text("The map needs the airport data. Open the app once while online.")
                        }
                    }
                } else {
                    HStack(spacing: 0) {
                        map(atlas, friends: friendLines())
                        Divider()
                        panel(atlas, allYears: allYears).frame(width: 300)
                    }
                }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .task(id: Set(flights.map(\.id))) { await readTracks(flights.map(\.id)) }
        .onDisappear { replay?.cancel(); replayYear = nil; stopFlight(turnBack: false) }
        .task(id: account.userID) { following = (try? await social.following()) ?? [] }
        .task(id: friendsOn) { await loadFriends() }
        // The chosen route can drop out with the year.
        .onChange(of: atlas.routes.map(\.id)) { if let selected, !atlas.routes.contains(where: { $0.id == selected }) { self.selected = nil } }
        .onChange(of: selected) { stopFlight(turnBack: false); turnGlobe(to: lines(atlas).first { $0.id == selected }, airports: selected) }
        .task(id: LoadKey(ids: ids, dataVersion: referenceData.database?.dataVersion)) { await load(ids) }
        // The chosen year can lose its last flight.
        .onChange(of: atlas.years) { if let year, !atlas.years.contains(year) { self.year = nil } }
        // Opens centred on the most used airport.
        .onChange(of: atlas.airportIDs.first.flatMap { airports[$0]?.id }, initial: true) {
            guard !isCentred, let id = atlas.airportIDs.first, let airport = airports[id] else { return }
            isCentred = true
            camera = .camera(MapCamera(centerCoordinate: Self.point(airport.coordinate), distance: 20_000_000))
        }
    }

    private func lines(_ atlas: FlightAtlas) -> [Line] {
        atlas.routes.compactMap { route in
            if let track = route.flights.lazy.compactMap({ tracks[$0.id] }).first {
                return Line(id: route.id, points: track, isFlown: true, count: route.flights.count)
            }
            guard let from = airports[route.id[0]], let to = airports[route.id[1]], from.id != to.id else { return nil }
            return Line(id: route.id, points: [from.coordinate, to.coordinate], isFlown: false, count: route.flights.count)
        }
    }

    /// The satellite style is the one that gives a globe. A flat map shows half the world at most (#436).
    private func map(_ atlas: FlightAtlas, friends: [Line]) -> some View {
        let lines = lines(atlas)
        // The selected route is drawn last, so it lies on top.
        let ordered = lines.filter { $0.id != selected } + lines.filter { $0.id == selected }
        return MapReader { proxy in
            Map(position: $camera) {
                if let flight {
                    MapPolyline(coordinates: flight.flown.map(Self.point), contourStyle: .geodesic)
                        .stroke(.yellow, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    Annotation("", coordinate: Self.point(flight.position)) {
                        Image(systemName: "airplane").font(.system(size: 30)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3).rotationEffect(.degrees(-90))
                    }
                }
                // Friends' routes: thin, dashed, blue, under your own. Always the shortest way.
                ForEach(friends) { line in
                    MapPolyline(coordinates: line.points.map(Self.point), contourStyle: .geodesic)
                        .stroke(.cyan.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4]))
                }
                ForEach(ordered) { line in
                    // Solid: the route really flown. Dashed: a great circle. Thicker when flown more often.
                    MapPolyline(coordinates: line.points.map(Self.point), contourStyle: .geodesic)
                        .stroke(
                            selected == nil ? .orange : line.id == selected ? .yellow : .orange.opacity(0.35),
                            style: StrokeStyle(
                                lineWidth: 2 + CGFloat(min(line.count - 1, 3)) + (line.id == selected ? 2 : 0),
                                lineCap: .round, lineJoin: .round, dash: line.isFlown ? [] : [7, 6]
                            )
                        )
                }
                ForEach(atlas.airportIDs.compactMap { airports[$0] }) { airport in
                    MapCircle(center: Self.point(airport.coordinate), radius: dotRadius).foregroundStyle(.white)
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .onMapCameraChange(frequency: .onEnd) {
                cameraDistance = $0.camera.distance
                dotRadius = max(500, $0.camera.distance * 0.003)
            }
            // MapKit has no taps on lines, so the nearest one within about a fingertip is taken.
            .onTapGesture { location in
                if flightTask != nil { stopFlight(turnBack: true); return }
                guard let tap = proxy.convert(location, from: .local) else { return }
                let position = GeoCoordinate(latitude: tap.latitude, longitude: tap.longitude)
                let reach = max(20, cameraDistance / 1000 * 0.012)
                let near = lines.map { (id: $0.id, km: GreatCircle.distanceKm(from: position, toLine: $0.points, stepKm: 20)) }
                    .min { $0.km < $1.km }
                selected = near.flatMap { $0.km <= reach ? $0.id : nil }
            }
        }
    }

    private func turnGlobe(to line: Line?, airports pair: [Int]?) {
        let ends = (pair ?? []).compactMap { airports[$0]?.coordinate }
        guard let first = ends.first, let last = ends.last else { return }
        let way = GreatCircle.points(from: first, to: last, stepKm: 100)
        // A round trip has one airport: its stored route says how far it went.
        let km = first == last ? 2 * (line?.points.map { GreatCircle.distanceKm(from: first, to: $0) }.max() ?? 0)
            : GreatCircle.distanceKm(from: first, to: last)
        withAnimation {
            // Tilted a little, not straight from above (docs/ATLAS-FLY-ROUTE-PLAN.md).
            camera = .camera(MapCamera(
                centerCoordinate: Self.point(way[way.count / 2]), distance: min(20_000_000, max(1_000_000, km * 2_500)), pitch: 40
            ))
        }
    }

    /// The line of the route from the airport it was last flown from, as a dense list of points.
    private func flightPath(of route: FlightAtlas.Route, line: Line?) -> (points: [GeoCoordinate], km: Int)? {
        guard let latest = route.flights.first, let origin = latest.originID.flatMap({ airports[$0] }),
              let destination = latest.destinationID.flatMap({ airports[$0] }), origin.id != destination.id,
              let line else { return nil }
        var points = line.points.count > 2 ? line.points : GreatCircle.points(from: origin.coordinate, to: destination.coordinate, stepKm: 50)
        // A stored route may run the other way round.
        if let first = points.first, let last = points.last,
           GreatCircle.distanceKm(from: first, to: origin.coordinate) > GreatCircle.distanceKm(from: last, to: origin.coordinate) {
            points.reverse()
        }
        return (points, Int(GreatCircle.distanceKm(from: origin.coordinate, to: destination.coordinate).rounded()))
    }

    private func startFlight(_ route: FlightAtlas.Route, line: Line?) {
        guard let path = flightPath(of: route, line: line) else { return }
        let fly = FlyRoute(points: path.points, km: path.km)
        stopFlight(turnBack: false)
        flightTask = Task { @MainActor in
            let start = Date()
            while !Task.isCancelled {
                let t = min(1, Date().timeIntervalSince(start) / fly.duration)
                let frame = fly.frame(progress: t)
                flight = frame
                camera = .camera(MapCamera(
                    centerCoordinate: Self.point(frame.position), distance: frame.distanceKm * 1000, heading: frame.heading, pitch: frame.pitch
                ))
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(33))
            }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            stopFlight(turnBack: true)
        }
    }

    /// Ends the flight. `turnBack` turns the map back to the route overview.
    private func stopFlight(turnBack: Bool) {
        flightTask?.cancel()
        flightTask = nil
        flight = nil
        // A route that can be flown is never a round trip, so the overview needs no stored line.
        if turnBack { turnGlobe(to: nil, airports: selected) }
    }

    @ViewBuilder private func panel(_ atlas: FlightAtlas, allYears: [Int]) -> some View {
        if let route = atlas.routes.first(where: { $0.id == selected }) {
            List {
                Section {
                    Button("All routes", systemImage: "chevron.left") { selected = nil }
                    let line = lines(atlas).first { $0.id == route.id }
                    if !reduceMotion, flightPath(of: route, line: line) != nil {
                        if flightTask == nil {
                            Button("Fly this route", systemImage: "airplane") { startFlight(route, line: line) }
                        } else {
                            Button("Stop flight", systemImage: "stop.fill") { stopFlight(turnBack: true) }
                        }
                    }
                }
                Section {
                    // A flight opens once the server has it, as in the Profile.
                    ForEach(route.flights.compactMap { flight in all.first { $0.id == flight.id } }) { checkIn in
                        CheckInLink(checkIn: checkIn) { CheckInRow(checkIn: checkIn) }
                    }
                } header: {
                    Text(verbatim: name(route))
                }
            }
        } else {
            List {
                if hasReadTracks, tracks.isEmpty, !isRouteNoteDismissed {
                    Section {
                        Text("The dashed lines are the shortest way. The routes you imported stay on the device that imported them: create a backup there and restore it here.")
                        Button("OK") { isRouteNoteDismissed = true }
                    }
                }
                Section {
                    if let replayYear {
                        LabeledContent("Year") { Text(verbatim: String(replayYear)) }
                    } else {
                        Picker("Year", selection: $year) {
                            Text("All time").tag(Int?.none)
                            ForEach(atlas.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
                        }
                    }
                    replayButton(years: allYears)
                    LabeledContent("Flights") { Text(atlas.flights, format: .number) }
                    LabeledContent("Distance") { Text(verbatim: unit.format(km: atlas.km)) }
                    LabeledContent("Airports") { Text(atlas.airportIDs.count, format: .number) }
                    LabeledContent("Countries") { Text(atlas.countries.count, format: .number) }
                    AtlasShareButton(
                        pairs: shortestWays(atlas), title: year.map(String.init) ?? String(localized: "All time"),
                        totals: [
                            (atlas.flights.formatted(), "Flights"), (unit.format(km: atlas.km), "Distance"),
                            (atlas.airportIDs.count.formatted(), "Airports"), (atlas.countries.count.formatted(), "Countries"),
                        ],
                        name: account.profile?.displayName ?? account.profile?.username ?? ""
                    )
                }
                if !following.isEmpty {
                    Section {
                        ForEach(following) { person in
                            Toggle(person.displayName ?? person.username, isOn: Binding(
                                get: { isOn(person.id) }, set: { setOn(person.id, $0) }
                            ))
                        }
                    } header: {
                        Text("People")
                    } footer: {
                        Text(friendFailed ? "Couldn't load this person's flights." : "Only the flights this person shares with you.")
                    }
                }
                Section("Routes") {
                    ForEach(atlas.routes) { route in
                        Button { selected = route.id } label: {
                            LabeledContent {
                                Text(verbatim: "\(route.flights.count)×")
                            } label: {
                                Text(verbatim: name(route))
                                if let km = route.km { Text(verbatim: unit.format(km: km)) }
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// The routes appear year by year, oldest first, and stay (E2). About a second per year, then it ends on all time.
    /// With Reduce Motion nothing moves by itself: the button steps one year at a time.
    @ViewBuilder private func replayButton(years: [Int]) -> some View {
        let ascending = years.sorted()
        if replayYear != nil, !reduceMotion {
            Button("Stop replay", systemImage: "stop.fill") { endReplay() }
        } else if !ascending.isEmpty {
            Button(reduceMotion ? "Next year" : "Replay", systemImage: reduceMotion ? "forward.frame.fill" : "play.fill") {
                selected = nil
                if reduceMotion {
                    // The step after the last year ends the replay.
                    let next = ascending.first { $0 > (replayYear ?? .min) }
                    replayYear = next
                    if next == nil { year = nil }
                } else {
                    replay = Task {
                        for y in ascending {
                            replayYear = y
                            try? await Task.sleep(for: .seconds(1))
                            if Task.isCancelled { return }
                        }
                        endReplay()
                    }
                }
            }
        }
    }

    private static func flights(_ flights: [FlightAtlas.Flight], upTo last: Int?) -> [FlightAtlas.Flight] {
        guard let last else { return flights }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return flights.filter { calendar.component(.year, from: $0.date) <= last }
    }

    private func isOn(_ id: UUID) -> Bool { friendsOn.split(separator: ",").contains { $0 == id.uuidString[...] } }

    private func setOn(_ id: UUID, _ on: Bool) {
        var ids = friendsOn.split(separator: ",").map(String.init).filter { $0 != id.uuidString }
        if on { ids.append(id.uuidString) }
        friendsOn = ids.joined(separator: ",")
    }

    /// The shortest-way lines of the people switched on, for the year or the replay that is shown. Never a stored route.
    private func friendLines() -> [Line] {
        let on = friendsOn.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
        let theirs = on.flatMap { friendFlights[$0] ?? [] }
        let atlas = FlightAtlas(
            Self.flights(theirs, upTo: replayYear), year: replayYear == nil ? year : nil, timeZone: .current,
            coordinate: { airports[$0]?.coordinate }, country: { _ in nil }
        )
        return atlas.routes.compactMap { route in
            guard let from = airports[route.id[0]], let to = airports[route.id[1]], from.id != to.id else { return nil }
            return Line(id: route.id, points: [from.coordinate, to.coordinate], isFlown: false, count: 1)
        }
    }

    /// Loads the flights of the people switched on that are not loaded yet. A failed load switches the person off again.
    private func loadFriends() async {
        let on = friendsOn.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
        friendFailed = false
        for id in on where friendFlights[id] == nil {
            do {
                friendFlights[id] = try await compare.friendFlights(of: id).compactMap { row in
                    row.date.map { FlightAtlas.Flight(id: UUID(), originID: row.originID, destinationID: row.destinationID, originCode: nil, destinationCode: nil, date: $0) }
                }
            } catch {
                setOn(id, false)
                friendFailed = true
            }
        }
    }

    private func endReplay() {
        replay?.cancel()
        replay = nil
        replayYear = nil
        year = nil
    }

    /// The airport pairs of the routes, for the picture: never the stored routes.
    private func shortestWays(_ atlas: FlightAtlas) -> [(GeoCoordinate, GeoCoordinate)] {
        atlas.routes.compactMap { route in
            guard let from = airports[route.id[0]], let to = airports[route.id[1]], from.id != to.id else { return nil }
            return (from.coordinate, to.coordinate)
        }
    }

    private func name(_ route: FlightAtlas.Route) -> String {
        "\(route.flights[0].originCode ?? "?") – \(route.flights[0].destinationCode ?? "?")"
    }

    /// Reads the stored routes that are new since the last time, once each.
    // shortcut: a route replaced by another file shows after the next app start; compare file dates if that matters.
    private func readTracks(_ ids: [UUID]) async {
        let known = tracks
        tracks = await Task.detached {
            var found = [UUID: [GeoCoordinate]]()
            for id in ids where FlightTrackFiles.standard.has(id: id) {
                if let line = known[id] {
                    found[id] = line
                } else if let points = FlightTrackFiles.standard.load(id: id), points.count >= 2 {
                    found[id] = FlightTrack.simplified(points, toleranceMeters: 1500)
                }
            }
            return found
        }.value
        hasReadTracks = true
    }

    private static func point(_ position: GeoCoordinate) -> CLLocationCoordinate2D {
        // Back into ±180°: the simplified routes go beyond it at the date line, and the globe then draws rings.
        CLLocationCoordinate2D(latitude: position.latitude, longitude: position.longitude - 360 * (position.longitude / 360).rounded())
    }

    private func load(_ ids: Set<Int>) async {
        isLoading = true
        defer { isLoading = false }
        guard let database = referenceData.database else { return }
        var found = [Int: Airport]()
        for id in ids {
            if let airport = try? await database.airport(id: id) { found[id] = airport }
        }
        countries = (try? await database.countryCodes(airportIDs: ids)) ?? [:]
        airports = found
    }
}
