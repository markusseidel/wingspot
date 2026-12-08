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
    @State private var airports: [Int: Airport] = [:]
    @State private var countries: [Int: String] = [:]
    @State private var isLoading = true
    @State private var camera: MapCameraPosition = .automatic
    @State private var isCentred = false
    /// The airport dots are drawn onto the globe, so their size follows the zoom.
    @State private var dotRadius: CLLocationDistance = 60_000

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
        let ids = Set(flights.flatMap { [$0.originID, $0.destinationID].compactMap { $0 } })
        let atlas = FlightAtlas(
            flights, year: year, timeZone: .current,
            coordinate: { airports[$0]?.coordinate }, country: { countries[$0] }
        )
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
                    map(atlas)
                    Divider()
                    panel(atlas).frame(width: 300)
                }
            }
        }
        .task(id: LoadKey(ids: ids, dataVersion: referenceData.database?.dataVersion)) { await load(ids) }
        // The chosen year can lose its last flight.
        .onChange(of: atlas.years) { if let year, !atlas.years.contains(year) { self.year = nil } }
        // Opens centred on the most used airport.
        .onChange(of: atlas.airportIDs.first.flatMap { airports[$0]?.id }, initial: true) {
            guard !isCentred, let id = atlas.airportIDs.first, let airport = airports[id] else { return }
            isCentred = true
            camera = .camera(MapCamera(centerCoordinate: Self.point(airport), distance: 20_000_000))
        }
    }

    /// The satellite style is the one that gives a globe. A flat map shows half the world at most (#436).
    private func map(_ atlas: FlightAtlas) -> some View {
        Map(position: $camera) {
            ForEach(atlas.routes, id: \.flights.first?.id) { route in
                if let from = route.flights[0].originID.flatMap({ airports[$0] }),
                   let to = route.flights[0].destinationID.flatMap({ airports[$0] }), from.id != to.id {
                    // Dashed: a great circle, not the route really flown. Thicker when flown more often.
                    MapPolyline(coordinates: [Self.point(from), Self.point(to)], contourStyle: .geodesic)
                        .stroke(.orange, style: StrokeStyle(
                            lineWidth: 2 + CGFloat(min(route.flights.count - 1, 3)), lineCap: .round, dash: [7, 6]
                        ))
                }
            }
            ForEach(atlas.airportIDs.compactMap { airports[$0] }) { airport in
                MapCircle(center: Self.point(airport), radius: dotRadius).foregroundStyle(.white)
            }
        }
        .mapStyle(.hybrid(elevation: .realistic))
        .onMapCameraChange(frequency: .onEnd) { dotRadius = max(500, $0.camera.distance * 0.003) }
    }

    private func panel(_ atlas: FlightAtlas) -> some View {
        List {
            Section {
                Picker("Year", selection: $year) {
                    Text("All time").tag(Int?.none)
                    ForEach(atlas.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
                }
                LabeledContent("Flights") { Text(atlas.flights, format: .number) }
                LabeledContent("Distance") { Text(verbatim: unit.format(km: atlas.km)) }
                LabeledContent("Airports") { Text(atlas.airportIDs.count, format: .number) }
                LabeledContent("Countries") { Text(atlas.countries.count, format: .number) }
            }
            Section("Routes") {
                ForEach(atlas.routes, id: \.flights.first?.id) { route in
                    LabeledContent {
                        Text(verbatim: "\(route.flights.count)×")
                    } label: {
                        Text(verbatim: "\(route.flights[0].originCode ?? "?") – \(route.flights[0].destinationCode ?? "?")")
                        if let km = route.km { Text(verbatim: unit.format(km: km)) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private static func point(_ airport: Airport) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: airport.coordinate.latitude, longitude: airport.coordinate.longitude)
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
