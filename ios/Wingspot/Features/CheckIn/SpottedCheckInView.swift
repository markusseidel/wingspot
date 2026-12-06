import Account
import Persistence
import PhotosUI
import ReferenceData
import SwiftData
import SwiftUI
import WingspotCore

/// The Spotted check-in (concept §4.1). Works fully offline: everything is saved on the device first.
struct SpottedCheckInView: View {
    let onDone: () -> Void

    @Environment(ReferenceDataStore.self) private var referenceData
    @Environment(\.modelContext) private var modelContext
    @Environment(AccountStore.self) private var account
    @Environment(CheckInSyncCoordinator.self) private var sync: CheckInSyncCoordinator?

    @State private var input = ""
    @State private var type: AircraftType?
    @State private var airport: Airport?
    @State private var airportWasChosen = false
    @State private var position: GeoCoordinate?
    @State private var result: SpottedResult?
    @State private var saveFailed = false
    @State private var photos: [PreparedPhoto] = []
    @State private var isPreparingPhoto = false
    @FocusState private var isFocused: Bool
    @Environment(SpotSessionStore.self) private var sessions
    @State private var spot: SpotLocation?
    @State private var spotsLoaded = false
    @State private var spotPlaces: [SpotLocation] = []
    /// The switch under the spotting location: start a session here (#493).
    @State private var startSession = true
    /// When it happened: now, or a day in the past (#312).
    @State private var when = WhenChoice.now

    private var registration: Registration? { Registration(input) }
    private var hasInput: Bool { !input.trimmingCharacters(in: .whitespaces).isEmpty }
    private var canSave: Bool { hasInput ? registration != nil : type != nil }

    var body: some View {
        Group {
            if let result {
                CheckInResultView(result: result, airportID: airport?.id, onAnother: reset, onDone: onDone)
            } else {
                form
            }
        }
        .navigationTitle("Spotted")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(result != nil)
        .task { position = await LocationProvider.currentPosition() }
        .task {
            // During a session the airport is the session's.
            if let session = sessions.session, !airportWasChosen, let database = referenceData.database {
                airport = try? await database.airport(id: session.airportID)
                airportWasChosen = true
            }
        }
        .task(id: NearestKey(position: position, dataVersion: referenceData.database?.dataVersion)) {
            await suggestAirport()
        }
        .alert("Couldn't save this check-in", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again.")
        }
    }

    private var form: some View {
        Form {
            SpotSessionRow()
            Section {
                TextField("Registration, e.g. DAIMA", text: $input)
                    .font(.system(.title2, design: .monospaced))
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($isFocused)
            } footer: {
                status
            }

            Section {
                NavigationLink {
                    TypeSearchView(selection: $type)
                } label: {
                    LabeledContent("Aircraft type", value: type?.name ?? String(localized: "Optional"))
                }
                NavigationLink {
                    AirportSearchView(selection: Binding(
                        get: { airport },
                        set: { airport = $0; airportWasChosen = true }
                    ))
                } label: {
                    LabeledContent("Airport", value: airport.map { "\($0.code) · \($0.name)" } ?? String(localized: "None"))
                }
                SightingSpotRow(places: spotPlaces, inSession: joiningSession, choice: $spot)
                if spot != nil, !joiningSession {
                    Toggle("Start a spotting session here", isOn: $startSession)
                }
            } footer: {
                if referenceData.database == nil {
                    if referenceData.isUpdating {
                        Text("Downloading aircraft and airport data.")
                    } else {
                        Text("Aircraft and airport search needs one download while online. You can still check in by registration.")
                    }
                }
            }

            WhenSection(choice: $when, photos: photos, visit: sessionVisitChoice)

            PhotoSection(photos: $photos, isPreparing: $isPreparingPhoto)
        }
        .sightingSpots(airportID: airport?.id, places: $spotPlaces, choice: $spot, loaded: $spotsLoaded)
        .pinnedButton("Check in", disabled: !canSave || isPreparingPhoto, action: save)
        .onAppear {
            isFocused = true
            if let visit = sessionVisitChoice { when = visit }
        }
    }

