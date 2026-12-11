import Account
import Persistence
import ReferenceData
import SwiftData
import SwiftUI
import WingspotCore

/// Everything checked in on this iPhone, newest first, with whether it has reached the server.
struct CheckInHistoryView: View {
    @Environment(\.openCheckIn) private var openCheckIn
    @Environment(AccountStore.self) private var account
    @Environment(ReferenceDataStore.self) private var referenceData
    @AppStorage(DistanceUnit.storageKey) private var unit = DistanceUnit.kilometres
    @Query(sort: \LocalCheckIn.occurredAt, order: .reverse) private var all: [LocalCheckIn]
    /// A wide window shows the table (docs/LOGBOOK-TABLE-PLAN.md), the same width as the two-pane Feed.
    @State private var isWide = false
    @State private var search = ""
    @State private var kind: LogbookRow.Kind?
    @State private var year: Int?
    @State private var sortOrder = [KeyPathComparator(\LogbookRow.date, order: .reverse)]
    @State private var km = [UUID: Int]()
    /// The row whose check-in is open beside the table (docs/LOGBOOK-OPEN-CHECKIN-PLAN.md).
    @State private var selection: UUID?

    /// Signed in: this account's check-ins plus those made before signing in. Signed out: everything on this
    /// iPhone, because the check-ins stay here after signing out.
    private var checkIns: [LocalCheckIn] {
        guard let userID = account.userID else { return all }
        return all.filter { $0.ownerID == nil || $0.ownerID == userID }
    }

    var body: some View {
        Group {
            if checkIns.isEmpty {
                ContentUnavailableView {
                    Label("No check-ins yet", systemImage: "binoculars")
                } description: {
                    Text("Your check-ins will appear here.")
                } actions: {
                    Button("Check in") { openCheckIn() }
                        .buttonStyle(.borderedProminent)
                }
            } else if isWide {
                table
            } else {
                List {
                    Section {
                        ForEach(checkIns) { CheckInRow(checkIn: $0) }
                    } footer: {
                        if checkIns.contains(where: { $0.syncState == SyncState.rejected.rawValue }) {
                            Text("Check-ins that weren't accepted stay on this iPhone.")
                        }
                    }
                }
                .readableList()
            }
        }
        .navigationTitle("Check-in history")
        .navigationBarTitleDisplayMode(.inline)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 840 } action: { isWide = $0 }
    }

    // MARK: The table on wide windows

    private var rows: [LogbookRow] {
        checkIns.map { checkIn in
            LogbookRow(
                id: checkIn.id, kind: checkIn.kind == "flown" ? .flown : checkIn.kind == "airport" ? .airport : .spotted,
                date: checkIn.occurredAt, route: checkIn.kind == "flown" ? "\(checkIn.originCode ?? "?") → \(checkIn.destinationCode ?? "?")" : checkIn.airportCode,
                flightNumber: checkIn.flightNumber, registration: checkIn.registration,
                type: checkIn.typeICAO ?? checkIn.typeName, km: km[checkIn.id]
            )
        }
    }

    private var years: [Int] {
        Array(Set(checkIns.map { Calendar.current.component(.year, from: $0.occurredAt) })).sorted(by: >)
    }

    private var shown: [LogbookRow] {
        let first = sortOrder.first
        let key: LogbookTable.SortKey = switch first?.keyPath {
        case \LogbookRow.routeText: .route
        case \LogbookRow.flightText: .flight
        case \LogbookRow.registrationText: .registration
        case \LogbookRow.typeText: .type
        case \LogbookRow.kmValue: .distance
        default: .date
        }
        return LogbookTable.rows(
            rows, text: search, kind: kind, year: year, timeZone: .current, sortedBy: key, ascending: first?.order != .reverse
        )
    }

    private var table: some View {
        let byID = Dictionary(uniqueKeysWithValues: checkIns.map { ($0.id, $0) })
        // A check-in that the filter or search has hidden closes its pane.
        let open = selection.flatMap { id in shown.contains { $0.id == id } ? byID[id] : nil }
        return HStack(spacing: 0) {
            tableBody(byID)
            if let open {
                Divider()
                openPane(open).frame(width: 400)
            }
        }
        .searchable(text: $search, prompt: "Registration, flight, airport or type")
        .task(id: LoadKey(ids: checkIns.map(\.id), dataVersion: referenceData.database?.dataVersion)) { await loadDistances() }
    }

    /// An uploaded check-in opens in full. One that is still waiting or was not accepted has no page on the server yet.
    @ViewBuilder private func openPane(_ checkIn: LocalCheckIn) -> some View {
        NavigationStack {
            if checkIn.syncState == SyncState.synced.rawValue {
                CheckInLoaderView(id: checkIn.id)
            } else {
                List {
                    CheckInRow(checkIn: checkIn)
                    Text("This check-in opens in full once it is uploaded.").foregroundStyle(.secondary)
                }
            }
        }
        .id(checkIn.id)
        .overlay(alignment: .topTrailing) {
            Button { selection = nil } label: { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary) }
                .padding(12)
                .accessibilityLabel("Close")
        }
    }

    private func tableBody(_ byID: [UUID: LocalCheckIn]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Kind", selection: $kind) {
                    Text("All").tag(LogbookRow.Kind?.none)
                    Text("Flown").tag(LogbookRow.Kind?.some(.flown))
                    Text("Spotted").tag(LogbookRow.Kind?.some(.spotted))
                    Text("Airport").tag(LogbookRow.Kind?.some(.airport))
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
                Picker("Year", selection: $year) {
                    Text("All time").tag(Int?.none)
                    ForEach(years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
                }
                Spacer()
                Text("Check-ins: \(shown.count)")
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            Table(shown, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Date", value: \.date) { row in
                    Text(row.date, format: byID[row.id]?.timeKnown == false ? .dateTime.day().month().year() : .dateTime.day().month().year().hour().minute())
                }
                .width(min: 150, ideal: 190)
                TableColumn("Route", value: \.routeText) { Text(verbatim: $0.routeText).monospaced() }
                    .width(min: 110, ideal: 130)
                TableColumn("Flight", value: \.flightText) { Text(verbatim: $0.flightText) }
                TableColumn("Registration", value: \.registrationText) { Text(verbatim: $0.registrationText) }
                TableColumn("Type", value: \.typeText) { Text(verbatim: $0.typeText) }
                TableColumn("Distance", value: \.kmValue) { row in
                    Text(verbatim: row.km.map { unit.format(km: $0) } ?? "")
                }
                .width(min: 80, ideal: 100)
                TableColumn("Status") { row in
                    if let checkIn = byID[row.id] { CheckInRow.statusIcon(checkIn) }
                }
                .width(60)
            }
        }
    }

    private struct LoadKey: Equatable {
        let ids: [UUID]
        let dataVersion: String?
    }

    /// The shortest way of each flight, as in the atlas.
    private func loadDistances() async {
        guard let database = referenceData.database else { return }
        var points = [Int: GeoCoordinate]()
        var found = [UUID: Int]()
        for checkIn in checkIns where checkIn.kind == "flown" {
            guard let origin = checkIn.originID, let destination = checkIn.destinationID else { continue }
            for id in [origin, destination] where points[id] == nil {
                if let airport = try? await database.airport(id: id) { points[id] = airport.coordinate }
            }
            if let a = points[origin], let b = points[destination] {
                found[checkIn.id] = Int(GreatCircle.distanceKm(from: a, to: b).rounded())
            }
        }
        km = found
    }
}

