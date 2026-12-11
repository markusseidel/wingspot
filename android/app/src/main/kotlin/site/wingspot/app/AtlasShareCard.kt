package site.wingspot.app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.DashPathEffect
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextPaint
import site.wingspot.core.GeoCoordinate
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The picture of the Flight atlas that is shared: the shortest-way lines of the chosen year and the totals, 1080 x 1350.
 * Only great circles are drawn, never a stored route: a picture is public once it is shared (docs/ATLAS-AND-ANDROID-TABLETS.md, E1).
 * The same picture as on the iPad (AtlasShareCard.swift), three times its size in points.
 */
object AtlasShareCard {
    private const val WIDTH = 1080
    private const val HEIGHT = 1350
    private const val ORANGE = 0xFFFF6B1A.toInt()

    /** [totals] are value and label, in this order: flights, distance, airports, countries. */
    fun render(pairs: List<Pair<GeoCoordinate, GeoCoordinate>>, title: String, heading: String, totals: List<Pair<String, String>>, name: String, code: String?): Bitmap {
        val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawRect(0f, 0f, WIDTH.toFloat(), HEIGHT.toFloat(), Paint().apply {
            shader = LinearGradient(0f, 0f, 0f, HEIGHT.toFloat(), 0xFF0A1633.toInt(), 0xFF14244D.toInt(), Shader.TileMode.CLAMP)
        })
        val pad = 84f
        ShareCards.text(canvas, "Wingspotted", pad, 140f, 54f, 0xFFFFFFFF.toInt(), bold = true)
        val kicker = title.uppercase()
        val kickerPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 38f; typeface = Typeface.DEFAULT_BOLD; color = 0xFFFFFFFF.toInt() }
        val left = WIDTH - pad - kickerPaint.measureText(kicker) - 56f
        canvas.drawRoundRect(left, 96f, WIDTH - pad, 160f, 32f, 32f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ORANGE })
        canvas.drawText(kicker, left + 28f, 140f, kickerPaint)
        ShareCards.text(canvas, heading, pad, 290f, 102f, 0xFFFFFFFF.toInt(), bold = true)
        // The map area, 570 high.
        val area = android.graphics.RectF(pad, 340f, WIDTH - pad, 910f)
        canvas.drawRoundRect(area, 36f, 36f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x0FFFFFFF })
        drawLines(canvas, pairs, area)
        // The totals, four across.
        val cell = (WIDTH - 2 * pad) / totals.size
        totals.forEachIndexed { index, (value, label) ->
            val x = pad + index * cell
            val size = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = Typeface.DEFAULT_BOLD }.let { paint ->
                var s = 54f
                while (s > 30f) { paint.textSize = s; if (paint.measureText(value) <= cell - 12f) break; s -= 4f }
                s
            }
            ShareCards.text(canvas, value, x, 990f, size, ORANGE, bold = true)
            ShareCards.text(canvas, label, x, 1040f, 33f, 0xBFFFFFFF.toInt(), bold = false)
        }
        canvas.drawLine(pad, HEIGHT - 190f, WIDTH - pad, HEIGHT - 190f, Paint().apply { color = 0x33FFFFFF; strokeWidth = 3f })
        ShareCards.text(canvas, name, pad, HEIGHT - 110f, 48f, 0xFFFFFFFF.toInt(), bold = true)
        code?.let {
            val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 46f; typeface = Typeface.MONOSPACE; color = 0xBFFFFFFF.toInt() }
            canvas.drawText(it, WIDTH - pad - paint.measureText(it), HEIGHT - 110f, paint)
        }
        return bitmap
    }

    /** Longitude and latitude straight onto the plane, fitted into [area]. The same drawing as on the iPad. */
    private fun drawLines(canvas: Canvas, pairs: List<Pair<GeoCoordinate, GeoCoordinate>>, area: android.graphics.RectF) {
        val lines = pairs.map { greatCircle(it.first, it.second) }
        val all = lines.flatten()
        if (all.isEmpty()) return
        val lonSpan = max(all.maxOf { it.longitude } - all.minOf { it.longitude }, 20.0) * 1.16
        val latSpan = max(all.maxOf { it.latitude } - all.minOf { it.latitude }, 20.0) * 1.16
        val scale = min(area.width() / lonSpan, area.height() / latSpan)
        val centreLon = (all.maxOf { it.longitude } + all.minOf { it.longitude }) / 2
        val centreLat = (all.maxOf { it.latitude } + all.minOf { it.latitude }) / 2
        fun x(p: GeoCoordinate) = (area.centerX() + (p.longitude - centreLon) * scale).toFloat()
        fun y(p: GeoCoordinate) = (area.centerY() - (p.latitude - centreLat) * scale).toFloat()
        val path = Path()
        // One piece per line (a new one after a jump over the antimeridian), so the dashes run on.
        for (line in lines) line.forEachIndexed { i, p ->
            if (i == 0 || abs(p.longitude - line[i - 1].longitude) >= 180) path.moveTo(x(p), y(p)) else path.lineTo(x(p), y(p))
        }
        canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 4.5f; strokeCap = Paint.Cap.ROUND; color = (0xD9 shl 24) or (ORANGE and 0xFFFFFF)
            pathEffect = DashPathEffect(floatArrayOf(12f, 9f), 0f)
        })
        val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFFFFFFF.toInt() }
        for (p in pairs.flatMap { listOf(it.first, it.second) }.toSet()) canvas.drawCircle(x(p), y(p), 7.5f, dot)
    }

    /** Positions along the great circle from a to b, both ends included, about 150 km apart. */
    private fun greatCircle(a: GeoCoordinate, b: GeoCoordinate): List<GeoCoordinate> {
        val km = site.wingspot.core.GreatCircle.distanceKm(a, b)
        val angle = km / 6371.0088
        if (angle <= 0 || sin(angle) < 1e-9) return listOf(a, b)
        val steps = 2 * max(1, kotlin.math.ceil(km / 150.0 / 2).toInt())
        fun vector(p: GeoCoordinate): DoubleArray {
            val lat = Math.toRadians(p.latitude); val lon = Math.toRadians(p.longitude)
            return doubleArrayOf(kotlin.math.cos(lat) * kotlin.math.cos(lon), kotlin.math.cos(lat) * sin(lon), sin(lat))
        }
        val u = vector(a); val v = vector(b)
        return (0..steps).map { step ->
            val t = step.toDouble() / steps
            val s = sin((1 - t) * angle) / sin(angle); val e = sin(t * angle) / sin(angle)
            val x = s * u[0] + e * v[0]; val y = s * u[1] + e * v[1]; val z = s * u[2] + e * v[2]
            GeoCoordinate(Math.toDegrees(atan2(z, hypot(x, y))), Math.toDegrees(atan2(y, x)))
        }
    }
}
