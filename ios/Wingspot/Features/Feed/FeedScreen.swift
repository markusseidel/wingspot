import Account
import Persistence
import SwiftData
import SwiftUI
import WingspotCore

/// The Feed tab: your check-ins and those of the people you follow, newest first.
struct FeedScreen: View {
    @Environment(\.openProfileTab) private var openProfileTab
    @Environment(AccountStore.self) private var account
    @Environment(FeedStore.self) private var feed
    @Environment(BadgeStore.self) private var badges
    @Environment(AnnouncementStore.self) private var announcements
    @Environment(InboxStore.self) private var inbox
    @Environment(\.scenePhase) private var scenePhase
    @State private var commentsFor: FeedItem?
    @State private var detail: DetailPage?
    @State private var isWide = false
    @AppStorage("feedSort") private var sortChoice = FeedSort.created.rawValue
    @State private var report: ReportTarget?
    @Environment(TermsStore.self) private var terms
    @Environment(PushRouter.self) private var router
    @State private var personToOpen: OpenPerson?
    /// The list of suggested places, opened from a notification for people who review them.
    @State private var showPlaceReview = false
    @Environment(CheckInSyncCoordinator.self) private var sync: CheckInSyncCoordinator?
    /// The check-ins saved on this device. Only these can be edited, because the details are sent from here.
    @Query private var localCheckIns: [LocalCheckIn]
    @State private var editing: EditedCheckIn?
    @Environment(PendingDelete.self) private var pendingDelete
    @Environment(\.modelContext) private var modelContext

    private struct EditedCheckIn: Identifiable { let id: UUID; let kind: String }

    private struct OpenPerson: Identifiable, Hashable { let id: UUID }

    var body: some View {
        NavigationStack {
            SplitPanes(detail: $detail, isWide: $isWide) { content }
            .tabHeader("Feed", width: isWide ? nil : 700) {
                if account.userID != nil, terms.hasAccepted {
                    Menu {
                        Picker("Sort by", selection: Binding(
                            get: { FeedSort(rawValue: sortChoice) ?? .created },
                            set: { new in
                                sortChoice = new.rawValue
                                feed.sort = new
                                Task { await feed.refresh() }
                            }
                        )) {
                            Text("Check-in date").tag(FeedSort.created)
                            Text("Flight date").tag(FeedSort.occurred)
                        }
                    } label: { headerIcon("arrow.up.arrow.down") }
                        .accessibilityLabel("Sort")
                    NavigationLink { PeopleView() } label: { headerIcon("person.badge.plus") }
                        .accessibilityLabel("Find people")
                    NavigationLink { InboxView() } label: {
                        // The unread dot in the app's orange, not red: red is kept for errors and deleting
                        // (docs/UX-RULES-AUDIT.md rule 13). The symbol leaves a gap around the dot, so it stays visible.
                        headerIcon(inbox.unread > 0 ? "bell.badge.fill" : "bell")
                            .symbolRenderingMode(.monochrome)
                    }
                    .accessibilityLabel(inbox.unread > 0 ? Text("Activity, \(inbox.unread) new") : Text("Activity"))
                }
            }
            // In a wide window the check-in opens in the pane beside the list, not over it.
            .navigationDestination(item: Binding(get: { isWide ? nil : commentsFor }, set: { commentsFor = $0 })) { CheckInDetailView(item: $0) }
            .onChange(of: commentsFor) {
                if isWide, let item = commentsFor {
                    detail = DetailPage(CheckInDetailView(item: item))
                    commentsFor = nil
                }
            }
            .navigationDestination(item: $personToOpen) { PersonLoaderView(id: $0.id) }
            .navigationDestination(isPresented: $showPlaceReview) { SpotReviewView() }
            .sheet(item: $report) { ReportSheet(target: $0) }
            .sheet(item: $editing) { edited in
                let saved: () -> Void = {
                    Task {
                        await sync?.waitUntilIdle()
                        await feed.refresh()
                    }
                }
                if edited.kind == "flown" {
                    FlownEditView(flightID: edited.id, tags: feed.tags[edited.id] ?? [], onSaved: saved)
                } else {
                    CheckInEditView(checkInID: edited.id, tags: feed.tags[edited.id] ?? [], onSaved: saved)
                }
            }
        }
        .task(id: account.userID) {
            // Signed in or not: everyone sees the announcements.
            await announcements.refresh()
            if account.userID == nil {
                feed.clear()
                inbox.clear()
                PhotoCache.shared.clear()
            } else {
                Task { await inbox.refreshCount() }
                feed.sort = FeedSort(rawValue: sortChoice) ?? .created
                await feed.refresh()
            }
            await openPushDestination()
        }
        .onChange(of: router.destination) { Task { await openPushDestination() } }
        .onChange(of: scenePhase) { if scenePhase == .active, account.userID != nil { Task { await inbox.refreshCount() } } }
    }

