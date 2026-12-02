package site.wingspot.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/**
 * A delete that waits a few seconds so it can be undone (#437). The check-in is hidden at once; the real delete runs when
 * the time is up, when another delete starts, or when the app goes to the background ([flush]). Call it from one thread.
 */
// shortcut: if the process is killed within the wait (not sent to the background first), the delete does not happen and
// the check-in is still there; nothing is lost. Keep the delete in the outbox with a "not before" time if that ever matters.
class PendingDelete(private val scope: CoroutineScope, private val waitMillis: Long = 5_000) {
    enum class Kind { CHECKIN, COMMENT, PHOTO }

    private val mutableId = MutableStateFlow<String?>(null)
    private val mutableUndoable = MutableStateFlow(false)
    private val mutableFailed = MutableStateFlow(false)
    private val mutableKind = MutableStateFlow(Kind.CHECKIN)

    /** The check-in that is waiting for its delete or being deleted. Its card stays hidden meanwhile. */
    val id: StateFlow<String?> get() = mutableId

    /** True during the wait, while Undo is still possible. */
    val undoable: StateFlow<Boolean> get() = mutableUndoable

    /** What is waiting, for the words on the bar. */
    val kind: StateFlow<Kind> get() = mutableKind

    /** True after a delete did not work; the check-in is back. [clearFailed] when it has been shown. */
    val failed: StateFlow<Boolean> get() = mutableFailed

    private var commit: (suspend () -> Boolean)? = null
    private var timer: Job? = null

    /** Starts the wait for [id]. [commit] does the real delete and returns false if it failed. An earlier delete goes through first. */
    fun start(id: String, kind: Kind = Kind.CHECKIN, commit: suspend () -> Boolean) {
        flush()
        mutableFailed.value = false
        mutableKind.value = kind
        mutableId.value = id
        mutableUndoable.value = true
        this.commit = commit
        timer = scope.launch { delay(waitMillis); release() }
    }

    fun undo() {
        timer?.cancel()
        commit = null
        mutableUndoable.value = false
        mutableId.value = null
    }

    /** Runs the waiting delete now, for example when the app goes to the background. */
    fun flush() {
        timer?.cancel()
        release()
    }

    fun clearFailed() {
        mutableFailed.value = false
    }

    private fun release() {
        val run = commit ?: return
        val waiting = mutableId.value
        commit = null
        mutableUndoable.value = false
        scope.launch {
            val done = run()
            // Only this delete may clear the id; a newer one may have started meanwhile.
            if (mutableId.value == waiting) mutableId.value = null
            if (!done) mutableFailed.value = true
        }
    }
}
