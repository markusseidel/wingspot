import SwiftUI
import UIKit

/// A delete that waits a few seconds so it can be undone (#437). The check-in is already gone from the screen; the real
/// delete runs when the time is up, when another delete starts, or when the app goes to the background.
// shortcut: if the app is killed within the five seconds (not sent to the background first), the delete does not happen
// and the check-in is still there; nothing is lost. Move the delete into a persisted outbox if that ever matters.
@MainActor
@Observable
final class PendingDelete {
    /// What the bar does. `commit` puts the check-in back and calls `fail` itself when the delete did not work.
    struct Waiting {
        let message: LocalizedStringResource
        let commit: () async -> Void
        let undo: () -> Void
    }

    static let seconds = 5.0

    private(set) var waiting: Waiting?
    /// A short note when a delete failed, shown in the same bar.
    private(set) var failure: LocalizedStringResource?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// Starts the wait. An earlier delete that is still waiting goes through first.
    func start(message: LocalizedStringResource, commit: @escaping () async -> Void, undo: @escaping () -> Void) {
        flush()
        failure = nil
        waiting = Waiting(message: message, commit: commit, undo: undo)
        // The bar is not seen with VoiceOver, and the confirm dialog that used to come first is gone.
        AccessibilityNotification.Announcement(String(localized: message) + ", " + String(localized: "Undo")).post()
        timer = Task {
            try? await Task.sleep(for: .seconds(Self.seconds))
            guard !Task.isCancelled else { return }
            release()
        }
    }

    func undo() {
        timer?.cancel()
        waiting?.undo()
        waiting = nil
    }

    /// Runs the waiting delete now, for example when the app goes to the background.
    func flush() {
        timer?.cancel()
        release()
    }

    /// Takes the waiting delete at once, so a delete that starts next cannot be mistaken for it, and runs it. iOS is asked
    /// for a little time, in case the app has just gone to the background.
    private func release() {
        guard let item = waiting else { return }
        waiting = nil
        var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(background) }
        Task {
            await item.commit()
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    /// Tells the person that a delete failed, in the same bar, for a few seconds.
    func fail(_ message: LocalizedStringResource) {
        failure = message
        timer = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            failure = nil
        }
    }
}

/// The bar at the bottom: "Check-in deleted · Undo", or the note that a delete failed.
struct PendingDeleteBar: View {
    @Environment(PendingDelete.self) private var pending

    var body: some View {
        Group {
            if let waiting = pending.waiting {
                HStack {
                    Text(waiting.message)
                    Spacer()
                    Button("Undo") { pending.undo() }
                        .fontWeight(.semibold)
                }
            } else if let failure = pending.failure {
                Text(failure)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
        .shadow(radius: 4, y: 2)
        .padding(.horizontal, 16)
        .opacity(pending.waiting != nil || pending.failure != nil ? 1 : 0)
        .allowsHitTesting(pending.waiting != nil)
        .animation(.default, value: pending.waiting != nil)
        .accessibilityElement(children: .contain)
    }
}
