package site.wingspot.core

import androidx.sqlite.SQLiteConnection
import androidx.sqlite.SQLiteStatement
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import androidx.sqlite.execSQL
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** What the person entered for a spotted check-in. It needs a registration or a type. */
data class SpottedDraft(
    val registration: Registration? = null,
    val typeIcao: String? = null,
    val airportId: Long? = null,
    val latitude: Double? = null,
    val longitude: Double? = null,
    val airportCode: String? = null,
    /** The airport visit (session) this sighting is made during. */
    val visitId: UUID? = null,
    /** The spotting place the aircraft was seen from, with its name. Not used during a session: the session has the place. */
    val spotId: Long? = null,
    val spotName: String? = null,
) {
    val hasAircraft: Boolean get() = registration != null || typeIcao != null
}

/** What an edit does with the spotting place of a sighting. */
sealed class SpotChange {
    /** The edit screen did not show the place (no connection, no airport): it stays as it is. */
    object Keep : SpotChange()
    data class Set(val id: Long, val name: String) : SpotChange()
    object Clear : SpotChange()
}

/** Why someone is at an airport. The names are what the server stores, in lower case. */
enum class VisitContext { SPOTTING, DEPARTING, ARRIVING, TRANSIT, WORKING, MUSEUM;
    val wire: String get() = name.lowercase()
}

/** An airport as a check-in keeps it: the id for the server and the code to show offline. */
data class Place(val airportId: Long, val code: String)

/** What the person entered for an airport visit. */
data class AirportDraft(
    val place: Place,
    val context: VisitContext = VisitContext.SPOTTING,
    val latitude: Double? = null,
    val longitude: Double? = null,
    /** Friends who were there too. */
    val tagged: List<UUID> = emptyList(),
    /** The friend's check-in this one is made from, when it was added from a tag. */
    val sourceId: UUID? = null,
    /** The spotting location this visit is at, with its name. */
    val spotId: Long? = null,
    val spotName: String? = null,
)

/** The cabin classes the server knows. */
enum class CabinClass { ECONOMY, PREMIUM_ECONOMY, BUSINESS, FIRST;
    val wire: String get() = name.lowercase()

    companion object {
        fun fromWire(value: String?): CabinClass? = entries.firstOrNull { it.wire == value }
    }
}

/** What the person entered for a flight. The date of the flight is [Instant] `now` at save time unless given. */
data class FlownDraft(
    val origin: Place,
    val destination: Place,
    val flightNumber: String? = null,
    val registration: Registration? = null,
    val typeIcao: String? = null,
    val cabin: CabinClass? = null,
    val seat: String? = null,
    /** Friends who flew with you. */
    val tagged: List<UUID> = emptyList(),
    /** The friend's flight this one is made from, when it was added from a tag. */
    val sourceId: UUID? = null,
)

data class FlownResult(val id: UUID, val route: String, val timesOnRoute: Int)

/** [visitsHere] counts this visit and the earlier ones, sightings not included; [lastVisit] is the latest earlier one. */
data class AirportResult(val id: UUID, val code: String, val visitsHere: Int, val lastVisit: Instant? = null)

enum class SyncState { PENDING, SYNCED, REJECTED }

/** A check-in on this phone. [syncState] says whether the server has it. */
data class LocalCheckIn(
    val id: UUID,
    val kind: String,
    val occurredAt: Instant,
    val registration: String?,
    val typeIcao: String?,
    val airportId: Long?,
    val latitude: Double?,
    val longitude: Double?,
    val syncState: SyncState,
    val rejectCode: String?,
    val airportCode: String? = null,
    val originId: Long? = null,
    val destinationId: Long? = null,
    val originCode: String? = null,
    val destinationCode: String? = null,
    val flightNumber: String? = null,
    val cabin: String? = null,
    val seat: String? = null,
    val visitContext: String? = null,
    /** Airport visits a flight created only: the flight. Older visits and visits made by hand have none. */
    val flightId: UUID? = null,
    /** The friends tagged on a flight or visit. Null leaves the tags on the server as they are, an empty list clears them. */
    val taggedIds: List<UUID>? = null,
    /** For a check-in made by adding a friend's flight or visit to your own logbook: the friend's check-in. */
    val sourceId: UUID? = null,
    /** Airport visits at a spotting location: the place, with its name kept so the list can show it offline. */
    val spotId: Long? = null,
    val spotName: String? = null,
    /** Sightings made during a session: the airport visit that started it. */
    val visitId: UUID? = null,
    /** When it was saved on this phone: the check-in date. Null for check-ins made before this was kept and for restored ones. */
    val savedAt: Instant? = null,
    /** When it reached the server. */
    val syncedAt: Instant? = null,
    /** False for an entry that only has a day (a backdated check-in, #312): then no time of day is shown. */
    val timeKnown: Boolean = true,
    /** The account it was saved with (#418). Null when saved signed out, and for older ones whose account isn't known. */
    val ownerId: String? = null,
) {
    /** The check-in date: when it was saved here, else when it reached the server, else the date of the flight or sighting. */
    val enteredAt: Instant
        get() = savedAt ?: syncedAt ?: occurredAt

    /** What to show as the title: the registration, the route or the airport. */
    val title: String
        get() = when (kind) {
            "flown" -> "${originCode ?: "?"} → ${destinationCode ?: "?"}"
            "airport" -> airportCode ?: "?"
            else -> registration ?: typeIcao ?: "?"
        }
}

/** The account ids that appear in the names of per-account settings, such as "firstSeen.<id>". */
fun accountIdsIn(keys: Collection<String>): Set<String> {
    val id = Regex("[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")
    return keys.flatMap { key -> id.findAll(key).map { it.value.lowercase() }.toList() }.toSet()
}

/** A photo waiting on the phone to go up with its check-in. The JPEG has no metadata. */
data class LocalPhoto(val id: UUID, val checkInId: UUID, val jpeg: ByteArray, val width: Int, val height: Int)

