import Account
import Persistence
import ReferenceData
import SwiftData
import SwiftUI
import WingspotCore

/// "Where is it now?" and the flight's page, both on Flightradar24. Nothing shows without a registration or flight number.
struct FlightradarLinks: View {
    let flightNumber: String?
    let registration: String?

    var body: some View {
        let aircraftPage = registration.flatMap(Flightradar24.aircraft)
        let flightPage = flightNumber.flatMap(Flightradar24.flight)
        if aircraftPage != nil || flightPage != nil {
            Section {
                if let aircraftPage {
                    Link(destination: aircraftPage) { Label("Where is it now?", systemImage: "arrow.up.right.square") }
                        .accessibilityHint("Opens Flightradar24, outside Wingspotted")
                }
                if let flightPage {
                    Link(destination: flightPage) { Label("Look up the flight on Flightradar24", systemImage: "arrow.up.right.square") }
                        .accessibilityHint("Opens Flightradar24, outside Wingspotted")
                }
            } footer: {
                Text("Opens Flightradar24. Wingspotted only passes the registration or flight number in the link.")
            }
        }
    }
}

/// Fills in what was left out when a flight was checked in: the registration, the aircraft type and the other details.
struct FlownEditView: View {
    let flightID: UUID
    /// The friends tagged on the flight now.
    let tags: [PersonTag]
    /// The photos the check-in already has on the server, each of which can be deleted here.
    var existingPhotos: [FeedPhoto] = []
    var onDeletePhoto: ((FeedPhoto) async -> Bool)?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CheckInSyncCoordinator.self) private var sync: CheckInSyncCoordinator?
    @Environment(AccountStore.self) private var account

    @State private var route = ""
    @State private var flightNumber = ""
    @State private var registrationInput = ""
    @State private var typeCode: String?
    @State private var typeName: String?
    @State private var cabin: CabinClass?
    @State private var seat = ""
    @State private var date = Date()
    @State private var originalDate = Date()
    @State private var loaded = false
    @State private var failed = false
    @State private var photos: [PreparedPhoto] = []
    @State private var isPreparingPhoto = false
    /// How many more photos the flight can take.
    @State private var roomForPhotos = 0
    @State private var tagged: [PersonTag] = []
    /// Existing photos marked as removed. They are deleted when the screen is saved.
    @State private var removedPhotos: Set<UUID> = []
    @State private var isSaving = false

    private var registration: Registration? { Registration(registrationInput) }
    private var hasRegistrationInput: Bool { !registrationInput.trimmingCharacters(in: .whitespaces).isEmpty }
    private var typeBinding: Binding<AircraftType?> {
        Binding(
            get: { typeCode.map { AircraftType(icaoCode: $0, manufacturer: typeName ?? $0, model: "") } },
            set: { typeCode = $0?.icaoCode; typeName = $0?.name }
        )
    }

    /// The types of your earlier flights with this flight number, not counting this one.
    private var recentTypes: [AircraftType] {
        let found = (try? CheckInStore(context: modelContext).recentTypes(
            forFlight: flightNumber, userID: account.userID, excluding: flightID
        )) ?? []
        return found.map { AircraftType(icaoCode: $0.icaoCode, manufacturer: $0.name, model: "") }
    }

    private var saveDisabled: Bool { !loaded || isSaving || isPreparingPhoto || (hasRegistrationInput && registration == nil) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Flight", value: route)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }
                Section {
                    TextField("Flight number, e.g. LH400", text: $flightNumber)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Registration, e.g. DAIMA", text: $registrationInput)
                        .font(.system(.body, design: .monospaced))
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    NavigationLink {
                        TypeSearchView(selection: typeBinding, recent: recentTypes)
                    } label: {
                        LabeledContent("Aircraft type", value: typeName ?? String(localized: "Optional"))
                    }
                    Picker("Cabin", selection: $cabin) {
                        Text("Not set").tag(CabinClass?.none)
                        ForEach(CabinClass.allCases, id: \.self) { Text($0.title).tag(CabinClass?.some($0)) }
                    }
                    TextField("Seat, e.g. 34K", text: $seat)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    WithFriendsRow(selection: $tagged)
                } header: {
                    Text("Details")
                } footer: {
                    if hasRegistrationInput, registration == nil {
                        Text("Not a valid registration yet")
                    }
                }
                if roomForPhotos > 0 || !existingPhotos.isEmpty {
                    PhotoSection(photos: $photos, isPreparing: $isPreparingPhoto, limit: roomForPhotos, existing: existingPhotos, removedExisting: $removedPhotos, removable: onDeletePhoto != nil)
                }
                Section { CheckInVisibilityPicker(checkInID: flightID) }
                FlightradarLinks(flightNumber: flightNumber, registration: registration?.value)
            }
            .pinnedButton("Save", disabled: saveDisabled) { Task { await save() } }
            .navigationTitle("Edit flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(saveDisabled)
                }
            }
            .alert("Couldn't save this check-in", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Please try again.")
            }
            .task { load() }
        }
    }

    private func load() {
        guard !loaded else { return }
        let id = flightID
        let flights = (try? modelContext.fetch(FetchDescriptor<LocalCheckIn>(predicate: #Predicate { $0.id == id }))) ?? []
        guard let flight = flights.first else { return }
        route = "\(flight.originCode ?? "?") → \(flight.destinationCode ?? "?")"
        flightNumber = flight.flightNumber ?? ""
        registrationInput = flight.registration ?? ""
        typeCode = flight.typeICAO
        typeName = flight.typeName
        cabin = flight.cabin.flatMap(CabinClass.init(rawValue:))
        seat = flight.seat ?? ""
        date = min(flight.occurredAt, Date())
        originalDate = date
        tagged = tags
        // The server's photos count too: a check-in restored on a new phone has none of its own copies here.
        roomForPhotos = max(0, CheckInStore.maxPhotos - max((try? CheckInStore(context: modelContext).photoCount(for: id)) ?? 0, existingPhotos.count))
        loaded = true
    }

    /// Deletes the photos that were marked as removed, then saves the details. If a photo can't be deleted nothing else is saved and
    /// the screen stays open, so the person can try again or cancel.
    private func save() async {
        isSaving = true
        defer { isSaving = false }
        for photo in existingPhotos where removedPhotos.contains(photo.id) {
            if await onDeletePhoto?(photo) != true {
                failed = true
                return
            }
            removedPhotos.remove(photo.id)
        }
        saveDetails()
    }

    private func saveDetails() {
        do {
            let store = CheckInStore(context: modelContext)
            try store.updateFlown(
                id: flightID, registration: registration, type: typeCode.map { .init(icaoCode: $0, name: typeName ?? $0) },
                flightNumber: flightNumber, cabin: cabin, seat: seat,
                // The time stays as it was unless another day is chosen.
                occurredAt: Calendar.current.isDate(date, inSameDayAs: originalDate) ? nil : FlightDay.moment(of: date),
                // Only sent when the choice changed, so friends tagged on another device stay.
                tagged: tagged.map(\.id) == tags.map(\.id) ? nil : tagged.map(\.id)
            )
            if !photos.isEmpty { try store.addPhotos(photos, to: flightID) }
            sync?.requestSync()
            onSaved()
            dismiss()
        } catch {
            failed = true
        }
    }
}
