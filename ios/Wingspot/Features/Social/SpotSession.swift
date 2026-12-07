import Account
import Foundation
import SwiftUI

/// A spotting session: an airport visit at a spotting location, during which new sightings are linked to the visit.
/// It lasts until the person ends it, or twelve hours.
@MainActor
@Observable
final class SpotSessionStore {
    struct Session: Codable, Equatable {
        let visitID: UUID
        let spotID: Int
        let spotName: String
        let airportID: Int
        let code: String
        let startedAt: Date
        /// For a backdated visit: the day (and time) of the visit, which the sightings of the session start with. Nil: they happen now.
        /// New optional fields like these read an older saved session without a migration step.
        var visitMoment: Date?
        var visitTimeKnown: Bool?
        /// How many aircraft were added to the session, for the summary when it ends.
        var count: Int?
    }

    /// What is told once after a session ended (#493).
    struct Ended: Codable, Equatable {
        let spotName: String
        let count: Int
        let startedAt: Date
        let endedAt: Date
    }

    static let lifetime: TimeInterval = 12 * 3600
    private static let key = "spotSession"
    private static let endedKey = "spotSessionEnded"

    private let defaults: UserDefaults
    private let now: () -> Date
    private(set) var current: Session?
    /// The session that ended and has not been told about yet.
    private(set) var ended: Ended?

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        ended = defaults.data(forKey: Self.endedKey).flatMap { try? JSONDecoder().decode(Ended.self, from: $0) }
        current = Self.load(defaults)
        expireIfNeeded()
    }

    /// The running session, unless it ran out.
    var session: Session? {
        guard let current, now().timeIntervalSince(current.startedAt) < Self.lifetime else { return nil }
        return current
    }

    /// Starts a session. One that still runs ends first, so its summary is not lost.
    func start(_ session: Session) {
        end()
        current = session
        save()
    }

    /// One more aircraft in the running session.
    func addAircraft() {
        // A copy: changing `current` in place while reading it for the new value is an access conflict, and the app stops (#501).
        guard var session = current else { return }
        session.count = (session.count ?? 0) + 1
        current = session
        save()
    }

    /// Ends the running session and keeps its summary to tell once. At `date` for a session that ran out earlier.
    func end(at date: Date? = nil) {
        guard let session = current else { return }
        let finished = Ended(spotName: session.spotName, count: session.count ?? 0, startedAt: session.startedAt, endedAt: date ?? now())
        ended = finished
        if let data = try? JSONEncoder().encode(finished) { defaults.set(data, forKey: Self.endedKey) }
        current = nil
        defaults.removeObject(forKey: Self.key)
    }

    /// Ends a session that ran out, at the moment it ran out.
    func expireIfNeeded() {
        if let session = current, now().timeIntervalSince(session.startedAt) >= Self.lifetime {
            end(at: session.startedAt.addingTimeInterval(Self.lifetime))
        }
    }

    func acknowledgeEnded() {
        ended = nil
        defaults.removeObject(forKey: Self.endedKey)
    }

    private func save() {
        if let current, let data = try? JSONEncoder().encode(current) { defaults.set(data, forKey: Self.key) }
    }

    private static func load(_ defaults: UserDefaults) -> Session? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    }
}

/// Says that a session is running and lets the person end it.
struct SpotSessionRow: View {
    @Environment(SpotSessionStore.self) private var sessions

    var body: some View {
        if let session = sessions.session {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Session at \(session.spotName)")
                        Text("Aircraft you spot now are added to it.").font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "binoculars.fill").foregroundStyle(.tint)
                }
                Button("End session", role: .destructive) { sessions.end() }
            }
        }
    }
}


/// The running session, shown above the tab bar on every tab (#493). Tapping it opens the sighting form.
struct SpotSessionBar: View {
    @Environment(SpotSessionStore.self) private var sessions
    let onOpen: () -> Void
    @State private var isConfirmingEnd = false

    var body: some View {
        if let session = sessions.session {
            HStack(spacing: 8) {
                Button(action: onOpen) {
                    HStack(spacing: 8) {
                        Image(systemName: "binoculars.fill").foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Session at \(session.spotName)").font(.subheadline.weight(.semibold))
                            Text("\(session.count ?? 0) aircraft so far").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                Button("End") { isConfirmingEnd = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .confirmationDialog("End the session at \(session.spotName)?", isPresented: $isConfirmingEnd, titleVisibility: .visible) {
                Button("End session", role: .destructive) { sessions.end() }
            }
        }
    }
}

extension SpotSessionStore.Ended {
    /// "Spotting session ended: 3 aircraft in 2 h at Terminal 1."
    var summary: String {
        let minutes = max(1, Int(endedAt.timeIntervalSince(startedAt) / 60))
        let time = minutes < 60 ? String(localized: "\(minutes) min") : String(localized: "\(minutes / 60) h \(minutes % 60) min")
        if count == 0 { return String(localized: "No aircraft were added in \(time) at \(spotName).") }
        return String(localized: "\(count) aircraft in \(time) at \(spotName).")
    }
}

extension View {
    /// Puts the running session above the tab bar.
    func sessionBar(open: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { SpotSessionBar(onOpen: open) }
    }
}
