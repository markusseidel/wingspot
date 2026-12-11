package site.wingspot.core

import java.io.File
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

private val flyVectors: JsonObject by lazy {
    Json.parseToJsonElement(File("../../contracts/test-vectors/fly-route.json").readText()).jsonObject
}

class FlyRouteTests {
    private fun close(expected: Double, actual: Double, tolerance: Double, label: String) =
        assertTrue(abs(expected - actual) < tolerance, "$label: expected $expected, got $actual")

    @Test
    fun theSharedFlyRouteCases() {
        val cases = flyVectors["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 5, "expected the shared vectors, found ${cases.size}")
        for (case in cases) {
            val name = case["name"]!!.jsonPrimitive.content
            val points = case["points"]!!.jsonArray.map { p -> p.jsonArray.let { GeoCoordinate(it[0].jsonPrimitive.double, it[1].jsonPrimitive.double) } }
            val route = FlyRoute(points, case["km"]!!.jsonPrimitive.int)
            close(case["duration"]!!.jsonPrimitive.double, route.duration, 1e-6, "$name duration")
            for (expected in case["frames"]!!.jsonArray.map { it.jsonObject }) {
                val progress = expected["progress"]!!.jsonPrimitive.double
                val frame = route.frame(progress)
                val label = "$name at $progress"
                close(expected["lat"]!!.jsonPrimitive.double, frame.position.latitude, 1e-4, "$label latitude")
                close(expected["lon"]!!.jsonPrimitive.double, frame.position.longitude, 1e-4, "$label longitude")
                close(expected["heading"]!!.jsonPrimitive.double, frame.heading, 0.01, "$label heading")
                close(expected["distanceKm"]!!.jsonPrimitive.double, frame.distanceKm, 0.1, "$label distance")
                close(expected["pitch"]!!.jsonPrimitive.double, frame.pitch, 0.01, "$label pitch")
                assertEquals(expected["flown"]!!.jsonPrimitive.int, frame.flown.size, "$label flown")
            }
        }
    }
}
