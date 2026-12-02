import Foundation
import Account
import Persistence
import SwiftData

/// Deletes one of your own check-ins for good: on the server, on this device and from the lists on screen.
@MainActor
enum CheckInDeletion {
    /// Returns `false` when the server could not be reached or refused, so the check-in is still there.
    /// One that never reached the server only has to go from this device.
    /// A deleted check-in can take badges and XP back, so the badges are asked for again when they are given.
    static func delete(
        _ id: UUID, feed: FeedStore, others: [FeedStore] = [], badges: BadgeStore? = nil, context: ModelContext
    ) async -> Bool {
        let local = (try? context.fetch(FetchDescriptor<LocalCheckIn>(predicate: #Predicate { $0.id == id })))?.first
        let neverSent = local.map { $0.syncedAt == nil && $0.syncState == SyncState.pending.rawValue } ?? false
        let removed = await feed.deleteCheckIn(id)
        guard removed || neverSent else { return false }
        // A flight takes its two airport visits with it.
        let gone = (try? CheckInStore(context: context).deleteLocal(id: id)) ?? [id]
        for removedID in Set(gone + [id]) {
            feed.remove(removedID)
            for list in others { list.remove(removedID) }
        }
        await badges?.refresh()
        return true
    }

    /// Takes the check-in off the screen at once and deletes it for real after a few seconds, unless the person taps Undo
    /// (#437). `lists` are the lists on screen that show it; the first one is asked to delete it. If the delete fails, the
    /// check-in goes back and the bar says so.
    static func startUndoable(
        _ id: UUID, lists: [FeedStore], pending: PendingDelete, badges: BadgeStore?, context: ModelContext
    ) {
        guard let primary = lists.first else { return }
        let held = lists.map { ($0, $0.hold(id)) }
        let putBack = { for (list, one) in held { if let one { list.restore(one) } } }
        pending.start(message: "Check-in deleted", commit: {
            if await delete(id, feed: primary, others: Array(lists.dropFirst()), badges: badges, context: context) { return }
            putBack()
            pending.fail("Couldn't delete this check-in")
        }, undo: putBack)
    }
}
