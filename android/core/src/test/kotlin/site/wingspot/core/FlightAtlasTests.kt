package site.wingspot.core

import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.longOrNull

/** The made-up logbooks both apps are checked with. */
private val vectors: JsonObject by lazy {
    Json.parseToJsonElement(File("../../contracts/test-vectors/flight-atlas.json").readText()).jsonObject
}

private fun JsonObject.text(key: String) = this[key]?.jsonPrimitive?.takeIf { it.content != "null" }?.content

class FlightAtlasTests {
    @Test
    fun theSharedFlightAtlasCases() {
        val airports = vectors["airports"]!!.jsonObject
        fun airport(id: Long?) = id?.let { airports[it.toString()]?.jsonObject }
        val cases = vectors["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 9, "expected the shared vectors, found ${cases.size}")

        for (case in cases) {
            val name = case.text("name")
            val numbers = HashMap<UUID, Long>()
            val flights = case["flights"]!!.jsonArray.map { it.jsonObject }.map { entry ->
                val number = entry["id"]!!.jsonPrimitive.long
                val origin = entry["origin"]?.jsonPrimitive?.longOrNull
                val destination = entry["destination"]?.jsonPrimitive?.longOrNull
                val id = UUID.fromString("00000000-0000-0000-0000-%012d".format(number))
                numbers[id] = number
                FlightAtlas.Flight(
                    id, origin, destination, airport(origin)?.text("code"), airport(destination)?.text("code"),
                    Instant.parse(entry.text("at")!!),
                )
            }
            val atlas = FlightAtlas.of(
                flights, year = case["year"]?.jsonPrimitive?.intOrNull, zone = ZoneId.of(case.text("timeZone")!!),
                coordinate = { id ->
                    val found = airport(id)
                    val latitude = found?.get("lat")?.jsonPrimitive?.double
                    val longitude = found?.get("lon")?.jsonPrimitive?.double
                    if (latitude == null || longitude == null) null else GeoCoordinate(latitude, longitude)
                },
                country = { airport(it)?.text("country") },
            )
            val expected = case["expected"]!!.jsonObject
            assertEquals(expected["flights"]!!.jsonPrimitive.long.toInt(), atlas.flights, "$name: flights")
            assertEquals(expected["km"]!!.jsonPrimitive.long.toInt(), atlas.km, "$name: km")
            assertEquals(expected["years"]!!.jsonArray.map { it.jsonPrimitive.long.toInt() }, atlas.years, "$name: years")
            assertEquals(expected["airports"]!!.jsonArray.map { it.jsonPrimitive.long }, atlas.airportIds, "$name: airports")
            assertEquals(expected["countries"]!!.jsonArray.map { it.jsonPrimitive.content }, atlas.countries, "$name: countries")
            val expectedRoutes = expected["routes"]!!.jsonArray.map { it.jsonObject }
            assertEquals(expectedRoutes.size, atlas.routes.size, "$name: route count")
            for ((want, got) in expectedRoutes.zip(atlas.routes)) {
                assertEquals(want.text("name"), "${got.flights[0].originCode.orEmpty()}-${got.flights[0].destinationCode.orEmpty()}", "$name: route name")
                assertEquals(want["flights"]!!.jsonArray.map { it.jsonPrimitive.long }, got.flights.map { numbers[it.id] }, "$name: route flights")
                assertEquals(want["km"]?.jsonPrimitive?.longOrNull?.toInt(), got.km, "$name: route km")
            }
        }
    }

    @Test
    fun flightsOfTakesFlownCheckInsThatWereNotRefused() {
        val at = Instant.parse("2026-03-01T12:00:00Z")
        fun checkIn(kind: String, state: SyncState) = LocalCheckIn(
            id = UUID.randomUUID(), kind = kind, occurredAt = at, registration = null, typeIcao = null, airportId = null,
            latitude = null, longitude = null, syncState = state, rejectCode = null, airportCode = null, originId = 1,
            destinationId = 2, originCode = "FRA", destinationCode = "LHR", visitContext = null, flightId = null, timeKnown = true,
        )
        val flights = FlightAtlas.flightsOf(
            listOf(checkIn("flown", SyncState.SYNCED), checkIn("flown", SyncState.REJECTED), checkIn("sighting", SyncState.SYNCED)),
        )
        assertEquals(1, flights.size)
    }
}
