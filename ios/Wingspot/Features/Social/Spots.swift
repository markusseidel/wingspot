import Account
import MapKit
import SwiftUI

/// Spotting locations: the places at an airport, one place, and the aircraft of a session.
@MainActor
@Observable
final class SpotStore {
    private let backend: any SpotBackend

    init(backend: any SpotBackend) {
        self.backend = backend
    }

    func locations(at airport: Int) async -> [SpotLocation] { (try? await backend.spotLocations(at: airport)) ?? [] }
    func detail(_ id: Int) async -> SpotDetail? { try? await backend.spotDetail(id) }
    func sightings(of visit: UUID) async -> [VisitSighting] { (try? await backend.visitSightings(visit)) ?? [] }
    func sightings(at place: Int, before: (time: Date, id: UUID)? = nil, limit: Int = 20) async -> [SpotSighting]? {
        try? await backend.spotSightings(at: place, limit: limit, before: before)
    }
    func spot(of checkIn: UUID) async -> CheckInSpot? { (try? await backend.checkInSpot(checkIn)) ?? nil }
    func add(_ spot: NewSpot) async throws -> NewSpotAnswer { try await backend.addSpot(spot) }

    /// What the signed-in person may do beyond the ordinary (`review_spots`, ...). Loaded when the profile opens.
    private(set) var permissions: [String] = []
    var canReview: Bool { permissions.contains("review_spots") }
    /// Role labels already asked for, by person. `nil` means asked and none. Views read it with `label(of:)`, and the
    /// parent loads it with `loadLabel(of:)`, because a view with nothing in it never runs its own task.
    private var labels: [UUID: String?] = [:]

    func loadPermissions() async { permissions = (try? await backend.myPermissions()) ?? [] }

    /// The label a person shows on their profile, e.g. `founder`, once loaded.
    func label(of user: UUID) -> String? { labels[user] ?? nil }

    func loadLabel(of user: UUID) async {
        guard labels[user] == nil, let found = try? await backend.staffLabel(of: user) else { return }
        labels[user] = .some(found)
    }

    func pending() async -> [PendingSpot]? { try? await backend.pendingSpots() }
    func review(_ id: Int, approve: Bool, note: String?) async -> ReviewAnswer? {
        try? await backend.reviewSpot(id, approve: approve, note: note)
    }
}

/// The small mark next to a name for people with a role label. The parent calls `SpotStore.loadLabel(of:)`.
struct StaffLabelView: View {
    let user: UUID
    @Environment(SpotStore.self) private var spots

