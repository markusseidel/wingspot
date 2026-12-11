package site.wingspot.core

import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlin.math.roundToInt

/**
 * The route list and totals of the Flight atlas (docs/IPAD-PLAN.md). The same rules as the iPad app, checked against
 * `contracts/test-vectors/flight-atlas.json`. Pass the flights that count, see [flightsOf].
 */
class FlightAtlas private constructor(
    /** Most flown first. Equal count: the most recent, then the first name. */
    val routes: List<Route>,
    /** Every year with a flight, newest first, whatever year is selected. */
    val years: List<Int>,
    val flights: Int,
    val km: Int,
    /** Most used first, then the lowest id. */
    val airportIds: List<Long>,
    /** Country codes in alphabetical order. */
    val countries: List<String>,
) {
    data class Flight(
        val id: UUID, val originId: Long?, val destinationId: Long?, val originCode: String?, val destinationCode: String?,
        val at: Instant,
    )

    /** The flights between two airports, both directions together. */
    class Route(
        /** Newest first. The first one gives the route its direction. */
        val flights: List<Flight>,
        /** The great-circle distance of one flight. Null when an airport is not known. */
        val km: Int?,
    ) {
        /** The two airports, lower id first. It stays the same when the year changes. */
        val id: List<Long> get() = listOf(flights[0].originId ?: 0, flights[0].destinationId ?: 0).sorted()
    }

    companion object {
        /** The flown check-ins of this account that the server did not refuse. */
        fun flightsOf(all: List<LocalCheckIn>): List<Flight> = CheckInStats.counted(all).filter { it.kind == "flown" }.map {
            Flight(it.id, it.originId, it.destinationId, it.originCode, it.destinationCode, it.occurredAt)
        }

        /** @param year the year to show, null for all time. */
        fun of(
            all: List<Flight>, year: Int?, zone: ZoneId,
            coordinate: (Long) -> GeoCoordinate?, country: (Long) -> String?,
        ): FlightAtlas {
            fun yearOf(flight: Flight) = flight.at.atZone(zone).year
            fun name(flight: Flight) = "${flight.originCode.orEmpty()}-${flight.destinationCode.orEmpty()}"
            // Newest first, then the name, then the id: the same order for every phone.
            val newestFirst = compareByDescending<Flight> { it.at }.thenBy { name(it) }.thenBy { it.id.toString() }

            val selected = all.filter { year == null || yearOf(it) == year }

            // A flight without both airports counts as a flight, but has no route.
            val pairs = HashMap<List<Long>, MutableList<Flight>>()
            for (flight in selected) {
                val origin = flight.originId ?: continue
                val destination = flight.destinationId ?: continue
                pairs.getOrPut(listOf(minOf(origin, destination), maxOf(origin, destination))) { mutableListOf() }.add(flight)
            }

            val uses = HashMap<Long, Int>()
            for ((pair, list) in pairs) for (id in pair.toSet()) uses[id] = (uses[id] ?: 0) + list.size
            val airportIds = uses.keys.sortedWith(compareByDescending<Long> { uses[it]!! }.thenBy { it })

            val found = pairs.map { (pair, list) ->
                val from = coordinate(pair[0])
                val to = coordinate(pair[1])
                val distance = if (from != null && to != null) GreatCircle.distanceKm(from, to).roundToInt() else null
                Route(list.sortedWith(newestFirst), distance)
            }
            val routes = found.sortedWith(
                compareByDescending<Route> { it.flights.size }.thenComparator { a, b -> newestFirst.compare(a.flights[0], b.flights[0]) },
            )
            return FlightAtlas(
                routes = routes,
                years = all.map(::yearOf).toSet().sortedDescending(),
                flights = selected.size,
                // Rounded per flight, then added up, as the Profile and the server do.
                km = found.sumOf { (it.km ?: 0) * it.flights.size },
                airportIds = airportIds,
                countries = airportIds.mapNotNull(country).toSet().sorted(),
            )
        }
    }
}