/** How often this aircraft has been seen, counting the check-in just saved. */
sealed class History {
    object FirstTime : History()
    /** [lastPlace] is the airport code of the latest earlier entry, when it has one (a flight has none). */
    data class SeenBefore(val count: Int, val lastSeen: Instant, val lastPlace: String? = null) : History()
}

data class SpottedResult(val id: UUID, val subject: String, val history: History)

/**
 * The check-ins on the phone and the outbox in one small database: every check-in is saved here first, so the app
 * works offline, and the rows that are still [SyncState.PENDING] are what gets uploaded.
 * [path] may be ":memory:" in tests.
 */
class CheckInStore private constructor(private val connection: SQLiteConnection, private val tracks: FlightTrackFiles? = null) {
    private val lock = Mutex()

    /** The signed-in account's id, or null when signed out. Every check-in keeps the one it was saved with. */
    var owner: () -> String? = { null }

    /**
     * SQL for the check-ins the person on the phone works with, as on the iPhone: their own and those without an owner.
     * Signed out, all of them.
     */
    private fun mine(column: String = "owner_id"): String {
        val me = owner()?.lowercase() ?: return "1"
        return "($column IS NULL OR $column = '${me.replace("'", "''")}')"
    }

    private fun setOwner(id: UUID, user: String?) {
        if (user == null) return
        connection.prepare("UPDATE checkins SET owner_id = ? WHERE id = ?").use { it.bindText(1, user.lowercase()); it.bindText(2, id.toString()); it.step() }
    }

    /** Gives check-ins saved signed out to the account that is about to upload them, so a failed try can't pass them to another one. */
    suspend fun claim(ids: Collection<UUID>, user: String) = db {
        for (id in ids) {
            connection.prepare("UPDATE checkins SET owner_id = ? WHERE id = ? AND owner_id IS NULL").use {
                it.bindText(1, user.lowercase()); it.bindText(2, id.toString()); it.step()
            }
        }
    }

    /**
     * For check-ins saved before the phone kept their account (#418): when [known] and the restore records name exactly one
     * account, they are its. With none or several they stay without an owner, because nothing says whose they are.
     */
    suspend fun adoptOldCheckIns(known: Set<String>) = db {
        val accounts = known.map { it.lowercase() }.toMutableSet()
        connection.prepare("SELECT user_id FROM restored").use { while (it.step()) accounts += it.getText(0).lowercase() }
        val only = accounts.singleOrNull() ?: return@db
        connection.prepare("UPDATE checkins SET owner_id = ? WHERE owner_id IS NULL").use { it.bindText(1, only); it.step() }
    }

    /**
     * Saves a spotted check-in. Throws [IllegalArgumentException] without an aircraft. The registration is already
     * in its canonical form, because [Registration] only exists for valid input.
     */
    /** [now] is when it happened (a backdated sighting passes its own, #312); [timeKnown] is false for a day without a time. */
    suspend fun saveSpotted(
        draft: SpottedDraft, now: Instant = Instant.now(), id: UUID = Uuid7.generate(now.toEpochMilli()), timeKnown: Boolean = true,
    ): SpottedResult {
        require(draft.hasAircraft) { "A check-in needs a registration or a type." }
        require((draft.latitude == null) == (draft.longitude == null)) { "Latitude and longitude go together." }
        return db {
            val subject = draft.registration?.value ?: draft.typeIcao!!
            val before = timesSeen(subject, byRegistration = draft.registration != null, before = now)
            connection.prepare(
                """INSERT INTO checkins (id, kind, occurred_at, registration, type_icao, airport_id, latitude, longitude, sync_state, airport_code, visit_id, spot_id, spot_name, saved_at, time_known)
                   VALUES (?, 'spotted', ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?)""",
            ).use {
                it.bindText(1, id.toString())
                it.bindLong(2, now.toEpochMilli())
                draft.registration?.let { r -> it.bindText(3, r.value) } ?: it.bindNull(3)
                draft.typeIcao?.let { t -> it.bindText(4, t.uppercase()) } ?: it.bindNull(4)
                draft.airportId?.let { a -> it.bindLong(5, a) } ?: it.bindNull(5)
                draft.latitude?.let { v -> it.bindDouble(6, v) } ?: it.bindNull(6)
                draft.longitude?.let { v -> it.bindDouble(7, v) } ?: it.bindNull(7)
                draft.airportCode?.let { v -> it.bindText(8, v) } ?: it.bindNull(8)
                draft.visitId?.let { v -> it.bindText(9, v.toString()) } ?: it.bindNull(9)
                draft.spotId?.let { v -> it.bindLong(10, v) } ?: it.bindNull(10)
                draft.spotName?.let { v -> it.bindText(11, v) } ?: it.bindNull(11)
                it.bindLong(12, System.currentTimeMillis())
                if (timeKnown) it.bindNull(13) else it.bindLong(13, 0)
                it.step()
            }
            setOwner(id, owner())
            SpottedResult(id, subject, before?.let { it.copy(count = it.count + 1) } ?: History.FirstTime)
        }
    }


    /** Saves an airport visit and says how often this airport was visited, counting this one. */
    suspend fun saveAirport(
        draft: AirportDraft, now: Instant = Instant.now(), id: UUID = Uuid7.generate(now.toEpochMilli()), timeKnown: Boolean = true,
    ): AirportResult {
        require((draft.latitude == null) == (draft.longitude == null)) { "Latitude and longitude go together." }
        return db {
            val before = visitsBefore(draft.place.airportId, now)
            insertAirport(
                id, draft.place, draft.context, now, draft.latitude, draft.longitude, tagged = draft.tagged, sourceId = draft.sourceId,
                spotId = draft.spotId, spotName = draft.spotName, timeKnown = timeKnown,
            )
            AirportResult(id, draft.place.code, (before?.first ?: 0) + 1, before?.second)
        }
    }

    private fun insertAirport(
        id: UUID, place: Place, context: VisitContext, at: Instant, latitude: Double?, longitude: Double?, flightId: UUID? = null,
        tagged: List<UUID> = emptyList(), sourceId: UUID? = null, spotId: Long? = null, spotName: String? = null, timeKnown: Boolean = true,
    ) {
        connection.prepare(
            """INSERT INTO checkins (id, kind, occurred_at, airport_id, airport_code, visit_context, latitude, longitude, sync_state, flight_id, tagged_ids, source_id, spot_id, spot_name, saved_at, time_known)
               VALUES (?, 'airport', ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?, ?)""",
        ).use {
            it.bindText(1, id.toString()); it.bindLong(2, at.toEpochMilli())
            it.bindLong(3, place.airportId); it.bindText(4, place.code); it.bindText(5, context.wire)
            latitude?.let { v -> it.bindDouble(6, v) } ?: it.bindNull(6)
            longitude?.let { v -> it.bindDouble(7, v) } ?: it.bindNull(7)
            flightId?.let { v -> it.bindText(8, v.toString()) } ?: it.bindNull(8)
            if (tagged.isEmpty()) it.bindNull(9) else it.bindText(9, tagged.joinToString(","))
            sourceId?.let { v -> it.bindText(10, v.toString()) } ?: it.bindNull(10)
            spotId?.let { v -> it.bindLong(11, v) } ?: it.bindNull(11)
            spotName?.let { v -> it.bindText(12, v) } ?: it.bindNull(12)
            it.bindLong(13, System.currentTimeMillis())
            if (timeKnown) it.bindNull(14) else it.bindLong(14, 0)
            it.step()
        }
        setOwner(id, owner())
    }

    /**
     * Saves a flight, plus an airport visit for each end of it, so the airports count as visited. [at] is the day of
     * the flight. Throws [IllegalArgumentException] when both ends are the same airport.
     */
    suspend fun saveFlown(draft: FlownDraft, at: Instant = Instant.now(), id: UUID = Uuid7.generate(at.toEpochMilli())): FlownResult {
        require(draft.origin.airportId != draft.destination.airportId) { "A flight needs two different airports." }
        return db {
            val earlier = count("kind = 'flown' AND origin_id = ? AND destination_id = ? AND ${mine()}") {
                it.bindLong(1, draft.origin.airportId); it.bindLong(2, draft.destination.airportId)
            }
            val number = draft.flightNumber?.filterNot { it.isWhitespace() }?.uppercase()?.ifEmpty { null }
            val seat = draft.seat?.trim()?.uppercase()?.ifEmpty { null }
            connection.prepare(
                """INSERT INTO checkins (id, kind, occurred_at, registration, type_icao, origin_id, destination_id, origin_code,
                                         destination_code, flight_number, cabin, seat, sync_state, tagged_ids, source_id, saved_at)
                   VALUES (?, 'flown', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?)""",
            ).use {
                it.bindText(1, id.toString()); it.bindLong(2, at.toEpochMilli())
                draft.registration?.let { r -> it.bindText(3, r.value) } ?: it.bindNull(3)
                draft.typeIcao?.let { t -> it.bindText(4, t.uppercase()) } ?: it.bindNull(4)
                it.bindLong(5, draft.origin.airportId); it.bindLong(6, draft.destination.airportId)
                it.bindText(7, draft.origin.code); it.bindText(8, draft.destination.code)
                number?.let { v -> it.bindText(9, v) } ?: it.bindNull(9)
                draft.cabin?.let { v -> it.bindText(10, v.wire) } ?: it.bindNull(10)
                seat?.let { v -> it.bindText(11, v) } ?: it.bindNull(11)
                if (draft.tagged.isEmpty()) it.bindNull(12) else it.bindText(12, draft.tagged.joinToString(","))
                draft.sourceId?.let { v -> it.bindText(13, v.toString()) } ?: it.bindNull(13)
                it.bindLong(14, System.currentTimeMillis())
                it.step()
            }
            setOwner(id, owner())
            insertAirport(Uuid7.generate(at.toEpochMilli()), draft.origin, VisitContext.DEPARTING, at, null, null, flightId = id)
            insertAirport(Uuid7.generate(at.toEpochMilli()), draft.destination, VisitContext.ARRIVING, at, null, null, flightId = id)
            FlownResult(id, "${draft.origin.code} → ${draft.destination.code}", earlier + 1)
        }
    }

    /**
     * Corrects the details of a saved flight and sends them again. The route, the day and the photos stay as they were.
     * Returns false when this phone has no such flight.
     */
    suspend fun updateFlown(
        id: UUID, registration: Registration?, typeIcao: String?, flightNumber: String?, cabin: CabinClass?, seat: String?,
        occurredAt: Instant? = null, tagged: List<UUID>? = null,
    ): Boolean = db {
        val number = flightNumber?.filterNot { it.isWhitespace() }?.uppercase()?.ifEmpty { null }
        val seatText = seat?.trim()?.uppercase()?.ifEmpty { null }
        var found = false
        connection.prepare("SELECT 1 FROM checkins WHERE id = ? AND kind = 'flown'").use {
            it.bindText(1, id.toString()); found = it.step()
        }
        if (!found) return@db false
        if (occurredAt != null) {
            // The airport visits a flight creates share its time and move with it. The server moves its copies the same way.
            connection.prepare(
                """UPDATE checkins SET occurred_at = ? WHERE kind = 'airport' AND visit_context IN ('departing', 'arriving')
                       AND (flight_id = ? OR (flight_id IS NULL
                         AND occurred_at = (SELECT occurred_at FROM checkins WHERE id = ?)
                         AND airport_id IN (SELECT origin_id FROM checkins WHERE id = ? UNION SELECT destination_id FROM checkins WHERE id = ?)
                         AND owner_id IS (SELECT owner_id FROM checkins WHERE id = ?)))""",
            ).use {
                it.bindLong(1, occurredAt.toEpochMilli())
                for (i in 2..6) it.bindText(i, id.toString())
                it.step()
            }
            connection.prepare("UPDATE checkins SET occurred_at = ? WHERE id = ?").use {
                it.bindLong(1, occurredAt.toEpochMilli()); it.bindText(2, id.toString()); it.step()
            }
        }
        connection.prepare(
            """UPDATE checkins SET registration = ?, type_icao = ?, flight_number = ?, cabin = ?, seat = ?,
                   sync_state = 'pending', reject_code = NULL WHERE id = ?""",
        ).use {
            registration?.let { r -> it.bindText(1, r.value) } ?: it.bindNull(1)
            typeIcao?.let { t -> it.bindText(2, t.uppercase()) } ?: it.bindNull(2)
            number?.let { v -> it.bindText(3, v) } ?: it.bindNull(3)
            cabin?.let { v -> it.bindText(4, v.wire) } ?: it.bindNull(4)
            seatText?.let { v -> it.bindText(5, v) } ?: it.bindNull(5)
            it.bindText(6, id.toString())
            it.step()
        }
        if (tagged != null) setTagged(id, tagged)
        true
    }

    /** Marks a check-in as having a time (null: the default) or only a day. */
    private fun setTimeKnown(id: UUID, known: Boolean) {
        connection.prepare("UPDATE checkins SET time_known = ? WHERE id = ?").use {
            if (known) it.bindNull(1) else it.bindLong(1, 0)
            it.bindText(2, id.toString()); it.step()
        }
    }

    /** An empty list is stored as empty text, so it clears the tags on the server, unlike null, which leaves them. */
    private fun setTagged(id: UUID, tagged: List<UUID>) {
        connection.prepare("UPDATE checkins SET tagged_ids = ? WHERE id = ?").use {
            it.bindText(1, tagged.joinToString(",")); it.bindText(2, id.toString()); it.step()
        }
    }

    /**
     * Corrects the aircraft of a saved sighting and sends it again. Needs a registration or a type, like a new sighting.
     * Returns false when this phone has no such sighting.
     */
    suspend fun updateSpotted(
        id: UUID, registration: Registration?, typeIcao: String?, spot: SpotChange = SpotChange.Keep,
        occurredAt: Instant? = null, timeKnown: Boolean? = null,
    ): Boolean = db {
        if (registration == null && typeIcao == null) return@db false
        var found = false
        connection.prepare("SELECT 1 FROM checkins WHERE id = ? AND kind = 'spotted'").use { it.bindText(1, id.toString()); found = it.step() }
        if (!found) return@db false
        connection.prepare("UPDATE checkins SET registration = ?, type_icao = ?, sync_state = 'pending', reject_code = NULL WHERE id = ?").use {
            registration?.let { r -> it.bindText(1, r.value) } ?: it.bindNull(1)
            typeIcao?.let { t -> it.bindText(2, t.uppercase()) } ?: it.bindNull(2)
            it.bindText(3, id.toString())
            it.step()
        }
        when (spot) {
            SpotChange.Keep -> {}
            is SpotChange.Set -> connection.prepare("UPDATE checkins SET spot_id = ?, spot_name = ? WHERE id = ?").use {
                it.bindLong(1, spot.id); it.bindText(2, spot.name); it.bindText(3, id.toString()); it.step()
            }
            SpotChange.Clear -> connection.prepare("UPDATE checkins SET spot_id = NULL, spot_name = NULL WHERE id = ?").use {
                it.bindText(1, id.toString()); it.step()
            }
        }
        if (occurredAt != null) connection.prepare("UPDATE checkins SET occurred_at = ? WHERE id = ?").use {
            it.bindLong(1, occurredAt.toEpochMilli()); it.bindText(2, id.toString()); it.step()
        }
        if (timeKnown != null) setTimeKnown(id, timeKnown)
        true
    }

    /** Remembers that a check-in of yours was linked to a friend's (the server did it: "Keep mine", #273). Nothing is sent. False when there is none. */
    suspend fun setSource(id: UUID, source: UUID): Boolean = db {
        var found = false
        connection.prepare("SELECT 1 FROM checkins WHERE id = ?").use { it.bindText(1, id.toString()); found = it.step() }
        if (!found) return@db false
        connection.prepare("UPDATE checkins SET source_id = ? WHERE id = ?").use { it.bindText(1, source.toString()); it.bindText(2, id.toString()); it.step() }
        true
    }

    /**
     * Takes the facts of a friend's flight over into one of your own flights ("Replace the flight data", #273): number, route, day, aircraft,
     * and the airports and day of the flight's two visits. The server did the same, so nothing is sent again. Seat, cabin, photos and the
     * saved route stay. False when there is no such flight.
     */
    suspend fun replaceFlightData(
        id: UUID, flightNumber: String?, origin: Place, destination: Place, occurredAt: Instant, registration: String?, typeIcao: String?, source: UUID,
    ): Boolean = db {
        var found = false
        connection.prepare("SELECT 1 FROM checkins WHERE id = ? AND kind = 'flown'").use { it.bindText(1, id.toString()); found = it.step() }
        if (!found) return@db false
        connection.prepare(
            "UPDATE checkins SET flight_number = ?, origin_id = ?, origin_code = ?, destination_id = ?, destination_code = ?, occurred_at = ?, " +
                "registration = ?, type_icao = ?, source_id = ? WHERE id = ?",
        ).use {
            flightNumber?.let { v -> it.bindText(1, v) } ?: it.bindNull(1)
            it.bindLong(2, origin.airportId); it.bindText(3, origin.code); it.bindLong(4, destination.airportId); it.bindText(5, destination.code)
            it.bindLong(6, occurredAt.toEpochMilli())
            registration?.let { v -> it.bindText(7, v) } ?: it.bindNull(7)
            typeIcao?.let { v -> it.bindText(8, v.uppercase()) } ?: it.bindNull(8)
            it.bindText(9, source.toString()); it.bindText(10, id.toString())
            it.step()
        }
        for ((visit, place) in listOf("departing" to origin, "arriving" to destination)) {
            connection.prepare("UPDATE checkins SET airport_id = ?, airport_code = ?, occurred_at = ? WHERE kind = 'airport' AND flight_id = ? AND visit_context = ?").use {
                it.bindLong(1, place.airportId); it.bindText(2, place.code); it.bindLong(3, occurredAt.toEpochMilli())
                it.bindText(4, id.toString()); it.bindText(5, visit)
                it.step()
            }
        }
        true
    }

    /**
     * Corrects the reason for a saved airport visit and sends it again. Returns false when this phone has no such visit.
     * A new [occurredAt] moves the visit and, by the same step, the sightings made during it (the server does the same). A visit of a
     * flight follows its flight and is not moved on its own.
     */
    suspend fun updateVisit(
        id: UUID, reason: VisitContext, tagged: List<UUID>? = null, occurredAt: Instant? = null, timeKnown: Boolean? = null,
    ): Boolean = db {
        var found = false
        connection.prepare("SELECT 1 FROM checkins WHERE id = ? AND kind = 'airport'").use { it.bindText(1, id.toString()); found = it.step() }
        if (!found) return@db false
        connection.prepare("UPDATE checkins SET visit_context = ?, sync_state = 'pending', reject_code = NULL WHERE id = ?").use {
            it.bindText(1, reason.wire); it.bindText(2, id.toString()); it.step()
        }
        if (tagged != null) setTagged(id, tagged)
        var own = false
        var old = 0L
        connection.prepare("SELECT occurred_at, flight_id IS NULL FROM checkins WHERE id = ?").use {
            it.bindText(1, id.toString()); if (it.step()) { old = it.getLong(0); own = it.getLong(1) != 0L }
        }
        if (own && occurredAt != null && occurredAt.toEpochMilli() != old) {
            val step = occurredAt.toEpochMilli() - old
            connection.prepare("UPDATE checkins SET occurred_at = occurred_at + ?, sync_state = 'pending', reject_code = NULL WHERE visit_id = ?").use {
                it.bindLong(1, step); it.bindText(2, id.toString()); it.step()
            }
            connection.prepare("UPDATE checkins SET occurred_at = ? WHERE id = ?").use {
                it.bindLong(1, occurredAt.toEpochMilli()); it.bindText(2, id.toString()); it.step()
            }
        }
        if (own && timeKnown != null) setTimeKnown(id, timeKnown)
        true
    }

    /**
     * Removes a check-in and its photos from this phone. Does nothing if there is none.
     * Deleting a flight also removes the two airport visits it created, as the server does. They are found the way
     * [updateFlown] finds them, and a visit stays while another flight at the same time still uses its airport.
     */
    suspend fun delete(id: UUID) = db {
        // The visits linked to the flight, and for visits without a link the ones found by time and airports.
        val visits = """SELECT v.id FROM checkins v, checkins f WHERE f.id = ? AND f.kind = 'flown' AND v.kind = 'airport'
               AND v.visit_context IN ('departing', 'arriving') AND (v.flight_id = f.id OR (v.flight_id IS NULL AND v.occurred_at = f.occurred_at AND v.owner_id IS f.owner_id
               AND v.airport_id IN (f.origin_id, f.destination_id)
               AND NOT EXISTS (SELECT 1 FROM checkins o WHERE o.kind = 'flown' AND o.id <> f.id AND o.occurred_at = f.occurred_at AND o.owner_id IS f.owner_id
                               AND v.airport_id IN (o.origin_id, o.destination_id))))"""
        for (sql in listOf("DELETE FROM photos WHERE checkin_id IN ($visits)", "DELETE FROM checkins WHERE id IN ($visits)")) {
            connection.prepare(sql).use { it.bindText(1, id.toString()); it.step() }
        }
        for (sql in listOf("DELETE FROM photos WHERE checkin_id = ?", "DELETE FROM checkins WHERE id = ?")) {
            connection.prepare(sql).use { it.bindText(1, id.toString()); it.step() }
        }
        tracks?.delete(id)
    }

    /** One check-in by id, or null. */
    suspend fun find(id: UUID): LocalCheckIn? = select("WHERE id = '$id'").firstOrNull()

    /** True when the server may already have this check-in, so deleting it needs the server too. */
    suspend fun mayBeOnServer(id: UUID): Boolean = db {
        var answer = false
        connection.prepare("SELECT sync_state, synced_at FROM checkins WHERE id = ?").use {
            it.bindText(1, id.toString())
            if (it.step()) answer = it.getText(0) == "synced" || !it.isNull(1)
        }
        answer
    }

    // Photos ----------------------------------------------------------------------------------------------------------

    /**
     * Removes this phone's copy of a photo (its id is the one the server knows), for a photo that was deleted from the
     * check-in. The room for photos is counted from these copies, and a photo that is still waiting is never uploaded.
     */
    suspend fun removePhoto(id: UUID) = db {
        connection.prepare("DELETE FROM photos WHERE id = ?").use { it.bindText(1, id.toString()); it.step() }
    }

    /** Keeps a photo with its check-in. Up to four go on one check-in; more are ignored. */
    suspend fun addPhoto(checkInId: UUID, jpeg: ByteArray, width: Int, height: Int, now: Instant = Instant.now()): UUID? = db {
        if (count("checkin_id = ?", table = "photos") { it.bindText(1, checkInId.toString()) } >= MAX_PHOTOS) return@db null
        val id = Uuid7.generate(now.toEpochMilli())
        connection.prepare(
            "INSERT INTO photos (id, checkin_id, jpeg, width, height, created_at, sync_state) VALUES (?, ?, ?, ?, ?, ?, 'pending')",
        ).use {
            it.bindText(1, id.toString()); it.bindText(2, checkInId.toString()); it.bindBlob(3, jpeg)
            it.bindLong(4, width.toLong()); it.bindLong(5, height.toLong()); it.bindLong(6, now.toEpochMilli())
            it.step()
        }
        id
    }

    /** Pending photos whose check-in the server already has, oldest first. A photo of a rejected check-in is rejected too. */
    suspend fun photosReadyToSend(): List<LocalPhoto> = db {
        connection.prepare(
            """UPDATE photos SET sync_state = 'rejected', reject_code = 'checkin_rejected'
               WHERE sync_state = 'pending' AND checkin_id IN (SELECT id FROM checkins WHERE sync_state = 'rejected')""",
        ).use { it.step() }
        connection.prepare(
            """SELECT p.id, p.checkin_id, p.jpeg, p.width, p.height FROM photos p
               JOIN checkins c ON c.id = p.checkin_id
               WHERE p.sync_state = 'pending' AND c.sync_state = 'synced' AND ${mine("c.owner_id")} ORDER BY p.created_at ASC""",
        ).use { s ->
            buildList {
                while (s.step()) add(LocalPhoto(UUID.fromString(s.getText(0)), UUID.fromString(s.getText(1)), s.getBlob(2), s.getLong(3).toInt(), s.getLong(4).toInt()))
            }
        }
    }

    suspend fun markPhoto(id: UUID, state: SyncState, code: String? = null) = db {
        connection.prepare("UPDATE photos SET sync_state = ?, reject_code = ? WHERE id = ?").use {
            it.bindText(1, state.name.lowercase())
            code?.let { c -> it.bindText(2, c) } ?: it.bindNull(2)
            it.bindText(3, id.toString())
            it.step()
        }
    }

    /** The photos of this check-in that have not gone up yet, oldest first, so the page can show them while they upload. */
    suspend fun pendingPhotos(checkInId: UUID): List<LocalPhoto> = db {
        connection.prepare(
            "SELECT id, checkin_id, jpeg, width, height FROM photos WHERE checkin_id = ? AND sync_state = 'pending' ORDER BY created_at ASC",
        ).use { s ->
            s.bindText(1, checkInId.toString())
            buildList {
                while (s.step()) add(LocalPhoto(UUID.fromString(s.getText(0)), UUID.fromString(s.getText(1)), s.getBlob(2), s.getLong(3).toInt(), s.getLong(4).toInt()))
            }
        }
    }

    /** How many photos this check-in has on this phone. */
    suspend fun photoCount(checkInId: UUID): Int = db { count("checkin_id = ?", table = "photos") { it.bindText(1, checkInId.toString()) } }

    private fun count(where: String, table: String = "checkins", bind: (SQLiteStatement) -> Unit): Int =
        connection.prepare("SELECT COUNT(*) FROM $table WHERE $where").use { bind(it); it.step(); it.getLong(0).toInt() }

    /** (count, last time) of the visits to this airport from before [before], or null. */
    private fun visitsBefore(airportId: Long, before: Instant): Pair<Int, Instant>? =
        connection.prepare(
            "SELECT COUNT(*), MAX(occurred_at) FROM checkins WHERE kind = 'airport' AND airport_id = ? AND occurred_at < ? AND ${mine()}",
        ).use {
            it.bindLong(1, airportId); it.bindLong(2, before.toEpochMilli())
            it.step()
            val count = it.getLong(0).toInt()
            if (count == 0) null else count to Instant.ofEpochMilli(it.getLong(1))
        }

    /**
     * The earlier sightings and flights of this aircraft from before [before], or null. By type (no registration),
     * every entry of the type counts, with or without a registration. The same rule as on the iPhone.
     * A backdated first sighting is a first time.
     */
    private fun timesSeen(subject: String, byRegistration: Boolean, before: Instant): History.SeenBefore? {
        val column = if (byRegistration) "registration" else "type_icao"
        return connection.prepare(
            """SELECT occurred_at, airport_code, COUNT(*) OVER () FROM checkins
               WHERE kind IN ('spotted', 'flown') AND occurred_at < ? AND $column = ? AND ${mine()}
               ORDER BY occurred_at DESC LIMIT 1""",
        ).use {
            it.bindLong(1, before.toEpochMilli()); it.bindText(2, if (byRegistration) subject else subject.uppercase())
            if (!it.step()) null
            else History.SeenBefore(it.getLong(2).toInt(), Instant.ofEpochMilli(it.getLong(0)), if (it.isNull(1)) null else it.getText(1))
        }
    }

    /**
     * Adds check-ins the server has and this phone doesn't, as [SyncState.SYNCED]. One this phone already has is left
     * as it is. Returns how many were added.
     */
    suspend fun restore(items: List<LocalCheckIn>, user: String? = null): Int = db {
        var added = 0
        for (c in items) {
            connection.prepare(
                """INSERT OR IGNORE INTO checkins (id, kind, occurred_at, registration, type_icao, airport_id, latitude, longitude,
                       sync_state, airport_code, origin_id, destination_id, origin_code, destination_code, flight_number, cabin, seat,
                       visit_context, synced_at, time_known)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'synced', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            ).use {
                it.bindText(1, c.id.toString()); it.bindText(2, c.kind); it.bindLong(3, c.occurredAt.toEpochMilli())
                fun text(i: Int, v: String?) = if (v == null) it.bindNull(i) else it.bindText(i, v)
                fun long(i: Int, v: Long?) = if (v == null) it.bindNull(i) else it.bindLong(i, v)
                fun double(i: Int, v: Double?) = if (v == null) it.bindNull(i) else it.bindDouble(i, v)
                text(4, c.registration); text(5, c.typeIcao); long(6, c.airportId); double(7, c.latitude); double(8, c.longitude)
                text(9, c.airportCode); long(10, c.originId); long(11, c.destinationId); text(12, c.originCode); text(13, c.destinationCode)
                text(14, c.flightNumber); text(15, c.cabin); text(16, c.seat); text(17, c.visitContext)
                it.bindLong(18, System.currentTimeMillis())
                if (c.timeKnown) it.bindNull(19) else it.bindLong(19, 0)
                it.step()
            }
            connection.prepare("SELECT changes()").use { it.step(); added += it.getLong(0).toInt() }
            // The server only sends an account its own: this also settles one that was here without an owner, or a wrong one.
            setOwner(c.id, user)
        }
        added
    }

    /**
     * Adds check-ins from a backup (#310) that this phone does not have, with every detail: [SyncState.PENDING] ones are sent
     * like new ones, [SyncState.SYNCED] ones (the server has them, #391) are not sent again. One this phone already has is left as it is. Returns the ids that were added.
     */
    suspend fun restoreFromBackup(items: List<LocalCheckIn>): Set<UUID> = db {
        val added = mutableSetOf<UUID>()
        for (c in items) {
            connection.prepare(
                """INSERT OR IGNORE INTO checkins (id, kind, occurred_at, registration, type_icao, airport_id, latitude, longitude,
                       sync_state, airport_code, origin_id, destination_id, origin_code, destination_code, flight_number, cabin, seat,
                       visit_context, flight_id, source_id, spot_id, spot_name, visit_id, saved_at, time_known, synced_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            ).use {
                fun text(i: Int, v: String?) = if (v == null) it.bindNull(i) else it.bindText(i, v)
                fun long(i: Int, v: Long?) = if (v == null) it.bindNull(i) else it.bindLong(i, v)
                fun double(i: Int, v: Double?) = if (v == null) it.bindNull(i) else it.bindDouble(i, v)
                val synced = c.syncState == SyncState.SYNCED
                it.bindText(1, c.id.toString()); it.bindText(2, c.kind); it.bindLong(3, c.occurredAt.toEpochMilli())
                text(4, c.registration); text(5, c.typeIcao); long(6, c.airportId); double(7, c.latitude); double(8, c.longitude)
                it.bindText(9, if (synced) "synced" else "pending")
                text(10, c.airportCode); long(11, c.originId); long(12, c.destinationId); text(13, c.originCode); text(14, c.destinationCode)
                text(15, c.flightNumber); text(16, c.cabin); text(17, c.seat); text(18, c.visitContext)
                text(19, c.flightId?.toString()); text(20, c.sourceId?.toString()); long(21, c.spotId); text(22, c.spotName)
                text(23, c.visitId?.toString()); long(24, c.savedAt?.toEpochMilli())
                if (c.timeKnown) it.bindNull(25) else it.bindLong(25, 0)
                long(26, if (synced) System.currentTimeMillis() else null)
                it.step()
            }
            var isNew = false
            connection.prepare("SELECT changes()").use { s -> s.step(); isNew = s.getLong(0) > 0 }
            // As on the iPhone: one the server has keeps the file's account, or gets the signed-in one; an unsent one has none.
            if (isNew) { added.add(c.id); if (c.syncState == SyncState.SYNCED) setOwner(c.id, c.ownerId ?: owner()) }
        }
        added
    }

    /** True once this person's check-ins were fetched from the server onto this phone. */
    suspend fun wasRestoredFor(user: String): Boolean = db {
        var found = false
        connection.prepare("SELECT 1 FROM restored WHERE user_id = ?").use { it.bindText(1, user); found = it.step() }
        found
    }

    suspend fun markRestored(user: String) = db {
        connection.prepare("INSERT OR IGNORE INTO restored (user_id) VALUES (?)").use { it.bindText(1, user); it.step() }
    }

    /** Forgets which accounts were fetched from the server, so the next sign-in fetches again and adds what is missing. */
    suspend fun forgetRestored() = db { connection.execSQL("DELETE FROM restored") }

    /** This account's check-ins (see [mine]), newest first. For the lists, the profile numbers and collections. */
    suspend fun all(): List<LocalCheckIn> = select("WHERE ${mine()} ORDER BY occurred_at DESC, id DESC")

    /** Every check-in on this phone, whoever saved it. For backups. */
    suspend fun everything(): List<LocalCheckIn> = select("ORDER BY occurred_at DESC, id DESC")

    /** Removes a deleted account's check-ins from this phone, with their photos and routes. Others stay. */
    suspend fun deleteAccount(user: String) {
        val theirs = everything().filter { it.ownerId == user.lowercase() }.map { it.id }
        db {
            for (id in theirs) {
                for (sql in listOf("DELETE FROM photos WHERE checkin_id = ?", "DELETE FROM checkins WHERE id = ?")) {
                    connection.prepare(sql).use { it.bindText(1, id.toString()); it.step() }
                }
                tracks?.delete(id)
            }
            connection.prepare("DELETE FROM restored WHERE user_id = ?").use { it.bindText(1, user); it.step() }
        }
    }

    /** Removes everything on this phone, for example after the account was deleted. */
    suspend fun deleteEverything() = db {
        connection.execSQL("DELETE FROM photos")
        connection.execSQL("DELETE FROM checkins")
        connection.execSQL("DELETE FROM restored")
        tracks?.deleteAll()
    }

    /** Newest first. */
    suspend fun recent(limit: Int = 50): List<LocalCheckIn> = select("WHERE ${mine()} ORDER BY occurred_at DESC, id DESC LIMIT $limit")

    /** The oldest not yet uploaded, in the order they were made. */
    suspend fun pending(limit: Int = 50): List<LocalCheckIn> =
        select("WHERE sync_state = 'pending' AND ${mine()} ORDER BY occurred_at ASC, id ASC LIMIT $limit")

    suspend fun markSynced(ids: Collection<UUID>) = setState(ids, "synced", null, syncedAt = System.currentTimeMillis())

    /**
     * Puts rejected flights back in the queue when the server refused a detail the outbox now leaves out when sending
     * (see [Outbox]), so flights an earlier version gave up on are sent again.
     */
    suspend fun reopenFixable() {
        val fixable = select("WHERE sync_state = 'rejected' AND kind = 'flown'").filter { Outbox.droppable(it.rejectCode, it) != null }
        db {
            for (c in fixable) connection.prepare("UPDATE checkins SET sync_state = 'pending', reject_code = NULL WHERE id = ?").use {
                it.bindText(1, c.id.toString())
                it.step()
            }
        }
    }

    suspend fun markRejected(id: UUID, code: String?) = setState(listOf(id), "rejected", code)

    private suspend fun setState(ids: Collection<UUID>, state: String, code: String?, syncedAt: Long? = null) = db {
        for (id in ids) {
            connection.prepare("UPDATE checkins SET sync_state = ?, reject_code = ?, synced_at = COALESCE(?, synced_at) WHERE id = ?").use {
                it.bindText(1, state)
                code?.let { c -> it.bindText(2, c) } ?: it.bindNull(2)
                syncedAt?.let { v -> it.bindLong(3, v) } ?: it.bindNull(3)
                it.bindText(4, id.toString())
                it.step()
            }
        }
    }

    private suspend fun select(tail: String): List<LocalCheckIn> = db {
        connection.prepare(
            """SELECT id, kind, occurred_at, registration, type_icao, airport_id, latitude, longitude, sync_state, reject_code,
                      airport_code, origin_id, destination_id, origin_code, destination_code, flight_number, cabin, seat, visit_context, flight_id, tagged_ids, source_id, spot_id, spot_name, visit_id, saved_at, synced_at, time_known, owner_id
               FROM checkins $tail""",
        ).use { s ->
            buildList {
                while (s.step()) {
                    add(
                        LocalCheckIn(
                            UUID.fromString(s.getText(0)), s.getText(1), Instant.ofEpochMilli(s.getLong(2)),
                            s.text(3), s.text(4), s.long(5), s.double(6), s.double(7),
                            SyncState.valueOf(s.getText(8).uppercase()), s.text(9),
                            s.text(10), s.long(11), s.long(12), s.text(13), s.text(14), s.text(15), s.text(16), s.text(17), s.text(18),
                            s.text(19)?.let(UUID::fromString),
                            s.text(20)?.let { list -> list.split(",").filter { it.isNotBlank() }.map(UUID::fromString) },
                            s.text(21)?.let(UUID::fromString),
                            s.long(22), s.text(23), s.text(24)?.let(UUID::fromString),
                            s.long(25)?.let(Instant::ofEpochMilli), s.long(26)?.let(Instant::ofEpochMilli), s.long(27) != 0L, s.text(28),
                        ),
                    )
                }
            }
        }
    }

    private fun SQLiteStatement.text(i: Int) = if (isNull(i)) null else getText(i)
    private fun SQLiteStatement.long(i: Int) = if (isNull(i)) null else getLong(i)
    private fun SQLiteStatement.double(i: Int) = if (isNull(i)) null else getDouble(i)

    private suspend fun <T> db(block: () -> T): T = withContext(Dispatchers.IO) { lock.withLock { block() } }

    fun close() = connection.close()

    companion object {
        /** The server takes at most four photos on one check-in. */
        const val MAX_PHOTOS = 4

        /** [tracks] is where the tracks of imported flights are kept on this phone; a check-in takes its track with it when it is deleted. */
        fun open(path: String, tracks: FlightTrackFiles? = null): CheckInStore {
            val connection = BundledSQLiteDriver().open(path)
            connection.execSQL("PRAGMA journal_mode = WAL")
            connection.execSQL(
                """CREATE TABLE IF NOT EXISTS checkins (
                     id TEXT PRIMARY KEY,
                     kind TEXT NOT NULL,
                     occurred_at INTEGER NOT NULL,
                     registration TEXT,
                     type_icao TEXT,
                     airport_id INTEGER,
                     latitude REAL,
                     longitude REAL,
                     sync_state TEXT NOT NULL DEFAULT 'pending',
                     reject_code TEXT
                   )""",
            )
            // Columns added after the first release open an existing database without a migration step.
            val have = buildSet {
                connection.prepare("PRAGMA table_info(checkins)").use { while (it.step()) add(it.getText(1)) }
            }
            for ((name, type) in listOf(
                "airport_code" to "TEXT", "origin_id" to "INTEGER", "destination_id" to "INTEGER", "origin_code" to "TEXT",
                "destination_code" to "TEXT", "flight_number" to "TEXT", "cabin" to "TEXT", "seat" to "TEXT",
                "visit_context" to "TEXT", "synced_at" to "INTEGER", "flight_id" to "TEXT", "tagged_ids" to "TEXT", "source_id" to "TEXT",
                "spot_id" to "INTEGER", "spot_name" to "TEXT", "visit_id" to "TEXT", "saved_at" to "INTEGER", "time_known" to "INTEGER",
                "owner_id" to "TEXT",
            )) if (name !in have) connection.execSQL("ALTER TABLE checkins ADD COLUMN $name $type")
            connection.execSQL("CREATE INDEX IF NOT EXISTS checkins_pending ON checkins (sync_state, occurred_at)")
            connection.execSQL(
                """CREATE TABLE IF NOT EXISTS photos (
                     id TEXT PRIMARY KEY,
                     checkin_id TEXT NOT NULL,
                     jpeg BLOB NOT NULL,
                     width INTEGER NOT NULL,
                     height INTEGER NOT NULL,
                     created_at INTEGER NOT NULL,
                     sync_state TEXT NOT NULL DEFAULT 'pending',
                     reject_code TEXT
                   )""",
            )
            connection.execSQL("CREATE TABLE IF NOT EXISTS restored (user_id TEXT PRIMARY KEY)")
            return CheckInStore(connection, tracks)
        }
    }
}
