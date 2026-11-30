package site.wingspot.core

import java.time.Instant
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer

private const val ANNA = "00000000-0000-0000-0000-00000000000a"
private const val BEN = "00000000-0000-0000-0000-00000000000b"

/** Two accounts on one phone (#418). */
class AccountOwnerTests {
    private var signedIn: String? = null

    private fun test(block: suspend (CheckInStore) -> Unit) {
        val store = CheckInStore.open(":memory:")
        store.owner = { signedIn }
        runBlocking { block(store) }
        store.close()
    }

    private var minute = 0L

    /** A sighting a minute after the one before, so "seen before" can tell them apart. */
    private suspend fun CheckInStore.spot(type: String = "A320") =
        saveSpotted(SpottedDraft(typeIcao = type), Instant.parse("2026-11-20T10:00:00Z").plusSeconds(60 * minute++))

    private suspend fun CheckInStore.sighting(type: String = "A320") = spot(type).id

    @Test
    fun anAccountSeesItsOwnCheckInsAndThoseWithoutOneAndSignedOutSeesAll() = test { store ->
        val nobodys = store.sighting()
        signedIn = ANNA
        val annas = store.sighting()
        signedIn = BEN
        val bens = store.spot()
        assertEquals(setOf(nobodys, bens.id), store.all().map { it.id }.toSet())
        assertEquals(setOf(nobodys, bens.id), store.recent().map { it.id }.toSet())
        assertEquals(setOf(nobodys, bens.id), store.pending().map { it.id }.toSet())
        // "Seen for the 2. time", not the 3rd: Anna's sighting doesn't count for Ben.
        assertEquals(2, (bens.history as History.SeenBefore).count)
        signedIn = null
        assertEquals(setOf(nobodys, annas, bens.id), store.all().map { it.id }.toSet())
        assertEquals(ANNA, store.find(annas)!!.ownerId)
        assertNull(store.find(nobodys)!!.ownerId)
    }

    @Test
    fun aFlightAndItsAirportVisitsKeepTheSameAccount() = test { store ->
        signedIn = ANNA
        store.saveFlown(FlownDraft(Place(1, "FRA"), Place(2, "JFK")))
        assertEquals(listOf(ANNA, ANNA, ANNA), store.everything().map { it.ownerId })
    }

    @Test
    fun anUnsentCheckInIsNotUploadedByAnotherAccountAndASignedOutOneIsClaimed() = test { store ->
        signedIn = ANNA
        val annas = store.sighting()
        signedIn = null
        val nobodys = store.sighting("B738")
        signedIn = BEN
        MockWebServer().use { server ->
            server.start()
            val api = ApiClient(server.url("/functions").toString(), restUrl = server.url("/rest/v1").toString(), apiKey = "pub-key")
            val outbox = Outbox(store, api) { "token" }.also { it.userId = { BEN } }
            // The upload fails: the signed-out one is Ben's from now on all the same.
            server.enqueue(MockResponse.Builder().code(503).build())
            assertEquals(SyncOutcome.RetryLater, outbox.sync())
            val sent = server.takeRequest().body!!.utf8()
            assertTrue(nobodys.toString() in sent)
            assertTrue(annas.toString() !in sent)
        }
        assertEquals(BEN, store.find(nobodys)!!.ownerId)
        assertEquals(ANNA, store.find(annas)!!.ownerId)
    }

    @Test
    fun aPhotoWaitsForItsOwnAccount() = test { store ->
        signedIn = ANNA
        val annas = store.sighting()
        store.addPhoto(annas, byteArrayOf(1), 1, 1)
        store.markSynced(listOf(annas))
        signedIn = BEN
        assertEquals(0, store.photosReadyToSend().size)
        signedIn = ANNA
        assertEquals(1, store.photosReadyToSend().size)
    }

    @Test
    fun deletingAnAccountLeavesTheOthers() = test { store ->
        val nobodys = store.sighting()
        signedIn = ANNA
        val annas = store.sighting()
        store.addPhoto(annas, byteArrayOf(1), 1, 1)
        store.markRestored(ANNA)
        signedIn = BEN
        val bens = store.sighting()
        store.deleteAccount(ANNA)
        assertEquals(setOf(nobodys, bens), store.everything().map { it.id }.toSet())
        assertEquals(0, store.photoCount(annas))
        assertTrue(!store.wasRestoredFor(ANNA))
    }

    @Test
    fun oldCheckInsGetTheAccountOnlyWhenThePhoneHadExactlyOne() {
        test { store ->
            val old = store.sighting()
            store.adoptOldCheckIns(emptySet())
            assertNull(store.find(old)!!.ownerId)
            store.adoptOldCheckIns(setOf(ANNA, BEN))
            assertNull(store.find(old)!!.ownerId)
            // The restore record names a second account.
            store.markRestored(BEN)
            store.adoptOldCheckIns(setOf(ANNA))
            assertNull(store.find(old)!!.ownerId)
        }
        test { store ->
            val old = store.sighting()
            store.markRestored(ANNA)
            store.adoptOldCheckIns(setOf(ANNA.uppercase()))
            assertEquals(ANNA, store.find(old)!!.ownerId)
        }
    }

    @Test
    fun whatTheServerSendsAnAccountBecomesItsOwnEvenWhenAlreadyHere() = test { store ->
        signedIn = BEN
        val wronglyBens = store.sighting()
        assertEquals(0, store.restore(listOf(store.find(wronglyBens)!!), ANNA))
        assertEquals(ANNA, store.find(wronglyBens)!!.ownerId)
    }

    @Test
    fun theAccountsOfAPhoneAreReadFromItsSettings() {
        assertEquals(
            setOf(ANNA, BEN),
            accountIdsIn(listOf("firstSeen.$ANNA", "ack.$ANNA.badge", "pending.${BEN.uppercase()}", BEN, "unit", "deviceId")),
        )
    }

    @Test
    fun aBackupKeepsTheAccountOfWhatTheServerHasAndNoneForTheUnsent() = test { store ->
        signedIn = ANNA
        val sent = store.sighting()
        store.markSynced(listOf(sent))
        val unsent = store.sighting()
        val tracks = FlightTrackFiles(kotlin.io.path.createTempDirectory().toFile())
        val document = BackupService(store, tracks).make("test", Instant.parse("2026-11-30T10:00:00Z"))
        assertEquals(listOf<String?>(ANNA, ANNA), document.checkins.map { it.ownerId })
        signedIn = BEN
        val other = CheckInStore.open(":memory:").also { it.owner = { signedIn } }
        BackupService(other, tracks).restore(document, replaceRoutes = false)
        assertEquals(ANNA, other.find(sent)!!.ownerId)
        assertNull(other.find(unsent)!!.ownerId)
        other.close()
    }

    @Test
    fun aFlightWithoutLinkedVisitsLeavesAnotherAccountsVisitsAlone() = test { store ->
        val at = Instant.parse("2026-11-20T12:00:00Z")
        signedIn = ANNA
        val annasVisit = UUID.randomUUID()
        store.saveAirport(AirportDraft(Place(1, "FRA"), VisitContext.DEPARTING), at, annasVisit)
        signedIn = BEN
        val flight = store.saveFlown(FlownDraft(Place(1, "FRA"), Place(2, "JFK")), at).id
        store.delete(flight)
        assertEquals(listOf(annasVisit), store.everything().map { it.id })
    }
}
