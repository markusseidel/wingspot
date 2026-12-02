package site.wingspot.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PendingDeleteTests {
    private fun pending() = PendingDelete(CoroutineScope(SupervisorJob() + Dispatchers.Unconfined), waitMillis = 60)

    @Test
    fun theDeleteRunsAfterTheWaitAndNotBefore() = runBlocking {
        val pending = pending()
        val ran = mutableListOf<String>()
        pending.start("a") { ran += "a"; true }
        assertEquals("a", pending.id.value)
        assertTrue(pending.undoable.value)
        assertTrue(ran.isEmpty())
        delay(250)
        assertEquals(listOf("a"), ran)
        assertNull(pending.id.value)
        assertFalse(pending.undoable.value)
    }

    @Test
    fun undoStopsTheDelete() = runBlocking {
        val pending = pending()
        var ran = false
        pending.start("a") { ran = true; true }
        pending.undo()
        assertNull(pending.id.value)
        delay(250)
        assertFalse(ran)
    }

    @Test
    fun aNewDeleteSendsTheWaitingOneThroughAtOnce() = runBlocking {
        val pending = pending()
        val ran = mutableListOf<String>()
        pending.start("a") { ran += "a"; true }
        pending.start("b") { ran += "b"; true }
        assertEquals(listOf("a"), ran)
        assertEquals("b", pending.id.value)
        delay(250)
        assertEquals(listOf("a", "b"), ran)
    }

    @Test
    fun flushRunsTheWaitingDeleteNow() = runBlocking {
        val pending = pending()
        var ran = false
        pending.start("a") { ran = true; true }
        pending.flush()
        assertTrue(ran)
        delay(250)
        assertNull(pending.id.value)
    }

    @Test
    fun theKindTellsWhatIsWaiting() = runBlocking {
        val pending = pending()
        pending.start("a") { true }
        assertEquals(PendingDelete.Kind.CHECKIN, pending.kind.value)
        pending.start("c", PendingDelete.Kind.COMMENT) { true }
        assertEquals(PendingDelete.Kind.COMMENT, pending.kind.value)
        pending.start("p", PendingDelete.Kind.PHOTO) { true }
        assertEquals(PendingDelete.Kind.PHOTO, pending.kind.value)
        pending.undo()
    }

    @Test
    fun aFailedDeleteGivesTheCardBackAndSaysSo() = runBlocking {
        val pending = pending()
        pending.start("a") { false }
        pending.flush()
        assertNull(pending.id.value)
        assertTrue(pending.failed.value)
        pending.clearFailed()
        assertFalse(pending.failed.value)
    }
}
