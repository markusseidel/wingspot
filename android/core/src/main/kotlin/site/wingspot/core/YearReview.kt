package site.wingspot.core

import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlinx.serialization.Serializable

/**
 * The numbers of "Your year in review" (docs/YEAR-IN-REVIEW-PLAN.md). A value that is null means its line is hidden.
 * Shared with the iPhone app and checked against `contracts/test-vectors/year-review.json`.
 */
@Serializable
data class YearReview(
    /** The counted check-ins of the year, without the airport visits a flight adds. */
    val checkIns: Int,
    val tooThin: Boolean,
    val sightings: Int? = null,
    val flights: Int? = null,
    val visits: Int? = null,
    val daysOut: Int? = null,
    /** 1 is January. */
    val busiestMonth: Int? = null,
    val flightKm: Int? = null,
    /** The distance as a share of the way around the Earth. */
    val earthPercent: Int? = null,
    val longest: Leg? = null,
    val topRoute: Leg? = null,
    /** From the saved routes, for [flownRoutes] of the flights. */
    val flownKm: Int? = null,
    val flownRoutes: Int? = null,
    val airports: Int? = null,
    /** Country codes in alphabetical order. */
    val countries: List<String>? = null,
    val topAirport: Top? = null,
    val newAirports: Int? = null,
    val aircraft: Int? = null,
    val newAircraft: Int? = null,
    val topAircraft: Top? = null,
    val types: Int? = null,
    /** The type code. The screen shows the type's name when the reference data has it. */
    val topType: Top? = null,
    /** How many badges were unlocked or levelled up in the year. */
    val newBadges: Int? = null,
    /** Up to six of them, newest first. */
    val badges: List<String>? = null,
) {
    @Serializable
    data class Top(val name: String, val count: Int)

    /** A flight's airports in the direction it was flown, with its distance (longest flight) or how often (most flown route). */
    @Serializable
    data class Leg(val from: String, val to: String, val km: Int? = null, val count: Int? = null)

    /** What the reference data knows about an airport. */
    data class Place(val coordinate: GeoCoordinate, val country: String?)

    data class Badge(val id: String, val level: Int, val unlockedAt: Instant?)

    companion object {
        /** With fewer check-ins than this, a friendly page shows instead of the cards. */
        const val MINIMUM_CHECK_INS = 5
        private const val EARTH_KM = 40_075.0

        /** The year to show at this moment: the current one in December, the past one in January, otherwise none. */
        fun season(now: Instant, zone: ZoneId): Int? {
            val day = now.atZone(zone)
            return when (day.monthValue) {
                12 -> day.year
                1 -> day.year - 1
                else -> null
            }
        }

        /**
         * [all] is the whole logbook, because "new this year" needs the earlier years. It holds one account's check-ins
         * (`CheckIns.all` already filters them). [routeKm] is the flown length of each flight that has a saved route.
         * Calendar dates from java.time are always Gregorian.
         */
        fun of(
            all: List<LocalCheckIn>, year: Int, zone: ZoneId, airport: (Long) -> Place?,
            routeKm: Map<UUID, Double> = emptyMap(), badges: List<Badge> = emptyList(),
        ): YearReview {
            fun yearOf(at: Instant) = at.atZone(zone).year
            val logbook = CheckInStats.counted(all)
            val inYear = logbook.filter { yearOf(it.occurredAt) == year }
            val before = logbook.filter { yearOf(it.occurredAt) < year }

            // A flight also saves a departing and an arriving airport visit. Visits without a link are found by time and
            // airport, as `updateFlown` does. The owner is not compared: the list is already one account's.
            val flightAirports = mutableMapOf<Instant, MutableSet<Long>>()
            for (flight in logbook.filter { it.kind == "flown" }) {
                flightAirports.getOrPut(flight.occurredAt) { mutableSetOf() }.addAll(listOfNotNull(flight.originId, flight.destinationId))
            }
            val own = inYear.filterNot { entry ->
                entry.kind == "airport" && (entry.visitContext == "departing" || entry.visitContext == "arriving") &&
                    (entry.flightId != null || flightAirports[entry.occurredAt]?.contains(entry.airportId) == true)
            }
            val flown = inYear.filter { it.kind == "flown" }

            val days = own.map { it.occurredAt.atZone(zone).toLocalDate() }.toSet().size
            val months = own.groupingBy { it.occurredAt.atZone(zone).monthValue }.eachCount()
            val busiestMonth = if (months.size >= 2) months.entries.maxWith(compareBy({ it.value }, { it.key })).key else null

            // Flights. Equal distance or count: the most recent wins, then the first name.
            val places = flown.flatMap { listOfNotNull(it.originId, it.destinationId) }.toSet().associateWith(airport)
            fun name(flight: LocalCheckIn) = "${flight.originCode.orEmpty()}-${flight.destinationCode.orEmpty()}"
            val older = compareBy<LocalCheckIn> { it.occurredAt }.thenByDescending { name(it) }

            val measured = flown.mapNotNull { flight ->
                val from = places[flight.originId] ?: return@mapNotNull null
                val to = places[flight.destinationId] ?: return@mapNotNull null
                flight to Math.round(GreatCircle.distanceKm(from.coordinate, to.coordinate)).toInt()
            }
            val total = measured.sumOf { it.second }
            val share = total / EARTH_KM
            val longest = measured.maxWithOrNull(compareBy<Pair<LocalCheckIn, Int>> { it.second }.thenComparing({ it.first }, older))
                ?.takeIf { it.second > 0 }
                ?.let { (flight, km) -> Leg(flight.originCode.orEmpty(), flight.destinationCode.orEmpty(), km = km) }

            // Both directions are one route.
            val topRoute = flown.filter { it.originId != null && it.destinationId != null }
                .groupBy { setOf(it.originId, it.destinationId) }
                .values.map { list -> list.maxWith(older) to list.size }
                .maxWithOrNull(compareBy<Pair<LocalCheckIn, Int>> { it.second }.thenComparing({ it.first }, older))
                ?.takeIf { it.second >= 2 }
                ?.let { (latest, count) -> Leg(latest.originCode.orEmpty(), latest.destinationCode.orEmpty(), count = count) }

            val saved = flown.mapNotNull { routeKm[it.id] }
            val flownKm = positive(Math.round(saved.sum()).toInt())

            // Airports and aircraft, with the automatic visits, so they count as on the Profile and in Collections.
            val stats = CheckInStats.of(inYear)
            val collections = Collections.of(inYear)
            fun airportIds(list: List<LocalCheckIn>) = list.filter { it.kind == "spotted" || it.kind == "airport" }.mapNotNull { it.airportId }.toSet()
            val yearAirports = airportIds(inYear)
            val countries = yearAirports.mapNotNull { airport(it)?.country }.toSortedSet().toList()

            var newAirports: Int? = null
            var newAircraft: Int? = null
            if (before.isNotEmpty()) {
                val seen = airportIds(before) + before.filter { it.kind == "flown" }.flatMap { listOfNotNull(it.originId, it.destinationId) }
                newAirports = positive((yearAirports - seen).size)
                newAircraft = positive((inYear.mapNotNull { it.registration }.toSet() - before.mapNotNull { it.registration }.toSet()).size)
            }

            val unlocked = badges
                .filter { it.level > 0 && it.unlockedAt != null && yearOf(it.unlockedAt) == year }
                .sortedWith(compareByDescending<Badge> { it.unlockedAt }.thenBy { it.id })
                .map { it.id }

            return YearReview(
                checkIns = own.size,
                tooThin = own.size < MINIMUM_CHECK_INS,
                sightings = positive(own.count { it.kind == "spotted" }),
                flights = positive(flown.size),
                visits = positive(own.count { it.kind == "airport" }),
                daysOut = days.takeIf { it >= 2 },
                busiestMonth = busiestMonth,
                flightKm = positive(total),
                earthPercent = if (share >= 0.05) Math.round(share * 100).toInt() else null,
                longest = longest,
                topRoute = topRoute,
                flownKm = flownKm,
                flownRoutes = if (flownKm == null) null else saved.size,
                airports = positive(stats.airports),
                countries = countries.ifEmpty { null },
                topAirport = top(collections.airports),
                newAirports = newAirports,
                aircraft = positive(stats.aircraft),
                newAircraft = newAircraft,
                topAircraft = top(collections.aircraft),
                types = positive(stats.types),
                topType = top(collections.types),
                newBadges = positive(unlocked.size),
                badges = unlocked.take(6).ifEmpty { null },
            )
        }

        /** A result is never shown as zero. */
        private fun positive(value: Int) = value.takeIf { it > 0 }

        /** The lists are already in the fixed tie order. A "most …" line needs a count of 2. */
        private fun top(entries: List<CollectionEntry>) = entries.firstOrNull()?.takeIf { it.count >= 2 }?.let { Top(it.title, it.count) }
    }
}