    var body: some View {
        if spots.label(of: user) == "founder" {
            // A small pill: the star sits right next to the word, on a soft tint, so it reads as a badge and not as a list row.
            HStack(spacing: 4) {
                Image(systemName: "star.fill").imageScale(.small)
                Text("Founder")
            }
            .font(.caption.bold())
            .foregroundStyle(.tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.tint.opacity(0.15), in: Capsule())
            .fixedSize()
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The spotting locations of an airport, as a section of its page. Nothing is shown when there are none.
/// The parent loads the places, because a view with nothing in it never runs its own task.
struct AirportSpotsSection: View {
    let locations: [SpotLocation]
    /// Called after a new place was suggested, so the parent can load the list again.
    let onAdded: () -> Void

    var body: some View {
        Section {
            ForEach(locations) { place in
                NavigationLink { SpotPageView(id: place.id) } label: { SpotRow(place: place) }
            }
            NavigationLink { AddSpotView(onAdded: onAdded) } label: {
                Label("Suggest a place", systemImage: "plus.circle")
            }
        } header: {
            Text("Spotting locations")
        }
    }
}

private struct SpotRow: View {
    let place: SpotLocation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: place.name)
            if place.isPending {
                Text("Waiting for approval").font(.footnote).foregroundStyle(.secondary)
            } else if place.sessions > 0 {
                Text("Sessions: \(place.sessions)").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One spotting location: where it is, what to know before going, and how much it is used.
struct SpotPageView: View {
    let id: Int
    @Environment(SpotStore.self) private var spots
    @State private var detail: SpotDetail?
    @State private var loaded = false
    @State private var aircraft: [SpotSighting] = []
    @State private var hasMore = false
    @State private var loadingMore = false
    private let pageSize = 20

    var body: some View {
        List {
            if let detail {
                header(detail)
                numbers(detail)
                aircraftList
                tips(detail)
            } else if loaded {
                Section {
                    Label("This place isn't available.", systemImage: "mappin.slash").foregroundStyle(.secondary)
                }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .readableList()
        .navigationTitle(Text(verbatim: detail?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            detail = await spots.detail(id)
            loaded = true
            if detail != nil { await loadMore() }
        }
    }

    /// The aircraft spotted here, newest first: the first 20, then "Show more".
    @ViewBuilder private var aircraftList: some View {
        if !aircraft.isEmpty {
            Section {
                ForEach(aircraft) { sighting in
                    NavigationLink { CheckInLoaderView(id: sighting.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: sighting.title).font(.system(.body, design: .monospaced))
                            Text(verbatim: "\(sighting.person) · \(sighting.occurredAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if hasMore {
                    Button { Task { await loadMore() } } label: {
                        if loadingMore { ProgressView() } else { Text("Show more") }
                    }
                    .disabled(loadingMore)
                }
            } header: {
                Text("Aircraft spotted here").font(.headline).textCase(nil)
            }
        }
    }

    private func loadMore() async {
        loadingMore = true
        defer { loadingMore = false }
        let last = aircraft.last.map { (time: $0.occurredAt, id: $0.id) }
        guard let page = await spots.sightings(at: id, before: last, limit: pageSize) else { return }
        aircraft += page
        hasMore = page.count == pageSize
    }

    @ViewBuilder
    private func header(_ place: SpotDetail) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: place.name).font(.title3.bold())
                Text(verbatim: [place.iata, place.airport].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                if place.isPending {
                    Label("Waiting for approval. Only you can see this place.", systemImage: "clock").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            Map(initialPosition: .region(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02))),
                interactionModes: []) {
                Marker(place.name, coordinate: center)
            }
            .frame(height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .accessibilityHidden(true)
            if let url = mapsURL(place) {
                Link(destination: url) { Label("Open in Maps", systemImage: "map") }
            }
        }
    }

    private func mapsURL(_ place: SpotDetail) -> URL? {
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [
            URLQueryItem(name: "ll", value: "\(place.latitude),\(place.longitude)"),
            URLQueryItem(name: "q", value: place.name),
        ]
        return parts?.url
    }

    private func numbers(_ place: SpotDetail) -> some View {
        Section {
            LabeledContent("Sessions", value: "\(place.sessions)")
            LabeledContent("Aircraft seen", value: "\(place.aircraft)")
            LabeledContent("Your sessions", value: "\(place.mySessions)")
        } footer: {
            Text("Counts include only public check-ins and your own.")
        }
    }

    @ViewBuilder
    private func tips(_ place: SpotDetail) -> some View {
        let rows: [(LocalizedStringKey, String?)] = [
            ("About this place", place.description), ("Best time", place.bestTime), ("Facing", place.facing),
            ("Tips", place.tips), ("Good to know", place.legalNotes),
        ]
        let shown = rows.compactMap { title, text in text.flatMap { $0.isEmpty ? nil : (title, $0) } }
        if !shown.isEmpty {
            Section {
                ForEach(shown, id: \.1) { title, text in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.footnote).foregroundStyle(.secondary)
                        Text(verbatim: text)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// On a check-in page: the place of a session, and the aircraft seen during it.
/// The parent loads `spot` and `sightings`, because a view with nothing in it never runs its own task.
struct CheckInSpotSection: View {
    let spot: CheckInSpot?
    let sightings: [VisitSighting]
    let kind: String

    var body: some View {
        Group {
            if let spot {
                if let name = spot.spotName, let id = spot.spotID {
                    Section {
                        NavigationLink { SpotPageView(id: id) } label: {
                            Label {
                                Text(kind == "airport" ? "At \(name)" : "Spotted at \(name)")
                            } icon: {
                                Image(systemName: "binoculars")
                            }
                        }
                    }
                }
                if kind == "airport", !sightings.isEmpty {
                    Section {
                        ForEach(sightings) { sighting in
                            LabeledContent {
                                if sighting.timeKnown { Text(sighting.occurredAt, format: .dateTime.hour().minute()).foregroundStyle(.secondary) }
                            } label: {
                                Text(verbatim: [sighting.registration, sighting.typeICAO].compactMap { $0 }.joined(separator: " · "))
                            }
                        }
                    } header: {
                        Text("Aircraft seen").font(.headline).textCase(nil)
                    }
                }
            }
        }
    }
}
