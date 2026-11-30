package site.wingspot.core

import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long

/** The made-up logbooks both apps are checked with. */
private val vectors: JsonObject by lazy {
    Json.parseToJsonElement(File("../../contracts/test-vectors/year-review.json").readText()).jsonObject
}

private fun JsonObject.text(key: String) = this[key]?.jsonPrimitive?.content
private fun JsonObject.flag(key: String) = this[key]?.jsonPrimitive?.boolean == true
private fun JsonObject.number(key: String) = this[key]?.jsonPrimitive?.long

private fun uuid(number: Long) = UUID.fromString("019a0000-0000-7000-8000-%012d".format(number))

private fun checkIn(entry: JsonObject, airports: JsonObject): LocalCheckIn {
    fun code(id: Long?) = id?.let { airports[it.toString()]?.jsonObject?.text("code") }
    return LocalCheckIn(
        id = uuid(entry.number("id")!!), kind = entry.text("kind")!!, occurredAt = Instant.parse(entry.text("at")!!),
        registration = entry.text("registration"), typeIcao = entry.text("type"), airportId = entry.number("airport"),
        latitude = null, longitude = null, syncState = if (entry.flag("refused")) SyncState.REJECTED else SyncState.SYNCED,
        rejectCode = null, airportCode = code(entry.number("airport")), originId = entry.number("origin"),
        destinationId = entry.number("destination"), originCode = code(entry.number("origin")),
        destinationCode = code(entry.number("destination")), visitContext = entry.text("reason"),
        flightId = entry.number("flight")?.let(::uuid), timeKnown = !entry.flag("dayOnly"),
    )
}

private fun JsonElement?.objects() = this?.jsonArray?.map { it.jsonObject }.orEmpty()

class YearReviewTests {
    @Test
    fun theSharedYearReviewCases() {
        val airports = vectors["airports"]!!.jsonObject
        val cases = vectors["cases"].objects()
        assertTrue(cases.size >= 15, "expected the shared vectors, found ${cases.size}")
        val json = Json { explicitNulls = false }
        for (case in cases) {
            val review = YearReview.of(
                case["checkIns"].objects().map { checkIn(it, airports) },
                year = case["year"]!!.jsonPrimitive.int, zone = ZoneId.of(case.text("timeZone")!!),
                airport = { id ->
                    val airport = airports[id.toString()]?.jsonObject
                    val latitude = airport?.get("lat")?.jsonPrimitive?.double
                    val longitude = airport?.get("lon")?.jsonPrimitive?.double
                    if (latitude == null || longitude == null) null
                    else YearReview.Place(GeoCoordinate(latitude, longitude), airport.text("country"))
                },
                routeKm = case["routes"]?.jsonObject?.entries?.associate { uuid(it.key.toLong()) to it.value.jsonPrimitive.double }.orEmpty(),
                badges = case["badges"].objects().map {
                    YearReview.Badge(it.text("id")!!, it["level"]!!.jsonPrimitive.int, it.text("unlockedAt")?.let(Instant::parse))
                },
            )
            assertEquals(case["expected"], json.encodeToJsonElement(YearReview.serializer(), review), case.text("name"))
        }
    }

    @Test
    fun theSharedSeasonCases() {
        for (season in vectors["season"].objects()) {
            val year = season["year"]!!.jsonPrimitive.intOrNull
            assertEquals(year, YearReview.season(Instant.parse(season.text("now")!!), ZoneId.of(season.text("timeZone")!!)), season.toString())
        }
    }

    @Test
    fun tenThousandCheckInsAreQuick() {
        val start = Instant.parse("2026-01-01T00:00:00Z")
        val entries = (0 until 10_000).map { n ->
            val flight = n % 2 == 0
            LocalCheckIn(
                id = UUID.randomUUID(), kind = if (flight) "flown" else "airport", occurredAt = start.plusSeconds(n / 2 * 3_000L),
                registration = "D-${n % 500}", typeIcao = "A320", airportId = if (flight) null else n % 300L, latitude = null,
                longitude = null, syncState = SyncState.SYNCED, rejectCode = null, airportCode = "X${n % 300}",
                originId = n % 300L, destinationId = (n + 1) % 300L, visitContext = if (flight) null else "arriving",
            )
        }
        val began = System.nanoTime()
        val review = YearReview.of(entries, 2026, ZoneOffset.UTC, airport = { id -> YearReview.Place(GeoCoordinate(id % 90.0, id % 180.0), "DE") })
        assertEquals(5_000, review.flights)
        assertTrue(System.nanoTime() - began < 5_000_000_000L)
    }
}
