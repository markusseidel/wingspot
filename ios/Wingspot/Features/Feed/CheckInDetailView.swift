import Account
import MapKit
import Persistence
import ReferenceData
import SwiftData
import SwiftUI
import WingspotCore

/// One check-in on its own page: who, when and what, the photos, salute, and the comments with a field to write a new one.
struct CheckInDetailView: View {
    /// The check-in as it was when the page opened. The list it comes from has the current counts, see `current`.
    let item: FeedItem
    /// The list the check-in comes from, so its counts follow. The Feed tab's list if `nil`.
    var source: FeedStore?

    @AppStorage(DistanceUnit.storageKey) private var unit = DistanceUnit.kilometres
    @Environment(AccountStore.self) private var account
    @Environment(FeedStore.self) private var feed
    @Environment(BadgeStore.self) private var badges
    @Environment(ReferenceDataStore.self) private var referenceData
    @Environment(CheckInSyncCoordinator.self) private var sync: CheckInSyncCoordinator?
    /// Your check-ins saved on this device. Only these can be edited, because the details are sent from here.
    @Query private var localCheckIns: [LocalCheckIn]
    @State private var viewing: FeedPhoto?
    /// The photo the person is asked about deleting.
    @State private var editing = false
    /// Counts taps on salute, for the haptic.
    @State private var saluteTaps = 0
    @State private var returnStart: ReturnStart?
    @State private var confirmLeave = false
    /// Taking over a friend's flight: the question when you already have it (#273).
    @State private var companion = CompanionFlow()
    /// On a copy of yours: the person it was taken from, shown as a companion.
    @State private var sourcePerson: PersonTag?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(PendingDelete.self) private var pendingDelete
    @State private var full: FeedItem?
    @State private var store: CheckInCommentStore?
    @State private var text = ""
    @FocusState private var commentFocused: Bool
    @State private var problem: AccountError?
    @State private var report: ReportTarget?
    /// Friends who can be mentioned, loaded the first time an "@" is typed.
    @State private var friends: [PersonTag] = []
    @State private var friendsLoaded = false
    @State private var mentionedPerson: MentionedPerson?
    /// Friends who added this check-in to their own logbook. Only filled for your own check-ins.
    @State private var copies: [PersonTag] = []
    /// The route of an imported KML file, for your own flights. It stays on this iPhone.
    @State private var flownRoute: FlownRoute?
    /// The longest gap between two positions of the saved route; a big one makes the flown distance an estimate (#239).
    @State private var routeGapKm = 0.0
    /// The same route, simplified, for the map.
    @State private var routeLine: [GeoCoordinate] = []
    /// Counts up when a route was saved from a file, so the page reads it again.
    @State private var routeVersion = 0
    @AppStorage(KmlSwitches.importKey) private var kmlImportOn = true
    @Environment(SpotStore.self) private var spots
    @State private var spot: CheckInSpot?
    @State private var spotSightings: [VisitSighting] = []

