package site.wingspot.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class Flightradar24Tests {
    @Test
    fun theLinksMatchTheSharedVector() {
        val links = Json.parseToJsonElement(File("../../contracts/test-vectors/flightradar24.json").readText()).jsonObject
        for ((key, build) in listOf<Pair<String, (String) -> String?>>("aircraft" to Flightradar24::aircraft, "flight" to Flightradar24::flight)) {
            for (case in links[key]!!.jsonArray.map { it.jsonObject }) {
                val input = case["input"]!!.jsonPrimitive.content
                assertEquals(case["url"]!!.jsonPrimitive.contentOrNull, build(input), "$key '$input'")
            }
        }
    }
}
