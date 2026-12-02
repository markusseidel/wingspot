import Account
import GoogleSignIn
import OSLog
import Persistence
import ReferenceData
import SwiftData
import SwiftUI
import WingspotCore

private let logger = Logger(subsystem: "site.wingspot.ios", category: "backend")

@main
struct WingspotApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    private let modelContainer: ModelContainer
    @State private var referenceData: ReferenceDataStore
    @State private var account: AccountStore
    @State private var social: SocialStore
    @State private var feed: FeedStore
    @State private var announcements: AnnouncementStore
    @State private var releaseNotes: ReleaseNotesStore
    @State private var visibility: CheckInVisibilityStore
    @State private var reporter: Reporter
    @State private var terms: TermsStore
    @State private var avatars: AvatarStore
    @State private var personProgress: PersonProgressStore
    @State private var inbox: InboxStore
    @State private var compare: CompareStore
    @State private var leaderboard: LeaderboardStore
    @State private var invites: InviteStore
    @State private var spots: SpotStore
    @State private var spotSession = SpotSessionStore()
    @State private var sync: CheckInSyncCoordinator
    @State private var badges: BadgeStore
    @State private var push: PushStore
    @State private var autoBackup: AutoBackup
    @State private var pendingDelete = PendingDelete()
    @Environment(\.scenePhase) private var scenePhase
    private let network = NetworkMonitor()

    init() {
        let container: ModelContainer
        do {
            // Never CloudKit: the app has an iCloud container for the backup file, and SwiftData would otherwise try to sync the
            // database through it and refuse to open (docs/ICLOUD-BACKUP-PLAN.md, decision 1).
            container = try ModelContainer(
                for: LocalCheckIn.self, LocalPhoto.self, BadgeAck.self, BadgeAccount.self,
                configurations: ModelConfiguration(cloudKitDatabase: .none)
            )
        } catch {
            fatalError("Local check-in storage can't open: \(error)")
        }
        modelContainer = container
        _referenceData = State(initialValue: Self.makeReferenceData())

        let accountBackend = Self.makeAccountBackend()
        let account = AccountStore(backend: accountBackend)
        _account = State(initialValue: account)
        let socialStore = SocialStore(backend: accountBackend, userID: { account.userID })
        let feedStore = FeedStore(backend: accountBackend, reactions: accountBackend, userID: { account.userID })
        let pushStore = PushStore.make(backend: accountBackend, userID: { account.userID })
        // The first follow, salute or comment is a good moment to offer notifications, once.
        socialStore.onFollowed = { Task { await pushStore.socialActionHappened() } }
        feedStore.onSocialAction = { Task { await pushStore.socialActionHappened() } }
        _social = State(initialValue: socialStore)
        _push = State(initialValue: pushStore)
        PushAppDelegate.store = pushStore
        PushAppDelegate.saluter = { id in
            // Signed out, or no network: the salute is simply not sent.
            guard let me = await accountBackend.currentUserID() else { return }
            try? await accountBackend.setSalute(true, checkIn: id, as: me)
        }
        _feed = State(initialValue: feedStore)
        _announcements = State(initialValue: AnnouncementStore(backend: accountBackend))
        _releaseNotes = State(initialValue: ReleaseNotesStore(backend: accountBackend))
        _visibility = State(initialValue: CheckInVisibilityStore(backend: accountBackend))
        _reporter = State(initialValue: Reporter(backend: accountBackend))
        _terms = State(initialValue: TermsStore(backend: accountBackend, userID: { account.userID }))
        _avatars = State(initialValue: AvatarStore(projectURL: Self.supabaseURL, backend: accountBackend))
        _personProgress = State(initialValue: PersonProgressStore(backend: accountBackend))
        _inbox = State(initialValue: InboxStore(backend: accountBackend))
        _compare = State(initialValue: CompareStore(backend: accountBackend))
        _leaderboard = State(initialValue: LeaderboardStore(backend: accountBackend))
        _invites = State(initialValue: InviteStore(backend: accountBackend))
        _spots = State(initialValue: SpotStore(backend: accountBackend))
        let uploader = APICheckInUploader(
            client: Self.apiClient,
            accessToken: { await account.accessToken() }
        )
        let photoUploader = APIPhotoUploader(
            client: Self.apiClient,
            accessToken: { await account.accessToken() }
        )
        let badgeStore = BadgeStore(
            context: container.mainContext,
            source: APIProgressSource(client: Self.apiClient, accessToken: { await account.accessToken() })
        )
        _badges = State(initialValue: badgeStore)
        let autoBackup = AutoBackup.iCloud(context: container.mainContext)
        _autoBackup = State(initialValue: autoBackup)
        _sync = State(initialValue: CheckInSyncCoordinator(
            outbox: CheckInOutbox(context: container.mainContext, uploader: uploader),
            photos: PhotoOutbox(context: container.mainContext, uploader: photoUploader),
            // A new phone or a reinstall gets the person's earlier check-ins back, so the profile numbers are right.
            restorer: CheckInRestorer(context: container.mainContext, source: AccountCheckInSource(backend: accountBackend)),
            userID: { account.userID },
            // After a run, with or without uploads, the server may have unlocked something.
            afterRun: { Task { await badgeStore.refresh() } },
            // After a check-in, a flight or an edit went up, the Feed shows it without a pull to refresh.
            afterUpload: { Task { await feedStore.refresh() } }
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(InviteLinkAlert())
                .environment(referenceData)
                .environment(account)
                .environment(social)
                .environment(feed)
                .environment(announcements)
                .environment(releaseNotes)
                .environment(visibility)
                .environment(reporter)
                .environment(terms)
                .environment(avatars)
                .environment(personProgress)
                .environment(inbox)
                .environment(compare)
                .environment(leaderboard)
                .environment(invites)
                .environment(spots)
                .environment(spotSession)
                .environment(sync)
                .environment(badges)
                .environment(push)
                .environment(autoBackup)
                .environment(pendingDelete)
                // 56 points keeps the bar above the tab bar. An overlay does not get what the modifiers before it provide, so the
                // bar is given the helper itself; without it the app stopped at launch (#466).
                .overlay(alignment: .bottom) { PendingDeleteBar().padding(.bottom, 56).environment(pendingDelete) }
                .environment(PushRouter.shared)
                .modelContainer(modelContainer)
                .task { await referenceData.prepare() }
                .task { await loadRemoteConfig() }
                .task {
                    Self.addAirportsToEarlierFlights(in: modelContainer)
                    await account.start()
                    badges.begin(userID: account.userID)
                    sync.requestSync()
                    await push.sync()
                    await terms.sync()
                }
                .task { network.start { Task { @MainActor in sync.requestSync() } } }
                // After signing in or out, and each time the app comes to the foreground.
                .onChange(of: account.userID) {
                    badges.begin(userID: account.userID)
                    sync.requestSync()
                    if account.userID == nil { push.clear() } else { Task { await push.sync(); await terms.sync() } }
                }
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        sync.requestSync()
                        Task { await push.sync(); await terms.sync(); await autoBackup.backupIfDue() }
                    } else if scenePhase == .background {
                        // A delete that can still be undone goes through now.
                        pendingDelete.flush()
                        // The daily, weekly or monthly backup, if due; iOS gives apps no exact timer.
                        autoBackup.backupInBackground()
                    }
                }
                .onOpenURL(perform: handleLink)
        }
    }

    private static var apiClient: APIClient? {
        var value = Bundle.main.object(forInfoDictionaryKey: "WingspotAPIBaseURL") as? String
        #if DEBUG
        // Lets development talk to the local backend.
        value = ProcessInfo.processInfo.environment["WINGSPOT_API_BASE_URL"] ?? value
        #endif
        guard let value, let baseURL = URL(string: value) else {
            logger.error("WingspotAPIBaseURL is missing from Info.plist")
            return nil
        }
        return APIClient(baseURL: baseURL)
    }

    private static func makeReferenceData() -> ReferenceDataStore {
        #if DEBUG
        // Lets development use a locally built snapshot, which isn't published to hosted.
        if let path = ProcessInfo.processInfo.environment["WINGSPOT_REFDATA_PATH"] {
            return ReferenceDataStore(database: try? ReferenceDatabase(path: path))
        }
        #endif
        let directory = URL.applicationSupportDirectory.appending(path: "ReferenceData")
        return ReferenceDataStore(installer: SnapshotInstaller(directory: directory)) {
            try await apiClient?.refdataManifest()
        }
    }

    /// The address of the backend, which the profile images are served from.
    private static var supabaseURL: URL? {
        var url = Bundle.main.object(forInfoDictionaryKey: "WingspotSupabaseURL") as? String
        #if DEBUG
        url = ProcessInfo.processInfo.environment["WINGSPOT_SUPABASE_URL"] ?? url
        #endif
        return url.flatMap(URL.init(string:))
    }

    private static func makeAccountBackend() -> any AccountBackend & SocialBackend & FeedBackend & MyCheckInsBackend & ReactionBackend & PushBackend & AnnouncementBackend & CheckInVisibilityBackend & AvatarBackend & PersonProgressBackend & ActivityBackend & CompareBackend & LeaderboardBackend & InviteBackend & SpotBackend & ReleaseNotesBackend & TermsBackend {
        var url = Bundle.main.object(forInfoDictionaryKey: "WingspotSupabaseURL") as? String
        var key = Bundle.main.object(forInfoDictionaryKey: "WingspotPublishableKey") as? String
        #if DEBUG
        // Lets development sign in against the local backend.
        let environment = ProcessInfo.processInfo.environment
        url = environment["WINGSPOT_SUPABASE_URL"] ?? url
        key = environment["WINGSPOT_PUBLISHABLE_KEY"] ?? key
        #endif
        guard let url = url.flatMap(URL.init(string:)), let key, !key.isEmpty else {
            logger.notice("No backend key in this build, so sign-in is off")
            return UnconfiguredAccountBackend()
        }
        return SupabaseAccountBackend(url: url, publishableKey: key)
    }

    /// Once: flights saved before a flight checked in its airports get those check-ins.
    private static func addAirportsToEarlierFlights(in container: ModelContainer) {
        let key = "flightAirportsAdded"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        if (try? FlightAirportBackfill(context: container.mainContext).run()) != nil {
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    private func applyMinimumVersion() {
        let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        terms.updateRequired = AppVersion.needsUpdate(installed: installed, minimum: UserDefaults.standard.string(forKey: AppVersion.minimumKey))
    }

    private func loadRemoteConfig() async {
        applyMinimumVersion()
        guard let client = Self.apiClient else { return }
        do {
            let config = try await client.config()
            logger.info("Remote config loaded, minimum iOS version \(config.minimumVersion.ios, privacy: .public)")
            // Below the minimum, the social parts wait for an update (docs/MINIMUM-AGE-PLAN.md 4a). Kept for the next offline start.
            UserDefaults.standard.set(config.minimumVersion.ios, forKey: AppVersion.minimumKey)
            applyMinimumVersion()
            // The KML import can be switched off from the server (docs/KML-IMPORT-PLAN.md). The last answer is
            // kept, so the button stays hidden when the config can't be read.
            let kml = KmlSwitches(flags: config.featureFlags)
            UserDefaults.standard.set(kml.importOn, forKey: KmlSwitches.importKey)
            if !kml.keepRoutes { FlightTrackFiles.standard.deleteAll() }
            // "Your year in review" shows only when the server says so (docs/YEAR-IN-REVIEW-PLAN.md 5.2).
            UserDefaults.standard.set(config.featureFlags[YearReviewGate.flagName] ?? false, forKey: YearReviewGate.flagKey)
        } catch {
            logger.error("Remote config failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Never log the full URL: it can carry sign-in codes.
    private func handleLink(_ url: URL) {
        // The way back from Google's sign-in sheet.
        if GIDSignIn.sharedInstance.handle(url) { return }
        // A KML file shared or opened into Wingspot opens the Flown form and is read there (#236). Only when the import is switched on.
        // A backup file opened from Files or Mail goes to the restore review (#310).
        if url.isFileURL, BackupInbox.isBackup(url) {
            BackupInbox.shared.pending = url
            return
        }
        if url.isFileURL {
            let on = UserDefaults.standard.object(forKey: KmlSwitches.importKey) as? Bool ?? true
            if on, KmlInbox.shared.offer(url) { QuickActionRouter.shared.pending = .flown } else { logger.notice("Ignored a file that is not a KML") }
            return
        }
        if let code = InviteLink.code(in: url) {
            Task { await invites.receive(code: code) }
            return
        }
        Task {
            if await !account.handle(url) {
                logger.notice("Ignored an unknown link")
            }
        }
    }
}
