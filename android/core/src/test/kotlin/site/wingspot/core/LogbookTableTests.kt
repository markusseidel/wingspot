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
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

private val logbookVectors: JsonObject by lazy {
    Json.parseToJsonElement(File("../../contracts/test-vectors/logbook-table.json").readText()).jsonObject
}

private fun JsonObject.str(key: String) = this[key]?.jsonPrimitive?.takeIf { it.content != "null" }?.content

class LogbookTableTests {
    @Test
    fun theSharedLogbookTableCases() {
        val numbers = HashMap<UUID, Int>()
        val rows = logbookVectors["rows"]!!.jsonArray.map { it.jsonObject }.map { row ->
            val number = row["id"]!!.jsonPrimitive.int
            val id = UUID.fromString("00000000-0000-0000-0000-" + number.toString().padStart(12, '0'))
            numbers[id] = number
            LogbookRow(
                id, LogbookRow.Kind.valueOf(row.str("kind")!!.uppercase()), Instant.parse(row.str("at")!!), row.str("route"),
                row.str("flight"), row.str("registration"), row.str("type"), row["km"]?.jsonPrimitive?.intOrNull,
            )
        }
        val cases = logbookVectors["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 15, "expected the shared vectors, found ${cases.size}")
        for (case in cases) {
            val shown = LogbookTable.rows(
                rows, case.str("text")!!, case.str("kind")?.let { LogbookRow.Kind.valueOf(it.uppercase()) },
                case["year"]?.jsonPrimitive?.intOrNull, ZoneId.of(case.str("timeZone")!!),
                LogbookTable.SortKey.valueOf(case.str("sort")!!.uppercase()), case["ascending"]!!.jsonPrimitive.boolean,
            )
            assertEquals(case["expected"]!!.jsonArray.map { it.jsonPrimitive.int }, shown.map { numbers[it.id] }, case.str("name"))
        }
    }
}