    private struct MentionedPerson: Identifiable, Hashable { let id: UUID }

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Check-in")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $mentionedPerson) { PersonLoaderView(id: $0.id) }
        .environment(\.openURL, OpenURLAction { url in
            // A tapped @name in a comment carries the person's id.
            guard url.scheme == "wingspot-person", let host = url.host, let id = UUID(uuidString: host) else { return .systemAction }
            mentionedPerson = MentionedPerson(id: id)
            return .handled
        })
        .task(id: "\(item.id)-\(shown.distanceKm ?? 0)-\(routeVersion)") {
            guard isOwn, item.kind == "flown" else { flownRoute = nil; return }
            let id = item.id, distance = shown.distanceKm
            let found: (route: FlownRoute, line: [GeoCoordinate], gapKm: Double)? = await Task.detached {
                guard let points = FlightTrackFiles.standard.load(id: id),
                      let route = FlightTrack.flownRoute(points, greatCircleKm: distance) else { return nil }
                return (route, FlightTrack.simplified(points, toleranceMeters: 50), FlightTrack.largestGapKm(points))
            }.value
            flownRoute = found?.route
            routeLine = found?.line ?? []
            routeGapKm = found?.gapKm ?? 0
        }
        .task {
            let created = (source ?? feed).commentStore(for: item.id)
            store = created
            async let loaded: Void = created.load()
            async let tagged: Void = (source ?? feed).reloadTags(for: item.id)
            full = await (source ?? feed).checkIn(item.id)
            if item.kind == "airport" || item.kind == "spotted" {
                spot = await spots.spot(of: item.id)
                if let spot, item.kind == "airport", let visit = spot.visitID { spotSightings = await spots.sightings(of: visit) }
            }
            if item.userID == account.userID { copies = await (source ?? feed).copies(of: item.id) }
            await loaded
            await tagged
        }
    }

    private var list: FeedStore { source ?? feed }
    private var current: FeedItem { list.items.first { $0.id == item.id } ?? item }
    /// The check-in as loaded by id, which has the airports of a flight, with the counts of the list.
    private var shown: FeedItem {
        guard let full else { return current }
        return full.updating(salutes: current.salutes, comments: current.comments, saluted: current.saluted)
    }
    private var photos: [FeedPhoto] { list.photos[item.id] ?? [] }
    private var tags: [PersonTag] { list.tags[item.id] ?? [] }
    /// The people shown as along: the tags, and on a copy of yours the person it was taken from. Only for showing; editing uses the tags.
    private var withPeople: [PersonTag] {
        guard let sourcePerson, !tags.contains(where: { $0.id == sourcePerson.id }) else { return tags }
        return [sourcePerson] + tags
    }
    private var earned: [FeedBadge] { list.badges[item.id] ?? [] }
    private var isTagged: Bool { tags.contains { $0.id == account.userID } }
    /// A friend's flight or airport visit that you are tagged on can be added to your own logbook, once.
    private var canCopy: Bool { !isOwn && isTagged && (shown.kind == "flown" || shown.kind == "airport") }
    private var inMyLogbook: Bool { localCheckIns.contains { $0.sourceID == item.id } }
    private var isOwn: Bool { item.userID == account.userID }

    /// The card for sharing your own flight, or airport visit or sighting, as a picture.
    private var shareModel: ShareCardModel? {
        let name = account.profile?.displayName ?? account.profile?.username ?? ""
        let date = shown.occurredAt.formatted(date: .abbreviated, time: .omitted)
        switch shown.kind {
        case "flown":
            guard let from = shown.originCode, let to = shown.destinationCode else { return nil }
            let details = [shown.flightNumber, shown.typeName, date].compactMap { $0 }.joined(separator: " · ")
            return ShareCardModel(
                kicker: String(localized: "Flown"), headline: "\(from) → \(to)", figure: shown.distanceKm.map { "\($0.formatted()) km" },
                caption: details, name: name, message: String(localized: "I flew \(from) → \(to) (Wingspotted).")
            )
        case "airport":
            guard let code = shown.airportCode else { return nil }
            return ShareCardModel(kicker: String(localized: "Airport"), headline: code, figure: nil, caption: date, name: name,
                                  message: String(localized: "I was at \(code) (Wingspotted)."))
        default:
            guard let what = shown.registration ?? shown.typeICAO else { return nil }
            return ShareCardModel(kicker: String(localized: "Spotted"), headline: what, figure: shown.typeName, caption: date, name: name,
                                  message: String(localized: "I spotted \(what) (Wingspotted)."))
        }
    }
    private var canEdit: Bool { isOwn && localCheckIns.contains { $0.id == item.id } }

    private func content(_ store: CheckInCommentStore) -> some View {
        List {
            summary
            if !earned.isEmpty { Section { FeedBadgesLine(badges: earned) } header: { Text("Badges earned").font(.headline).textCase(nil) } }
            if !withPeople.isEmpty { withSection }
            if shown.kind == "airport" || shown.kind == "spotted" { CheckInSpotSection(spot: spot, sightings: spotSightings, kind: shown.kind) }
            if !copies.isEmpty { copiesSection }
            if !photos.isEmpty { photoSection }
            if isOwn { PendingPhotosSection(checkInID: item.id) }
            reactions
            actions
            lookup
            commentsSection(store)
        }
        .readableList()
        .refreshable { await store.load() }
        .sheet(item: $report) { ReportSheet(target: $0) }
        .fullScreenCover(item: $viewing) { PhotoViewer(photos: photos, start: $0) }
        .confirmationDialog("Remove yourself from this check-in?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Remove me", role: .destructive) {
                Task {
                    if await list.removeMyTag(item.id) {
                        // A private check-in can no longer be seen, so the page goes.
                        if await list.checkIn(item.id) == nil {
                            list.remove(item.id)
                            if source != nil { feed.remove(item.id) }
                            dismiss()
                        }
                    } else {
                        problem = list.failure ?? .unknown
                    }
                }
            }
        }
        .sheet(item: $returnStart) { start in
            NavigationStack {
                FlownCheckInView(start: start, onDone: { returnStart = nil })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { returnStart = nil }.keyboardShortcut(.cancelAction) }
                    }
            }
        }
        .sheet(isPresented: $editing) {
            let saved: () -> Void = {
                Task {
                    await sync?.waitUntilIdle()
                    await list.refresh()
                }
            }
            if item.kind == "flown" {
                FlownEditView(flightID: item.id, tags: tags, existingPhotos: photos, onDeletePhoto: { await delete($0) }, onSaved: saved)
            } else {
                CheckInEditView(checkInID: item.id, tags: tags, existingPhotos: photos, onDeletePhoto: { await delete($0) }, onSaved: saved)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { composer(store) }
        .companionAsk(companion) { choice, ask in
            Task { await companion.choose(choice, for: ask, feed: list, context: modelContext, userID: account.userID, sync: sync) }
        }
        .task(id: item.id) {
            // A copy of yours says whose flight it came from, with the friends who were along.
            sourcePerson = isOwn ? await list.source(of: item.id) : nil
        }
        .alert("Couldn't complete this", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            if let problem { Text(problem.message) }
        }
    }

    // MARK: - The check-in

    private var summary: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if isOwn {
                    Text("You").font(.subheadline.bold())
                } else {
                    NavigationLink { PersonLoaderView(id: shown.userID) } label: {
                        Text(verbatim: shown.displayName ?? shown.username).font(.subheadline.bold())
                    }
                }
                Label(kindTitle, systemImage: kindSymbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: title)
                    .font(.system(.largeTitle, design: .monospaced, weight: .semibold))
                Text(shown.occurredAt, format: shown.timeKnown ? .dateTime.day().month(.wide).year().hour().minute() : .dateTime.day().month(.wide).year())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            // The separator would start under the label's text ("Flown"), not at the left edge (#485).
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            if let airportID = shown.airportID, shown.kind == "airport" {
                NavigationLink { AirportPageView(airportID: airportID) } label: {
                    Label("Airport page", systemImage: "building.columns")
                }
            }
            if shown.kind == "flown" {
                if let origin = shown.originID, let destination = shown.destinationID {
                    NavigationLink { AirportPageView(airportID: origin) } label: {
                        LabeledContent("From", value: shown.originCode ?? "?")
                    }
                    NavigationLink { AirportPageView(airportID: destination) } label: {
                        LabeledContent("To", value: shown.destinationCode ?? "?")
                    }
                }
                if let number = shown.flightNumber { LabeledContent("Flight", value: number) }
                if let cabin = shown.cabin.flatMap(CabinClass.init(rawValue:)) { LabeledContent("Cabin", value: String(localized: cabin.title)) }
                if let seat = shown.seat { LabeledContent("Seat", value: seat) }
                if let km = shown.distanceKm { LabeledContent("Distance", value: unit.format(km: km)) }
                // The route from an imported KML file stays on this iPhone, so only your own flights have one.
                if let route = flownRoute {
                    let estimated = routeGapKm >= FlightTrack.estimatedGapKm
                    LabeledContent(estimated ? "Flown distance (estimated)" : "Flown distance", value: unit.format(km: route.flownKm))
                    if route.extraKm > 0 {
                        LabeledContent("More than the direct way", value: "+\(unit.format(km: route.extraKm)) (+\(route.percent) %)")
                    }
                    if estimated {
                        Text("The route has a gap of \(unit.format(km: Int(routeGapKm.rounded()))). The flown distance is an estimate, a little too short.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    if routeLine.count >= 2 { FlownRouteMap(line: routeLine) }
                    Text("From your Flightradar24 file. The route stays on this iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                // Adds the route of a KML file to this flight, for flights saved without one.
                if isOwn, kmlImportOn {
                    RouteFromFileButton(
                        flightID: item.id, originCode: shown.originCode, destinationCode: shown.destinationCode,
                        occurredAt: shown.occurredAt, hasRoute: flownRoute != nil, onSaved: { routeVersion += 1 }
                    )
                    if flownRoute == nil {
                        Text("A KML file of a flight is read on this iPhone. The file and its route are never uploaded.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let registration = shown.registration {
                NavigationLink { RegistrationPageView(registration: registration) } label: {
                    LabeledContent("Aircraft", value: registration)
                }
            }
            if let type = shown.typeICAO {
                NavigationLink { TypePageView(typeCode: type) } label: {
                    LabeledContent("Type", value: shown.typeName ?? type)
                }
            }
            if shown.kind == "spotted", let airport = shown.airportCode, let airportID = shown.airportID {
                NavigationLink { AirportPageView(airportID: airportID) } label: {
                    LabeledContent("Airport", value: airport)
                }
            }
        }
    }

    /// The friends who were along, one row each, so a tap opens exactly one of them.
    private var withSection: some View {
        Section {
            ForEach(withPeople) { person in
                if person.id == account.userID {
                    friendRow(String(localized: "You"), id: person.id)
                } else {
                    NavigationLink { PersonLoaderView(id: person.id) } label: { friendRow(person.name, id: person.id) }
                }
            }
        } header: {
            Text("With").font(.headline).textCase(nil)
        }
    }

    /// The friends who added your flight or visit to their own logbook.
    private var copiesSection: some View {
        Section {
            ForEach(copies) { person in
                NavigationLink { PersonLoaderView(id: person.id) } label: { friendRow(person.name, id: person.id) }
            }
        } header: {
            Text("In their logbook").font(.headline).textCase(nil)
        } footer: {
            Text("These friends added this to their own check-ins.")
        }
    }

    private func friendRow(_ name: String, id: UUID) -> some View {
        HStack(spacing: 12) {
            AvatarView(id: id, name: name, size: 40)
            Text(verbatim: name).font(.body)
        }
        .padding(.vertical, 4)
    }

    /// The comment goes from the list at once; the real delete runs after a few seconds unless Undo is tapped (#437).
    private func deleteCommentWithUndo(_ comment: CheckInComment, _ store: CheckInCommentStore) {
        let held = store.hold(comment)
        pendingDelete.start(message: "Comment deleted", commit: {
            if await store.delete(comment) { return }
            if let held { store.restore(held) }
            pendingDelete.fail("Couldn't delete this comment")
        }, undo: { if let held { store.restore(held) } })
    }

    /// The page closes at once and the check-in goes from the lists; the real delete runs after a few seconds unless Undo is
    /// tapped (#437).
    private func deleteWithUndo() {
        let lists = source == nil ? [list] : [list, feed]
        CheckInDeletion.startUndoable(item.id, lists: lists, pending: pendingDelete, badges: badges, context: modelContext)
        dismiss()
    }

    /// The photo goes from the page at once; the real delete runs after a few seconds unless Undo is tapped (#437).
    /// The edit screens do it their own way: they delete the photos they were told to drop when they are saved.
    private func deletePhotoWithUndo(_ photo: FeedPhoto) {
        let lists = source == nil ? [list] : [list, feed]
        let held = lists.map { ($0, $0.holdPhoto(photo)) }
        let putBack = { for (one, kept) in held { if let kept { one.restorePhoto(kept) } } }
        pendingDelete.start(message: "Photo deleted", commit: {
            if await list.deletePhoto(photo) {
                if source != nil { feed.forget(photo) }
                try? CheckInStore(context: modelContext).removePhoto(id: photo.id)
                return
            }
            putBack()
            pendingDelete.fail("Couldn't delete this photo")
        }, undo: putBack)
    }

    /// Deletes one photo on the server, then takes it out of the lists and out of this device's copy, so the room for photos is
    /// counted right and nothing is uploaded again. The check-in stays, also when it was the last photo.
    @discardableResult
    private func delete(_ photo: FeedPhoto) async -> Bool {
        if await list.deletePhoto(photo) {
            if source != nil { feed.forget(photo) }
            try? CheckInStore(context: modelContext).removePhoto(id: photo.id)
            return true
        }
        problem = list.failure ?? .unknown
        return false
    }

    private var photoSection: some View {
        Section {
            ForEach(photos) { photo in
                CachedImage(photo: photo) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .failure:
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("Photo")
                .accessibilityAddTraits(.isButton)
                .contentShape(RoundedRectangle(cornerRadius: 10))
                .hoverEffect()
                .onTapGesture { viewing = photo }
                .contextMenu {
                    if isOwn {
                        Button("Delete photo", systemImage: "trash", role: .destructive) { deletePhotoWithUndo(photo) }
                    } else {
                        Button("Report photo", systemImage: "flag") {
                            report = ReportTarget(kind: .photo, id: photo.id, subject: "this photo")
                        }
                    }
                }
            }
        }
    }

    private var reactions: some View {
        Section {
            Button {
                saluteTaps += 1
                Task { await list.toggleSalute(shown.id) }
            } label: {
                Label("\(current.salutes)", systemImage: current.saluted ? "hands.clap.fill" : "hands.clap")
            }
            .sensoryFeedback(.selection, trigger: saluteTaps)
            .accessibilityLabel(current.saluted ? "Remove your salute. Salutes: \(current.salutes)" : "Salute. Salutes: \(current.salutes)")
        }
    }

    /// Edit and look up your own flight, or report someone else's check-in.
    @ViewBuilder private var actions: some View {
        if isOwn {
            Section {
                if canEdit {
                    Button("Edit details", systemImage: "pencil") { editing = true }
                }
                if shown.kind == "flown", shown.originID != nil, shown.destinationID != nil {
                    Button("Return flight", systemImage: "arrow.uturn.backward") { Task { await prepareReturn() } }
                }
                if let card = shareModel { ShareCardButton(model: card) }
                Button("Delete", systemImage: "trash", role: .destructive) { deleteWithUndo() }
            }
            Section { CheckInVisibilityPicker(checkInID: item.id) }
        } else {
            if canCopy {
                Section {
                    if inMyLogbook {
                        Label("In your logbook", systemImage: "checkmark.circle")
                    } else {
                        Button("Add to my logbook", systemImage: "plus.circle") {
                            Task { await companion.accept(shown, feed: list, context: modelContext, userID: account.userID, sync: sync) }
                        }
                    }
                } footer: {
                    if !inMyLogbook { Text("Adds it to your own check-ins, so it counts for your statistics and badges.") }
                }
            }
            if isTagged {
                Section {
                    Button("Remove me from this check-in", systemImage: "person.crop.circle.badge.minus") { confirmLeave = true }
                } footer: {
                    Text("You won't be tagged on it again, and you won't see it any more unless it is public.")
                }
            }
            Section {
                Button("Report", systemImage: "flag") {
                    report = ReportTarget(kind: .checkin, id: shown.id, subject: "this check-in")
                }
            }
        }
    }

    /// Your own flights and sightings only: a link on someone else's check-in would point to where they are.
    @ViewBuilder private var lookup: some View {
        if isOwn && (shown.kind == "flown" || shown.kind == "spotted") {
            FlightradarLinks(flightNumber: shown.kind == "flown" ? shown.flightNumber : nil, registration: shown.registration)
        }
    }

    private var kindTitle: LocalizedStringKey {
        switch shown.kind {
        case "flown": "Flown"
        case "airport": "Airport"
        default: "Spotted"
        }
    }

    private var kindSymbol: String {
        switch shown.kind {
        case "flown": "airplane"
        case "airport": "building.columns"
        default: "binoculars"
        }
    }

    /// The registration if there is one, otherwise the type. A flight shows its route.
    private var title: String {
        switch shown.kind {
        case "airport": return shown.airportCode ?? "?"
        case "flown": return "\(shown.originCode ?? "?") → \(shown.destinationCode ?? "?")"
        default: return shown.registration ?? shown.typeICAO ?? "?"
        }
    }

    private func commentsSection(_ store: CheckInCommentStore) -> some View {
        Section {
            if store.isLoading, !store.hasLoaded {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            } else if let failure = store.failure, !store.hasLoaded {
                Text(failure.message).foregroundStyle(.secondary)
            } else if store.comments.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                    Text("No comments yet").font(.headline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .accessibilityElement(children: .combine)
            }
            ForEach(store.comments) { comment in
                let name = comment.displayName ?? comment.username
                HStack(alignment: .top, spacing: 12) {
                    AvatarView(id: comment.userID, name: name, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: name).font(.headline)
                            Spacer()
                            Text(comment.createdAt, format: .relative(presentation: .named))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text(commentText(comment, extra: store.extras[comment.id])).font(.body)
                        commentActions(comment, store: store)
                    }
                }
                .padding(.vertical, 8)
                .swipeActions {
                    // Your own comments, and any comment under your own check-in.
                    if comment.userID == account.userID || item.userID == account.userID {
                        Button("Delete", role: .destructive) { deleteCommentWithUndo(comment, store) }
                    }
                    if comment.userID != account.userID {
                        Button("Report") {
                            report = ReportTarget(kind: .comment, id: comment.id, subject: "this comment")
                        }
                        .tint(.orange)
                    }
                }
            }
        } header: {
            HStack {
                Text("Comments")
                if !store.comments.isEmpty { Text("\(store.comments.count)").foregroundStyle(.secondary) }
            }
            .font(.headline)
            .textCase(nil)
        }
    }

    /// The comment text, with each mentioned @name in the accent colour as a link to that person.
    private func commentText(_ comment: CheckInComment, extra: CommentExtra?) -> AttributedString {
        var result = AttributedString(comment.body)
        guard let mentions = extra?.mentions, !mentions.isEmpty else { return result }
        let byName = Dictionary(mentions.map { ($0.username, $0.id) }, uniquingKeysWith: { first, _ in first })
        for found in CommentText.mentionRanges(in: comment.body, usernames: Array(byName.keys)) {
            guard let range = Range(found.range, in: result), let id = byName[found.username],
                  let link = URL(string: "wingspot-person://\(id.uuidString.lowercased())") else { continue }
            result[range].link = link
            result[range].foregroundColor = .accentColor
            result[range].font = .body.weight(.semibold)
        }
        return result
    }

    /// Reply and salute under a comment.
    private func commentActions(_ comment: CheckInComment, store: CheckInCommentStore) -> some View {
        let extra = store.extras[comment.id] ?? CommentExtra()
        return HStack(spacing: 16) {
            if comment.userID != account.userID {
                Button {
                    text = CommentText.replying(to: comment.username, in: text)
                    commentFocused = true
                } label: {
                    Text("Reply").frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Reply to \(comment.displayName ?? comment.username)"))
            }
            Button {
                Task { await store.toggleSalute(comment) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: extra.saluted ? "hands.clap.fill" : "hands.clap")
                    if extra.salutes > 0 { Text("\(extra.salutes)") }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(extra.saluted ? Text("Take back salute") : Text("Salute comment"))
            .accessibilityValue(Text("\(extra.salutes)"))
            Spacer(minLength: 0)
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.borderless)
        .padding(.top, 2)
    }

    /// Friends that fit what is being typed after an "@", for the strip above the field.
    private var mentionSuggestions: [PersonTag] {
        guard let prefix = CommentText.activePrefix(in: text) else { return [] }
        return friends
            .filter { $0.id != account.userID }
            .filter { prefix.isEmpty || $0.username.lowercased().hasPrefix(prefix) || $0.name.lowercased().contains(prefix) }
            .prefix(10).map { $0 }
    }

    private func mentionStrip(_ people: [PersonTag]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(people) { person in
                    Button {
                        text = CommentText.completing(text, with: person.username)
                    } label: {
                        HStack(spacing: 8) {
                            AvatarView(id: person.id, name: person.name, size: 24)
                            Text(verbatim: person.name).font(.subheadline)
                        }
                        .padding(.vertical, 4)
                        .padding(.leading, 8)
                        .padding(.trailing, 12)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
    }

    private func composer(_ store: CheckInCommentStore) -> some View {
        VStack(spacing: 0) {
            let people = mentionSuggestions
            if !people.isEmpty { mentionStrip(people) }
            composerField(store)
        }
        .background(.bar)
        .onChange(of: text) {
            guard !friendsLoaded, CommentText.activePrefix(in: text) != nil else { return }
            friendsLoaded = true
            Task { friends = await list.taggableFriends() }
        }
    }

    private func composerField(_ store: CheckInCommentStore) -> some View {
        let canSend = CheckInCommentStore.isSendable(text) && !store.isSending
        return HStack(alignment: .bottom, spacing: 8) {
            TextField("Write a comment…", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .font(.body)
                .focused($commentFocused)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Button {
                send(store)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(canSend ? Color.accentColor : Color.gray.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Send")
            .disabled(!canSend)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Opens the flight form for the way back: this flight's route the other way round, on the same day.
    private func prepareReturn() async {
        guard let database = referenceData.database, let from = shown.originID, let to = shown.destinationID,
              let origin = try? await database.airport(id: from), let destination = try? await database.airport(id: to)
        else {
            problem = .unknown
            return
        }
        returnStart = ReturnStart(
            origin: destination, destination: origin, date: min(shown.occurredAt, Date()),
            cabin: shown.cabin.flatMap(CabinClass.init(rawValue:)), tagged: tags.filter { $0.id != account.userID }
        )
    }

    private func send(_ store: CheckInCommentStore) {
        let draft = text
        Task {
            do {
                try await store.send(draft)
                text = ""
                commentFocused = false
            } catch {
                problem = (error as? AccountError) ?? .unknown
            }
        }
    }
}

/// The route on a plain background, without a map. The longitudes are unwrapped, so a flight over the date line is one line.
private struct FlownRouteDrawing: View {
    let line: [GeoCoordinate]

    var body: some View {
        Canvas { canvas, size in
            let track = FlightTrack.unwrapped(line)
            guard let first = track.first, let last = track.last, let box = FlightTrack.boundingBox(track) else { return }
            let minLongitude = track.map(\.longitude).min() ?? 0
            let maxLongitude = track.map(\.longitude).max() ?? 0
            let squeeze = max(cos((box.minLatitude + box.maxLatitude) / 2 * .pi / 180), 0.2)
            let width = max((maxLongitude - minLongitude) * squeeze, 0.01)
            let height = max(box.maxLatitude - box.minLatitude, 0.01)
            let scale = min((size.width - 48) / width, (size.height - 48) / height)
            let left = (size.width - width * scale) / 2
            let top = (size.height - height * scale) / 2
            func place(_ point: GeoCoordinate) -> CGPoint {
                CGPoint(x: left + (point.longitude - minLongitude) * squeeze * scale, y: top + (box.maxLatitude - point.latitude) * scale)
            }
            var path = Path()
            path.addLines(track.map(place))
            canvas.stroke(path, with: .color(.accentColor), lineWidth: 3)
            func dot(_ point: GeoCoordinate, _ color: Color) {
                let centre = place(point)
                canvas.fill(Path(ellipseIn: CGRect(x: centre.x - 6, y: centre.y - 6, width: 12, height: 12)), with: .color(color))
            }
            dot(first, .green)
            dot(last, .accentColor)
        }
        .background(Color(.secondarySystemBackground))
    }
}

/// The route on a map that can be moved and zoomed, with a button that brings the whole route back.
private struct FlownRouteFullScreen: View {
    let route: FlownRouteMap

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { box in
                // The size can be zero or still changing while the cover opens, and the map's start is worked out once
                // from it, so the map waits for a real size and starts again when the size changes.
                if box.size.width > 100, box.size.height > 100 {
                    FlownRouteBigMap(route: route, size: box.size)
                        .id("\(box.size.width)x\(box.size.height)")
                }
            }
            .background(Color(.secondarySystemBackground).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Apple's map cannot zoom out as far on a tall screen as on a short card: a phone-sized view shows about 90° of longitude,
/// a card about 125°. So the first time the map has settled on the whole route, it is checked: if it shows less than the
/// route needs, both ends are cut off, and the route is drawn large instead, without a map (#447).
private struct FlownRouteBigMap: View {
    let route: FlownRouteMap
    let size: CGSize

    @State private var position: MapCameraPosition
    @State private var checked = false
    @State private var cutOff = false

    init(route: FlownRouteMap, size: CGSize) {
        self.route = route
        self.size = size
        _position = State(initialValue: route.wholeRoute(in: size))
    }

    var body: some View {
        if cutOff {
            FlownRouteDrawing(line: route.line)
        } else {
            route.map(position: $position, interactionModes: [.pan, .zoom])
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom) {
                    Button("Whole route") { withAnimation { position = route.wholeRoute(in: size) } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding()
                }
                .onMapCameraChange(frequency: .onEnd) { camera in
                    // Only the first stop counts: later ones come from the person moving and zooming the map.
                    guard !checked else { return }
                    checked = true
                    // 14 points of room is the least that keeps a marker whole.
                    cutOff = camera.rect.size.width < route.wholeRect(in: size, margin: 14).size.width * 0.99
                }
        }
    }
}

/// The flown route of an imported flight: the simplified line with a start and an end marker, zoomed to fit the route.
/// The small map only shows; it does not move, so it does not fight the page's scrolling. A tap opens the big map (#421).
/// A route too wide for Apple's map is drawn by itself on a plain background, so both ends always show.
private struct FlownRouteMap: View {
    /// The simplified route with unwrapped longitudes, so a flight over the date line is one continuous line.
    let line: [GeoCoordinate]
    /// The markers have no label of their own. A `String` keeps the empty text out of the string catalog.
    private let noTitle: String = ""

    @State private var isFullScreen = false

    var body: some View {
        Button { isFullScreen = true } label: {
            GeometryReader { box in
                if FlightTrack.fitsMap(line, width: box.size.width, height: box.size.height) {
                    map(position: .constant(wholeRoute(in: box.size)), interactionModes: [])
                } else {
                    VStack(spacing: 0) {
                        FlownRouteDrawing(line: line)
                        Text("Too long for the small map. Tap to open it larger.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemBackground))
                    }
                }
            }
                .allowsHitTesting(false)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    Text("Full screen")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.regularMaterial, in: .rect(cornerRadius: 8))
                        .padding(8)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("Map of the flown route"))
        .accessibilityHint(Text("Full screen"))
        .accessibilityAction { isFullScreen = true }
        .fullScreenCover(isPresented: $isFullScreen) { FlownRouteFullScreen(route: self) }
    }

    /// The whole route with 24 points of room on each side of a map this big, for the start position and the "Whole route" button.
    func wholeRoute(in size: CGSize) -> MapCameraPosition { .rect(wholeRect(in: size, margin: 24)) }

    /// The box of the whole route with `margin` points of room on each side of a map this big.
    func wholeRect(in size: CGSize, margin: CGFloat) -> MKMapRect { Self.rect(for: line, in: size, margin: margin) }

    func map(position: Binding<MapCameraPosition>, interactionModes: MapInteractionModes) -> some View {
        let first = line.first.map(Self.coordinate), last = line.last.map(Self.coordinate)
        return Map(position: position, interactionModes: interactionModes) {
            ForEach(Array(Self.segments(of: line).enumerated()), id: \.offset) { _, segment in
                MapPolyline(coordinates: segment)
                    .stroke(.tint, lineWidth: 3)
            }
            if let first {
                Marker(noTitle, systemImage: "airplane.departure", coordinate: first).tint(.green)
            }
            if let last {
                // Arrival in the app's orange, not red: red is kept for errors and deleting (docs/UX-RULES-AUDIT.md rule 13).
                Marker(noTitle, systemImage: "airplane.arrival", coordinate: last).tint(Color.accentColor)
            }
        }
    }

    /// A position with its longitude brought back into -180...180.
    private static func coordinate(_ point: GeoCoordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: wrapped(point.longitude))
    }

    private static func wrapped(_ longitude: Double) -> Double {
        var value = longitude
        while value > 180 { value -= 360 }
        while value < -180 { value += 360 }
        return value
    }

    /// The line cut at the 180° meridian, each piece in -180...180, so MapKit draws a flight over the date line the
    /// short way instead of one straight line around the world.
    static func segments(of line: [GeoCoordinate]) -> [[CLLocationCoordinate2D]] {
        guard var previous = line.first else { return [] }
        var pieces = [[Self.coordinate(previous)]]
        func world(_ longitude: Double) -> Int { Int(((longitude + 180) / 360).rounded(.down)) }
        for point in line.dropFirst() {
            var from = previous
            // Each time the line enters another copy of the world, end the piece at the meridian and start the next there.
            while world(from.longitude) != world(point.longitude) {
                let rising = world(point.longitude) > world(from.longitude)
                let edge = Double(world(from.longitude) + (rising ? 1 : 0)) * 360 - 180
                let share = (edge - from.longitude) / (point.longitude - from.longitude)
                let latitude = from.latitude + (point.latitude - from.latitude) * share
                pieces[pieces.count - 1].append(CLLocationCoordinate2D(latitude: latitude, longitude: rising ? 180 : -180))
                pieces.append([CLLocationCoordinate2D(latitude: latitude, longitude: rising ? -180 : 180)])
                from = GeoCoordinate(latitude: latitude, longitude: edge + (rising ? 1e-9 : -1e-9))
            }
            pieces[pieces.count - 1].append(Self.coordinate(point))
            previous = point
        }
        return pieces
    }

    /// The box around the route with some room. It is worked out from the unwrapped longitudes, so a route over the date
    /// line gets a box that spans the meridian instead of one that covers the whole world.
    private static func rect(for line: [GeoCoordinate], in view: CGSize, margin: CGFloat) -> MKMapRect {
        guard let minLongitude = line.map(\.longitude).min(), let maxLongitude = line.map(\.longitude).max(),
              let minLatitude = line.map(\.latitude).min(), let maxLatitude = line.map(\.latitude).max() else { return .world }
        let size = MKMapSize.world
        func x(_ longitude: Double) -> Double { (longitude + 180) / 360 * size.width }
        let top = MKMapPoint(CLLocationCoordinate2D(latitude: min(maxLatitude, 85), longitude: 0)).y
        let bottom = MKMapPoint(CLLocationCoordinate2D(latitude: max(minLatitude, -85), longitude: 0)).y
        var left = x(minLongitude)
        let width = x(maxLongitude) - left
        while left >= size.width { left -= size.width }
        while left < 0 { left += size.width }
        let rect = MKMapRect(x: left, y: top, width: max(width, 1), height: max(bottom - top, 1))
        // `margin` points on each side, on whichever side limits the fit.
        let perPoint = max(rect.width / max(view.width - 2 * margin, 1), rect.height / max(view.height - 2 * margin, 1))
        let room = perPoint * margin + 2_000
        var origin = rect.origin.x - room
        while origin < 0 { origin += size.width }
        return MKMapRect(x: origin, y: max(0, rect.origin.y - room), width: min(rect.width + 2 * room, size.width), height: rect.height + 2 * room)
    }
}

/// Photos saved on this iPhone that have not gone up yet, so a photo added in the edit screen is there at once and does not look lost.
/// A tile disappears when the photo is uploaded: the page then lists it with the others.
private struct PendingPhotosSection: View {
    @Query private var pending: [LocalPhoto]

    init(checkInID: UUID) {
        let waiting = SyncState.pending.rawValue
        _pending = Query(filter: #Predicate<LocalPhoto> { $0.checkInID == checkInID && $0.syncState == waiting },
                         sort: \.createdAt)
    }

    var body: some View {
        if !pending.isEmpty {
            Section {
                ForEach(pending) { photo in
                    ZStack {
                        if let image = UIImage(data: photo.jpeg) {
                            Image(uiImage: image).resizable().scaledToFit().opacity(0.6)
                        }
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("Uploading…").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Photo, uploading")
                }
            }
        }
    }
}
