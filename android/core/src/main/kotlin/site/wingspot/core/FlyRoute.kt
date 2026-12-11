package site.wingspot.core

import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The camera of "Fly this route" in the Flight atlas (docs/ATLAS-FLY-ROUTE-PLAN.md), the same rules as the iPad app,
 * checked against `contracts/test-vectors/fly-route.json`. The line must have points at most about 100 km apart: a
 * shortest way is first made dense.
 */
class FlyRoute(private val points: List<GeoCoordinate>, private val km: Int) {
    class Frame(
        val position: GeoCoordinate,
        /** Compass degrees, 0 to 360. */
        val heading: Double,
        val distanceKm: Double,
        val pitch: Double,
        /** The points behind the plane, then the plane: the part of the line already flown. */
        val flown: List<GeoCoordinate>,
    )

    private val cumulative: List<Double> = buildList {
        var sum = 0.0
        points.forEachIndexed { index, point ->
            if (index > 0) sum += GreatCircle.distanceKm(points[index - 1], point)
            add(sum)
        }
    }
    private val total get() = cumulative.lastOrNull() ?: 0.0

    /** Seconds for the whole flight. */
    val duration: Double get() = min(12.0, 6 + km / 2000.0)

    private fun position(length: Double): GeoCoordinate {
        if (points.size < 2) return points.firstOrNull() ?: GeoCoordinate(0.0, 0.0)
        val s = min(max(length, 0.0), total)
        val index = (0 until points.size - 1).firstOrNull { s <= cumulative[it + 1] } ?: (points.size - 2)
        val segment = cumulative[index + 1] - cumulative[index]
        val f = if (segment == 0.0) 0.0 else (s - cumulative[index]) / segment
        val a = points[index]
        val b = points[index + 1]
        return GeoCoordinate(a.latitude + f * (b.latitude - a.latitude), wrap(a.longitude + f * wrap(b.longitude - a.longitude)))
    }

    /** [progress] is the share of the flight time, 0 to 1. */
    fun frame(progress: Double): Frame {
        val t = min(max(progress, 0.0), 1.0)
        val s = smoothstep(t) * total
        val here = position(s)
        val ahead = min(total, s + 0.05 * total)
        val heading = when {
            total == 0.0 -> 0.0
            ahead - s > 1e-9 -> bearing(here, position(ahead))
            else -> bearing(position(max(0.0, s - 0.05 * total)), here)
        }
        // 1 at take-off and landing, 0 in cruise.
        val ends = if (t < 0.2) 1 - smoothstep(t / 0.2) else if (t > 0.8) smoothstep((t - 0.8) / 0.2) else 0.0
        val cruise = min(20_000.0, max(1_000.0, km * 2.5))
        val behind = points.filterIndexed { index, _ -> cumulative[index] < s }
        return Frame(here, heading, cruise + (300 - cruise) * ends, 35 + 30 * ends, behind + here)
    }

    private companion object {
        fun smoothstep(x: Double) = x * x * (3 - 2 * x)

        fun wrap(degrees: Double): Double {
            var value = degrees
            while (value >= 180) value -= 360
            while (value < -180) value += 360
            return value
        }

        fun bearing(a: GeoCoordinate, b: GeoCoordinate): Double {
            val p1 = Math.toRadians(a.latitude)
            val p2 = Math.toRadians(b.latitude)
            val dl = Math.toRadians(wrap(b.longitude - a.longitude))
            val y = sin(dl) * cos(p2)
            val x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
            return (Math.toDegrees(atan2(y, x)) + 360) % 360
        }
    }
}
