package site.wingspot.core

import java.time.Instant
import java.time.ZoneId
import java.util.UUID

/** One row of the check-in table on tablets. */
data class LogbookRow(
    val id: UUID, val kind: Kind, val at: Instant, val route: String?, val flightNumber: String?, val registration: String?,
    val type: String?, val km: Int?,
) {
    enum class Kind { FLOWN, SPOTTED, AIRPORT }
}

/**
 * Search, filter and sort of the check-in table (docs/LOGBOOK-TABLE-PLAN.md). The same rules as the iPad app, checked
 * against `contracts/test-vectors/logbook-table.json`.
 */
object LogbookTable {
    enum class SortKey { DATE, ROUTE, FLIGHT, REGISTRATION, TYPE, DISTANCE }

    /**
     * Every word of [text] must appear, in any case, in the route, flight number, registration or type. A row without a
     * value in the sorted column comes last in either direction. Equal values: newer first, then the lower id.
     */
    fun rows(
        rows: List<LogbookRow>, text: String, kind: LogbookRow.Kind?, year: Int?, zone: ZoneId, sortedBy: SortKey, ascending: Boolean,
    ): List<LogbookRow> {
        val words = text.lowercase().split(Regex("\\s+")).filter { it.isNotEmpty() }
        val shown = rows.filter { row ->
            if (kind != null && row.kind != kind) return@filter false
            if (year != null && row.at.atZone(zone).year != year) return@filter false
            val haystack = listOfNotNull(row.route, row.flightNumber, row.registration, row.type).joinToString("\n") { it.lowercase() }
            words.all { it in haystack }
        }
        val tie = compareByDescending<LogbookRow> { it.at }.thenBy { it.id.toString() }
        fun <T : Comparable<T>> by(value: (LogbookRow) -> T?) = Comparator<LogbookRow> { a, b ->
            val x = value(a); val y = value(b)
            when {
                x == null && y == null -> tie.compare(a, b)
                x == null -> 1
                y == null -> -1
                x == y -> tie.compare(a, b)
                else -> if (ascending) x.compareTo(y) else y.compareTo(x)
            }
        }
        fun lower(value: String?) = value?.takeIf { it.isNotEmpty() }?.lowercase()
        val order = when (sortedBy) {
            SortKey.DATE -> by<Instant> { it.at }
            SortKey.ROUTE -> by { lower(it.route) }
            SortKey.FLIGHT -> by { lower(it.flightNumber) }
            SortKey.REGISTRATION -> by { lower(it.registration) }
            SortKey.TYPE -> by { lower(it.type) }
            SortKey.DISTANCE -> by<Int> { it.km }
        }
        return shown.sortedWith(order)
    }
}