    /// The sighting joins the running session: it is at the session's airport, or no airport was chosen.
    private var joiningSession: Bool {
        guard let session = sessions.session else { return false }
        return airport == nil || airport?.id == session.airportID
    }

    /// During a session at a backdated visit, a sighting starts with the visit's date and time.
    private var sessionVisitChoice: WhenChoice? {
        guard let session = sessions.session, let moment = session.visitMoment else { return nil }
        return .existing(moment, timeKnown: session.visitTimeKnown ?? true)
    }

    @ViewBuilder private var status: some View {
        if let registration {
            Label {
                Text(registration.value).font(.system(.body, design: .monospaced).bold())
                    + Text(verbatim: "  ·  \(Self.countryName(registration.countryCode))")
            } icon: {
                Text(Self.flag(registration.countryCode))
            }
            .accessibilityLabel("\(registration.value), registered in \(Self.countryName(registration.countryCode))")
        } else if hasInput {
            Text("Not a valid registration yet")
        } else {
            Text("Enter a registration, or choose a type if you couldn't read it.")
        }
    }

    private func save() {
        let plan = SpotSessionPlan.decide(sessionAirportID: sessions.session?.airportID, airportID: airport?.id, spotID: spot?.id, startSession: startSession)
        do {
            let moment = when.moment()
            if plan.endsCurrent { sessions.end() }
            var visitID = plan == .join ? sessions.session?.visitID : nil
            // A new session starts with the visit at this location; the sighting is linked to it like the ones that follow.
            if plan.startsNew, let airport, let spot {
                let visit = try CheckInStore(context: modelContext).saveAirport(
                    AirportDraft(airportID: airport.id, code: airport.code, position: position, spotID: spot.id, spotName: spot.name),
                    ownerID: account.userID, at: moment.date, timeKnown: moment.timeKnown
                )
                sessions.start(.init(visitID: visit.id, spotID: spot.id, spotName: spot.name, airportID: airport.id, code: airport.code, startedAt: Date(),
                    visitMoment: when.isNow ? nil : moment.date, visitTimeKnown: when.isNow ? nil : moment.timeKnown))
                visitID = visit.id
            }
            let draft = SpottedDraft(
                registration: registration,
                type: type.map { .init(icaoCode: $0.icaoCode, name: $0.name) },
                place: airport.map { .init(airportID: $0.id, code: $0.code) },
                position: position, photos: photos, visitID: visitID,
                spotID: visitID == nil ? spot?.id : nil, spotName: visitID == nil ? spot?.name : nil
            )
            result = try CheckInStore(context: modelContext).saveSpotted(draft, ownerID: account.userID, at: moment.date, timeKnown: moment.timeKnown)
            if visitID != nil { sessions.addAircraft() }
            // Saved on the device first. This sends it when signed in and online, and otherwise it waits.
            sync?.requestSync()
        } catch {
            saveFailed = true
        }
    }

    /// Starts the next check-in and keeps the airport, because spotters log several planes in one place.
    private func reset() {
        input = ""
        type = nil
        photos = []
        result = nil
        spot = nil
    }

    private func suggestAirport() async {
        guard !airportWasChosen, let position, let database = referenceData.database else { return }
        airport = try? await database.nearestAirport(to: position)
    }

    private struct NearestKey: Hashable {
        let position: GeoCoordinate?
        let dataVersion: String?
    }

    private static func countryName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    private static func flag(_ code: String) -> String {
        code.unicodeScalars
            .compactMap { Unicode.Scalar(127_397 + $0.value) }
            .map(String.init)
            .joined()
    }
}

#Preview {
    NavigationStack { SpottedCheckInView(onDone: {}) }
        .environment(ReferenceDataStore(database: nil))
        .modelContainer(for: LocalCheckIn.self, inMemory: true)
}
