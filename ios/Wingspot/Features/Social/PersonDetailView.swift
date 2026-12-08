import Account
import SwiftUI
import WingspotCore

/// Someone's profile, with follow and block.
struct PersonDetailView: View {
    @State var person: Person

    @Environment(SocialStore.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false
    /// Counts taps on follow and unfollow, for the haptic.
    @State private var followTaps = 0
    @State private var confirmBlock = false
    @State private var report: ReportTarget?
    @State private var failure: AccountError?
    @Environment(PersonProgressStore.self) private var progressStore
    @Environment(AccountStore.self) private var account
    @Environment(SpotStore.self) private var spots
    @State private var progress: UserProgress?
    /// This person's check-ins, made for each person and loaded again on a pull to refresh.
    @State private var checkIns: FeedStore?
    @Environment(FeedStore.self) private var feed

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    AvatarView(id: person.id, name: person.displayName ?? person.username, size: 88)
                    Text(verbatim: person.displayName ?? person.username).font(.title2.bold())
                    Text(verbatim: "@\(person.username)").foregroundStyle(.secondary)
                    StaffLabelView(user: person.id)
                    if person.isPrivate {
                        Label("Private profile", systemImage: "lock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if person.followsYou {
                        Text(person.isFriend ? "Friends" : "Follows you")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                if person.isFollowing {
                    Button("Unfollow", role: .destructive) { followTaps += 1; change { try await social.unfollow(person.id) } }
                } else {
                    Button("Follow") { followTaps += 1; change { try await social.follow(person.id) } }
                }
            }
            .disabled(isWorking)
            .sensoryFeedback(.selection, trigger: followTaps)
            if let progress { PersonProgressSection(person: person, progress: progress) }
            if progress != nil, person.id != account.userID {
                Section {
                    NavigationLink { CompareView(person: person) } label: {
                        Label("Compare with you", systemImage: "chart.bar.xaxis")
                    }
                }
            }
            if person.isFollowing { PersonAlertsSection(person: person) }
            PersonCheckInsSection(person: person, store: checkIns)
            Section {
                Button("Report") {
                    report = ReportTarget(kind: .user, id: person.id, subject: "@\(person.username)")
                }
                Button("Block", role: .destructive) { confirmBlock = true }
                    .disabled(isWorking)
            }
        }
        .readableList()
        .task(id: person.id) { progress = await progressStore.progress(of: person.id) }
        .task(id: person.id) {
            let created = feed.personStore(for: person.id)
            checkIns = created
            await created.refresh()
        }
        // Pull to refresh: their level and badges, and their check-ins.
        .refreshable {
            await checkIns?.refresh()
            // A failed request keeps the card that is shown.
            if let fresh = await progressStore.progress(of: person.id) { progress = fresh }
        }
        .task(id: person.id) { await spots.loadLabel(of: person.id) }
        .navigationTitle(Text(verbatim: "@\(person.username)"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $report) { ReportSheet(target: $0) }
        .confirmationDialog(
            Text("Block @\(person.username)?"), isPresented: $confirmBlock, titleVisibility: .visible
        ) {
            Button("Block", role: .destructive) { block() }
        } message: {
            Text("You won't see each other's check-ins or comments anymore, and any follows between you end.")
        }
        .alert("Couldn't complete this", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            if let failure { Text(failure.message) }
        }
    }

    /// Runs a change, then looks the person up again so the buttons match the server.
    private func change(_ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await work()
                if let fresh = try await social.person(person.id) { person = fresh }
            } catch {
                failure = (error as? AccountError) ?? .unknown
            }
        }
    }

    private func block() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await social.block(person.id)
                dismiss()
            } catch {
                failure = (error as? AccountError) ?? .unknown
            }
        }
    }
}
