package site.wingspot.core

import java.time.Instant
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SpotSessionPlanTests {
    @Test fun startsWithALocationAndTheSwitchOn() {
        assertEquals(SpotSessionPlan.START, SpotSessionPlan.decide(null, 1, 5, true))
    }

    @Test fun doesNotStartWithTheSwitchOffOrNoLocationOrNoAirport() {
        assertEquals(SpotSessionPlan.NONE, SpotSessionPlan.decide(null, 1, 5, false))
        assertEquals(SpotSessionPlan.NONE, SpotSessionPlan.decide(null, 1, null, true))
        assertEquals(SpotSessionPlan.NONE, SpotSessionPlan.decide(null, null, 5, true))
    }

    @Test fun joinsAtTheSameAirportOrWhenNoneWasChosen() {
        assertEquals(SpotSessionPlan.JOIN, SpotSessionPlan.decide(1, 1, null, true))
        assertEquals(SpotSessionPlan.JOIN, SpotSessionPlan.decide(1, null, null, true))
    }

    @Test fun endsAtAnotherAirport() {
        assertEquals(SpotSessionPlan.END_ONLY, SpotSessionPlan.decide(1, 2, null, true))
        val next = SpotSessionPlan.decide(1, 2, 7, true)
        assertEquals(SpotSessionPlan.END_AND_START, next)
        assertTrue(next.endsCurrent && next.startsNew)
    }

    @Test fun anOldSavedSessionReadsWithNoCount() {
        val old = """{"visit":"${UUID.randomUUID()}","spot":1,"name":"T1","airport":2,"code":"DUS","started":1000}"""
        assertEquals(0, SpotSession.decode(old)?.count)
    }

    @Test fun theCountAndTheEndedSummarySurviveSaving() {
        val session = SpotSession(UUID.randomUUID(), 1, "T1", 2, "DUS", Instant.ofEpochMilli(0), count = 3)
        assertEquals(3, SpotSession.decode(session.encode())?.count)
        val ended = SpotSessionEnded.of(session, Instant.ofEpochMilli(2 * 3600_000))
        assertEquals(ended, SpotSessionEnded.decode(ended.encode()))
        assertEquals(120, ended.minutes)
        assertEquals(12 * 60L, SpotSessionEnded.ranOut(session).minutes)
        assertNull(SpotSessionEnded.decode("damaged"))
    }
}