/// Non-optional values for the table's sort columns; the order itself comes from `LogbookTable`.
private extension LogbookRow {
    var routeText: String { route ?? "" }
    var flightText: String { flightNumber ?? "" }
    var registrationText: String { registration ?? "" }
    var typeText: String { type ?? "" }
    var kmValue: Int { km ?? -1 }
}

struct CheckInRow: View {
    let checkIn: LocalCheckIn

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title)
                    .font(.system(.headline, design: .monospaced))
                if let detail {
                    Text(verbatim: detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(checkIn.occurredAt, format: checkIn.timeKnown == false ? .dateTime.day().month().year() : .dateTime.day().month().year().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            status
        }
        .accessibilityElement(children: .combine)
    }

    /// The registration if there is one, otherwise the type.
    var title: String {
        if checkIn.kind == "airport" { return checkIn.airportCode ?? "?" }
        if checkIn.kind == "flown" { return "\(checkIn.originCode ?? "?") → \(checkIn.destinationCode ?? "?")" }
        return checkIn.registration ?? checkIn.typeICAO ?? "?"
    }

    private var detail: String? {
        if checkIn.kind == "airport" {
            return VisitContext(rawValue: checkIn.visitContext ?? "").map { String(localized: $0.title) }
                ?? String(localized: "Airport")
        }
        if checkIn.kind == "flown" {
            let parts = [checkIn.flightNumber, checkIn.registration ?? checkIn.typeName ?? checkIn.typeICAO].compactMap { $0 }
            return parts.isEmpty ? String(localized: "Flown") : parts.joined(separator: " · ")
        }
        let type = checkIn.registration == nil ? checkIn.typeName : (checkIn.typeName ?? checkIn.typeICAO)
        let parts = [type, checkIn.airportCode].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder private var status: some View { Self.statusIcon(checkIn) }

    @ViewBuilder static func statusIcon(_ checkIn: LocalCheckIn) -> some View {
        switch SyncState(rawValue: checkIn.syncState) {
        case .synced:
            Image(systemName: "checkmark.icloud")
                .foregroundStyle(.green)
                .accessibilityLabel("Uploaded")
        case .rejected:
            Image(systemName: "exclamationmark.icloud")
                .foregroundStyle(.red)
                .accessibilityLabel("Not accepted")
        default:
            Image(systemName: "icloud.and.arrow.up")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Waiting to upload")
        }
    }
}
