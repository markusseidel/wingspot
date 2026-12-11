package site.wingspot.core

import kotlin.math.asin
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

data class GeoCoordinate(val latitude: Double, val longitude: Double)

/** Great-circle math for flown distances and route badges, checked against `contracts/test-vectors/distances.json`. */
object GreatCircle {
    /** Mean Earth radius (IUGG). */
    const val EARTH_RADIUS_KM = 6371.0088

    /** Haversine distance in kilometres. */
    fun distanceKm(from: GeoCoordinate, to: GeoCoordinate): Double {
        val lat1 = Math.toRadians(from.latitude)
        val lat2 = Math.toRadians(to.latitude)
        val dLat = lat2 - lat1
        val dLon = Math.toRadians(to.longitude - from.longitude)
        val h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * EARTH_RADIUS_KM * asin(min(1.0, sqrt(h)))
    }

    /** Positions along the great circle from [a] to [b], both ends included, at most [stepKm] apart. The number of steps is even. */
    fun points(a: GeoCoordinate, b: GeoCoordinate, stepKm: Double): List<GeoCoordinate> {
        val angle = distanceKm(a, b) / EARTH_RADIUS_KM
        if (angle <= 0 || sin(angle) < 1e-9) return listOf(a, b)
        val steps = 2 * max(1, ceil(angle * EARTH_RADIUS_KM / stepKm / 2).toInt())
        fun vector(p: GeoCoordinate): DoubleArray {
            val lat = Math.toRadians(p.latitude); val lon = Math.toRadians(p.longitude)
            return doubleArrayOf(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
        }
        val u = vector(a); val v = vector(b)
        return (0..steps).map { step ->
            val t = step.toDouble() / steps
            val s = sin((1 - t) * angle) / sin(angle); val e = sin(t * angle) / sin(angle)
            val x = s * u[0] + e * v[0]; val y = s * u[1] + e * v[1]; val z = s * u[2] + e * v[2]
            GeoCoordinate(Math.toDegrees(atan2(z, hypot(x, y))), Math.toDegrees(atan2(y, x)))
        }
    }

    fun crossesEquator(from: GeoCoordinate, to: GeoCoordinate) = (from.latitude < 0) != (to.latitude < 0)

    fun crossesAntimeridian(from: GeoCoordinate, to: GeoCoordinate) = abs(to.longitude - from.longitude) > 180
}