    /// The three icons at the top right share one size, so the gaps between them are even. 44 pt is the smallest
    /// comfortable tap target.
    /// The check-in goes from the list at once; the real delete runs after a few seconds unless Undo is tapped (#437).
    private func delete(_ item: FeedItem) {
        CheckInDeletion.startUndoable(item.id, lists: [feed], pending: pendingDelete, badges: badges, context: modelContext)
    }

    private func headerIcon(_ name: String) -> some View {
        Image(systemName: name).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    /// On a wide screen the cards keep a readable width instead of stretching (iPad).
    private var content: some View {
        Group {
            if shownAsList {
                stateContent
            } else {
                VStack(spacing: 0) {
                    AnnouncementCards(store: announcements).padding(.horizontal).padding(.bottom, 8)
                    stateContent
                }
            }
        }
        // The list keeps its own full-width background and narrows its rows; the other states are narrowed whole.
        .modifier(NarrowUnlessList(isList: shownAsList))
    }

    /// The list carries the announcements as its first rows. The other states (signed out, loading, empty) put them above.
    private var shownAsList: Bool {
        account.userID != nil && terms.hasAccepted && feed.hasLoaded && !feed.items.isEmpty
    }

    @ViewBuilder private var stateContent: some View {
        Group {
            if account.userID == nil {
                ContentUnavailableView {
                    Label("Your feed", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Sign in to see check-ins from people you follow.")
                } actions: {
                    Button("Sign in") { openProfileTab() }
                        .buttonStyle(.borderedProminent)
                }
            } else if !terms.hasAccepted {
                TermsScreen { terms.accept() }
            } else if !feed.hasLoaded {
                if !feed.isLoading, let failure = feed.failure {
                    ContentUnavailableView {
                        Label("Couldn't load your feed", systemImage: "wifi.slash")
                    } description: {
                        Text(failure.message)
                    } actions: {
                        Button("Try again") { Task { await feed.refresh() } }
                    }
                } else {
                    ProgressView()
                }
            } else if feed.items.isEmpty {
                ContentUnavailableView {
                    Label("Your feed is empty", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Check-ins from you and the people you follow appear here. Your check-ins show once they are uploaded and shared.")
                } actions: {
                    NavigationLink("Find people") { PeopleView() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                list
            }
        }
    }

    /// Opens what a tapped notification points at. A check-in that can't be seen any more opens nothing.
    private func openPushDestination() async {
        guard let destination = router.destination, account.userID != nil, terms.hasAccepted else { return }
        router.destination = nil
        switch destination {
        case .person(let id):
            personToOpen = OpenPerson(id: id)
        case .checkIn(let id):
            // The check-in may be older than the pages loaded, or someone else's, so it is asked for by id.
            if let known = feed.items.first(where: { $0.id == id }) {
                commentsFor = known
            } else {
                commentsFor = await feed.checkIn(id)
            }
        case .reviewPlaces:
            showPlaceReview = true
        }
    }

    private var list: some View {
        let visible = feed.items
        let editable = Set(localCheckIns.map(\.id))
        return List {
            AnnouncementCards(store: announcements)
            if let failure = feed.failure {
                Label(failure.message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(visible) { item in
                FeedCard(
                    item: item, isOwn: item.userID == account.userID, photos: feed.photos[item.id] ?? [],
                    onSalute: { Task { await feed.toggleSalute(item.id) } },
                    onOpen: { commentsFor = item },
                    onReport: { report = ReportTarget(kind: .checkin, id: item.id, subject: "this check-in") },
                    onReportPhoto: { report = ReportTarget(kind: .photo, id: $0.id, subject: "this photo") },
                    onEdit: item.userID == account.userID && editable.contains(item.id) ? { editing = EditedCheckIn(id: item.id, kind: item.kind) } : nil,
                    onDelete: item.userID == account.userID ? { delete(item) } : nil,
                    tags: feed.tags[item.id] ?? [],
                    badges: feed.badges[item.id] ?? []
                )
                    .task {
                        // Close to the end: ask for older check-ins.
                        if item.id == visible.dropLast(5).last?.id || item.id == visible.last?.id {
                            await feed.loadMore()
                        }
                    }
            }
            if feed.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .scrollsToTopOnTabTap()
        .readableList()
        .refreshable {
            await announcements.refresh()
            await feed.refresh()
        }
    }
}

private struct NarrowUnlessList: ViewModifier {
    let isList: Bool

    func body(content: Content) -> some View {
        if isList { content } else { content.readableWidth(700) }
    }
}

struct FeedCard: View {
    @AppStorage(DistanceUnit.storageKey) private var unit = DistanceUnit.kilometres
    /// Counts taps on salute, for the haptic. Not the salute state itself, which also changes on a refresh or a rollback.
    @State private var saluteTaps = 0
    let item: FeedItem
    let isOwn: Bool
    let photos: [FeedPhoto]
    let onSalute: () -> Void
    let onOpen: () -> Void
    let onReport: () -> Void
    let onReportPhoto: (FeedPhoto) -> Void
    /// Set for your own flights that can be edited.
    var onEdit: (() -> Void)?
    /// Set for your own check-ins.
    var onDelete: (() -> Void)?
    /// The friends tagged on this check-in.
    var tags: [PersonTag] = []
    /// The badges this check-in earned.
    var badges: [FeedBadge] = []
    @State private var viewing: FeedPhoto?
    @State private var page = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    AvatarView(id: item.userID, name: item.displayName ?? item.username, size: 28)
                    if isOwn {
                        Text("You").font(.subheadline.bold())
                    } else {
                        NavigationLink { PersonLoaderView(id: item.userID) } label: {
                            Text(verbatim: item.displayName ?? item.username).font(.subheadline.bold())
                        }
                    }
                }
                Spacer()
                Text(verbatim: FeedDate.text(for: item.occurredAt, timeKnown: item.timeKnown))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !isOwn || onEdit != nil || onDelete != nil {
                    Menu {
                        if let onEdit {
                            Button("Edit details", systemImage: "pencil", action: onEdit)
                        }
                        if let onDelete {
                            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                        }
                        if !isOwn {
                            Button("Report", systemImage: "flag", action: onReport)
                        }
                    } label: {
                        // A full-size touch target: the dots alone are too small to hit reliably.
                        Image(systemName: "ellipsis")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .padding(.trailing, -10)
                    .accessibilityLabel("More")
                }
            }
            Label(kindTitle, systemImage: kindSymbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            if item.kind == "airport", let airportID = item.airportID {
                NavigationLink { AirportPageView(airportID: airportID) } label: {
                    Text(verbatim: title)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                }
            } else if item.kind == "spotted", let registration = item.registration {
                NavigationLink { RegistrationPageView(registration: registration) } label: {
                    Text(verbatim: title)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                }
            } else if item.kind == "spotted", let type = item.typeICAO {
                NavigationLink { TypePageView(typeCode: type) } label: {
                    Text(verbatim: title)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                }
            } else {
                Text(verbatim: title)
                    .font(.system(.title3, design: .monospaced, weight: .semibold))
            }
            if let detail {
                Text(verbatim: detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !tags.isEmpty {
                Label { Text("With \(tags.map(\.name).formatted())") } icon: { Image(systemName: "person.2") }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !badges.isEmpty { FeedBadgesLine(badges: badges) }
            if !photos.isEmpty {
                photoCarousel
            }
            HStack(spacing: 16) {
                // At least 44 pt high, so a near miss doesn't open the check-in instead.
                Button {
                    saluteTaps += 1
                    onSalute()
                } label: {
                    Label("\(item.salutes)", systemImage: item.saluted ? "hands.clap.fill" : "hands.clap")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .sensoryFeedback(.selection, trigger: saluteTaps)
                .accessibilityLabel(item.saluted ? "Remove your salute. Salutes: \(item.salutes)" : "Salute. Salutes: \(item.salutes)")
                Button(action: onOpen) {
                    Label("\(item.comments)", systemImage: "bubble.left")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Comments: \(item.comments)")
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .fullScreenCover(item: $viewing) { PhotoViewer(photos: photos, start: $0) }
    }

    /// One photo is shown full width. Several are a carousel: one per page, swipe sideways, dots below. Every page has
    /// the same height, so the list does not jump (docs/FEED-ENTRY-SPEC.md).
    private var photoCarousel: some View {
        VStack(spacing: 8) {
            if photos.count == 1, let photo = photos.first {
                photoPage(photo)
            } else {
                TabView(selection: $page) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                        photoPage(photo).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 200)
                HStack(spacing: 8) {
                    ForEach(photos.indices, id: \.self) { index in
                        Circle()
                            .fill(index == page ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.4)))
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Photo \(page + 1) of \(photos.count)")
            }
        }
        .padding(.top, 2)
        .onChange(of: photos.count) { _, count in page = min(page, max(count - 1, 0)) }
    }

    private func photoPage(_ photo: FeedPhoto) -> some View {
        CachedImage(photo: photo) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure:
                Image(systemName: "photo").foregroundStyle(.secondary)
            default:
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 200)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("Photo")
        .accessibilityAddTraits(.isButton)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .hoverEffect()
        .onTapGesture { viewing = photo }
        .contextMenu {
            if !isOwn {
                Button("Report photo", systemImage: "flag") { onReportPhoto(photo) }
            }
        }
    }

    private var kindTitle: LocalizedStringKey {
        switch item.kind {
        case "flown": "Flown"
        case "airport": "Airport"
        default: "Spotted"
        }
    }

    private var kindSymbol: String {
        switch item.kind {
        case "flown": "airplane"
        case "airport": "building.columns"
        default: "binoculars"
        }
    }

    /// The registration if there is one, otherwise the type. A flight shows its route.
    private var title: String {
        switch item.kind {
        case "airport": return item.airportCode ?? "?"
        case "flown": return "\(item.originCode ?? "?") → \(item.destinationCode ?? "?")"
        default: return item.registration ?? item.typeICAO ?? "?"
        }
    }

    private var detail: String? {
        switch item.kind {
        case "airport":
            return nil
        case "flown":
            let distance = item.distanceKm.map { unit.format(km: $0) }
            let parts = [item.flightNumber, item.registration ?? item.typeName, distance].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        default:
            let parts = [item.typeName ?? (item.registration == nil ? nil : item.typeICAO), item.airportCode].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
    }
}

/// Opens a person's page from just their ID, as in the feed.
struct PersonLoaderView: View {
    let id: UUID

    @Environment(SocialStore.self) private var social
    @State private var person: Person?
    @State private var failed = false

    var body: some View {
        Group {
            if let person {
                PersonDetailView(person: person)
            } else if failed {
                ContentUnavailableView("Couldn't load this profile", systemImage: "person.crop.circle.badge.questionmark")
            } else {
                ProgressView()
            }
        }
        .task {
            if let loaded = try? await social.person(id) { person = loaded } else { failed = true }
        }
    }
}

/// The cards for the announcements that weren't dismissed, in the person's language (German, else English).
struct AnnouncementCards: View {
    let store: AnnouncementStore

    var body: some View {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        ForEach(store.visible) { item in
            let text = item.text(language: language)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: text.title).font(.subheadline.bold())
                    Text(verbatim: text.body).font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { store.dismiss(item.id) } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.bold())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
            }
            .padding(12)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("announcement")
        }
    }
}

/// What a check-in earned, as a line on its card: the badge's symbol, name and, for a leveled one, its level.
struct FeedBadgesLine: View {
    let badges: [FeedBadge]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(badges) { badge in
                HStack(spacing: 8) {
                    Image(systemName: BadgeStyle.symbol(for: badge.category))
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(BadgeStyle.color(level: badge.level, of: badge.levels.count), in: Circle())
                        .accessibilityHidden(true)
                    Text(verbatim: badge.title(preferring: Locale.preferredLanguages))
                        .font(.subheadline.weight(.semibold))
                    if !badge.isSingle {
                        Text("Level \(badge.level)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 2)
    }
}
