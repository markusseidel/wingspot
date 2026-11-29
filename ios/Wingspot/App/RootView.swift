import Account
import Persistence
import SwiftUI

enum AppTab: Hashable {
    case feed, explore, checkIn, badges, profile
}

extension EnvironmentValues {
    /// Switches to the Profile tab, where signing in is. For the buttons of empty screens.
    @Entry var openProfileTab: () -> Void = {}
    /// Opens the check-in sheet, like the middle tab.
    @Entry var openCheckIn: () -> Void = {}
}

/// Main navigation (concept §9): five destinations, the center one opens the check-in sheet.
struct RootView: View {
    @State private var selection: AppTab = .feed
    @State private var isCheckInPresented = false
    /// The form a shortcut of the app icon opened the sheet for (#349).
    @State private var requestedKind: CheckInKind?
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @Environment(AccountStore.self) private var account
    @Environment(BadgeStore.self) private var badges
    @Environment(PushStore.self) private var push
    @Environment(PushRouter.self) private var router
    @Environment(SpotSessionStore.self) private var sessions
    @Environment(\.scenePhase) private var scenePhase
    @State private var quick = QuickActionRouter.shared

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Feed", systemImage: "list.bullet.rectangle", value: AppTab.feed) {
                FeedScreen()
            }
            Tab("Explore", systemImage: "map", value: AppTab.explore) {
                ExploreScreen()
            }
            Tab("Check in", systemImage: "plus.circle.fill", value: AppTab.checkIn) {
                Color.clear
            }
            Tab("Badges", systemImage: "rosette", value: AppTab.badges) {
                BadgesScreen()
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileScreen()
            }
        }
        .environment(\.openProfileTab) { selection = .profile }
        .environment(\.openCheckIn) { isCheckInPresented = true }
        .sheet(isPresented: $isCheckInPresented) {
            CheckInSheet(requested: $requestedKind)
        }
        // A shortcut of the app icon opens its form once the setup screens are gone (#349).
        .onChange(of: quick.pending) { openQuickAction() }
        .onChange(of: isSetupPresented) { openQuickAction() }
        .task { openQuickAction() }
        // The entry for the running spotting session, set when it starts and removed when it ends or runs out.
        .task(id: sessions.session?.visitID) { QuickActionRouter.showSession(sessions.session) }
        .onChange(of: scenePhase) { if scenePhase == .active { QuickActionRouter.showSession(sessions.session) } }
        // Signing in is optional, because check-ins work without an account and offline.
        .fullScreenCover(isPresented: .constant(isSetupPresented)) {
            Group {
                if let profile = account.profile, account.needsProfileSetup {
                    NavigationStack {
                        ProfileEditorView(profile: profile, isFirstSetup: true)
                    }
                } else {
                    OnboardingView { hasSeenOnboarding = true }
                }
            }
            .signInLinkAlert(isEnabled: true)
            .backupRestore(isEnabled: true)
        }
        .signInLinkAlert(isEnabled: !isSetupPresented)
        .backupRestore(isEnabled: !isSetupPresented)
        // One sheet at a time: the celebration waits until the check-in sheet and the setup screens are gone.
        .sheet(isPresented: .constant(!badges.celebrations.isEmpty && !isCheckInPresented && !isSetupPresented)) {
            CelebrationView(celebrations: badges.celebrations) { badges.acknowledge() }
                .presentationDetents([.large])
                .interactiveDismissDisabled()
        }
        // Offered once, after the first follow, salute or comment.
        .alert("Get notified?", isPresented: Bindable(push).isAsking) {
            Button("Turn on") { Task { await push.enable() } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Wingspotted can tell you when someone follows you, or salutes or comments on one of your check-ins. You can change this in Settings.")
        }
        // A tapped notification opens the Feed tab, which takes it from there.
        .onChange(of: router.destination) {
            if router.destination != nil { selection = .feed }
        }
        .onChange(of: account.state) {
            if case .signedIn = account.state { hasSeenOnboarding = true }
        }
    }

    private func openQuickAction() {
        guard let action = quick.pending, !isSetupPresented else { return }
        quick.pending = nil
        requestedKind = QuickActionRouter.kind(for: action)
        isCheckInPresented = true
    }

    private var isSetupPresented: Bool {
        account.needsProfileSetup || (account.state == .signedOut && !hasSeenOnboarding)
    }

    /// Selecting the check-in tab presents the sheet instead of switching tabs.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { newValue in
                if newValue == .checkIn {
                    isCheckInPresented = true
                } else {
                    selection = newValue
                }
            }
        )
    }
}
