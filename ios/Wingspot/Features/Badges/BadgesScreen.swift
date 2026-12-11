import Account
import Persistence
import SwiftUI
import WingspotCore

/// The Badges tab: level and XP on top, then every badge with its progress.
struct BadgesScreen: View {
    @Environment(\.openProfileTab) private var openProfileTab
    @Environment(AccountStore.self) private var account
    @Environment(BadgeStore.self) private var badges
    @State private var filter = BadgeFilter.all
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var myName: String { account.profile?.displayName ?? account.profile?.username ?? "" }

    private static let categoryOrder = ["milestones", "airports", "countries", "types", "time", "spotting", "hidden"]

    var body: some View {
        NavigationStack {
            Group {
                if account.userID == nil {
                    ContentUnavailableView {
                        Label("Earn badges", systemImage: "rosette")
                    } description: {
                        Text("Sign in, and your check-ins will earn badges.")
                    } actions: {
                        Button("Sign in") { openProfileTab() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if let progress = badges.progress {
                    list(progress)
                } else if badges.refreshFailed {
                    ContentUnavailableView {
                        Label("Couldn't load your badges", systemImage: "wifi.slash")
                    } description: {
                        Text("Check your connection and try again.")
                    } actions: {
                        Button("Try again") { Task { await badges.refresh() } }
                    }
                } else {
                    ProgressView()
                }
            }
            .tabHeader("Badges", width: 1040)
        }
        .task(id: account.userID) { await badges.refresh() }
    }

    private func list(_ progress: UserProgress) -> some View {
        List {
            Section {
                LevelHeader(progress: progress)
                Text("\(progress.earnedCount) of \(progress.badges.count) badges earned")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ShareCardButton(model: ShareCardModel(
                    kicker: String(localized: "Level"), headline: String(localized: "Level \(progress.level)"), figure: String(localized: Rank(level: progress.level).title),
                    caption: String(localized: "\(progress.xp) XP · \(progress.earnedCount) badges"), name: myName,
                    message: String(localized: "I reached level \(progress.level) on Wingspotted.")
                ))
                Picker("Show", selection: $filter) {
                    ForEach(BadgeFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ForEach(groups(progress), id: \.category) { group in
                Section {
                    if sizeClass == .regular {
                        // iPad: side by side. A grid cell can't be swiped, so earned badges get a share button.
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 24, alignment: .top)], alignment: .leading, spacing: 12) {
                            ForEach(group.badges) { BadgeRow(badge: $0, shareName: myName, showsShareButton: true) }
                        }
                    } else {
                        ForEach(group.badges) { BadgeRow(badge: $0, shareName: myName) }
                    }
                } header: {
                    Text(Self.title(for: group.category))
                } footer: {
                    if group.category == "hidden", progress.hiddenRemaining > 0 {
                        Text("Hidden badges left: \(progress.hiddenRemaining)")
                    }
                }
            }
            if filter != .all, groups(progress).isEmpty {
                Section { Text("No badges here yet").foregroundStyle(.secondary) }
            }
            if filter == .all, progress.hiddenRemaining > 0, !progress.badges.contains(where: { $0.category == "hidden" }) {
                Section {
                    Label("Hidden badges left: \(progress.hiddenRemaining)", systemImage: "questionmark.diamond")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .readableList(1040)
        .scrollsToTopOnTabTap()
        .refreshable { await badges.refresh() }
    }

    private func groups(_ progress: UserProgress) -> [(category: String, badges: [BadgeProgress])] {
        let known = Self.categoryOrder.compactMap { category -> (String, [BadgeProgress])? in
            let items = progress.badges.filter { $0.category == category && filter.matches($0) }
            return items.isEmpty ? nil : (category, items)
        }
        let others = Set(progress.badges.map(\.category)).subtracting(Self.categoryOrder).sorted()
        let more = others.compactMap { category -> (String, [BadgeProgress])? in
            let items = progress.badges.filter { $0.category == category && filter.matches($0) }
            return items.isEmpty ? nil : (category, items)
        }
        return known + more
    }

    private static func title(for category: String) -> LocalizedStringKey {
        switch category {
        case "milestones": "Milestones"
        case "airports": "Airports"
        case "countries": "Countries"
        case "types": "Aircraft types"
        case "time": "Time of day"
        case "spotting": "Spotting"
        case "hidden": "Hidden"
        default: LocalizedStringKey(category.capitalized)
        }
    }
}

private extension BadgeFilter {
    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .earned: "Earned"
        case .inProgress: "In progress"
        }
    }
}

struct LevelHeader: View {
    let progress: UserProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Level \(progress.level)").font(.title2.bold())
                Text(Rank(level: progress.level).title).foregroundStyle(.secondary)
                Spacer()
                Text("\(progress.xp) XP").font(.headline.monospacedDigit())
            }
            ProgressView(value: progress.levelFraction)
                .tint(.accentColor)
            Text("\(max(0, progress.xpForNextLevel - progress.xp)) XP to level \(progress.level + 1)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct BadgeRow: View {
    let badge: BadgeProgress
    /// Set on your own badges: the name on the card that an earned badge can be shared as.
    var shareName: String?
    var showsShareButton = false

    var body: some View {
        HStack(spacing: 12) {
            BadgeIcon(badge: badge)
            VStack(alignment: .leading, spacing: 4) {
                Text(localized(badge.name)).font(.headline)
                if let description = badge.description {
                    Text(localized(description)).font(.caption).foregroundStyle(.secondary)
                }
                if let target = badge.nextTarget {
                    ProgressView(value: Double(min(badge.value, target)), total: Double(target))
                    HStack {
                        if !badge.isSingle {
                            Text("Level \(badge.level) of \(badge.levels.count)")
                        }
                        Spacer()
                        Text(verbatim: "\(badge.value) / \(target)")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                } else {
                    Label(badge.isSingle ? "Unlocked" : "All levels reached", systemImage: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            if showsShareButton {
                Spacer(minLength: 0)
                if let card {
                    ShareCardButton(model: card).labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .swipeActions(edge: .trailing) {
            if let card {
                ShareCardButton(model: card).tint(.accentColor)
            }
        }
    }

    /// Only earned badges, and never the hidden ones, so those stay a surprise.
    private var card: ShareCardModel? {
        guard let shareName, badge.level > 0, !badge.isHidden else { return nil }
        return ShareCardModel(
            kicker: String(localized: "Badge"), headline: localized(badge.name), figure: badge.isSingle ? nil : String(localized: "Level \(badge.level)"),
            caption: nil, name: shareName, message: String(localized: "I earned the badge \(localized(badge.name)) on Wingspotted.")
        )
    }
}
