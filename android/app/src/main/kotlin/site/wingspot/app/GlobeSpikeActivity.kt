package site.wingspot.app

import android.os.Bundle
import android.os.SystemClock
import android.view.Choreographer
import androidx.activity.ComponentActivity
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import site.wingspot.core.GeoCoordinate
import site.wingspot.core.GreatCircle

// G1 spike (docs/ANDROID-GLOBE-PLAN.md). Throwaway: never merged.
class GlobeSpikeActivity : ComponentActivity() {
    private lateinit var mapView: MapView
    private var map: MapLibreMap? = null

    private fun line(a: GeoCoordinate, b: GeoCoordinate, unwrap: Boolean): String {
        var pts = GreatCircle.points(a, b, 50.0)
        var prev = pts.first().longitude
        val out = pts.map { p ->
            var lon = p.longitude
            if (unwrap) { while (lon - prev > 180) lon -= 360; while (lon - prev < -180) lon += 360; prev = lon }
            "[$lon,${p.latitude}]"
        }
        return out.joinToString(",")
    }

    private fun style(): String {
        val lax = GeoCoordinate(33.94, -118.41); val fra = GeoCoordinate(50.03, 8.57); val syd = GeoCoordinate(-33.95, 151.18)
        val feats = """
        {"type":"Feature","properties":{"k":"solid"},"geometry":{"type":"LineString","coordinates":[${line(lax, fra, false)}]}},
        {"type":"Feature","properties":{"k":"dash"},"geometry":{"type":"LineString","coordinates":[${line(syd, lax, true)}]}}"""
        val dots = listOf(lax, fra, syd).joinToString(",") { """{"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[${it.longitude},${it.latitude}]}}""" }
        return """{
          "version":8,"projection":{"type":"globe"},
          "sources":{
            "sat":{"type":"raster","tileSize":256,"maxzoom":18,"tiles":["https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],"attribution":"Esri"},
            "lab":{"type":"raster","tileSize":256,"maxzoom":13,"tiles":["https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}"]},
            "lines":{"type":"geojson","data":{"type":"FeatureCollection","features":[$feats]}},
            "dots":{"type":"geojson","data":{"type":"FeatureCollection","features":[$dots]}}
          },
          "layers":[
            {"id":"bg","type":"background","paint":{"background-color":"#02040a"}},
            {"id":"sat","type":"raster","source":"sat"},
            {"id":"lab","type":"raster","source":"lab"},
            {"id":"solid","type":"line","source":"lines","filter":["==","k","solid"],"paint":{"line-color":"#FFCC00","line-width":3}},
            {"id":"dash","type":"line","source":"lines","filter":["==","k","dash"],"paint":{"line-color":"#00C7FF","line-width":2,"line-dasharray":[2,2]}},
            {"id":"dots","type":"circle","source":"dots","paint":{"circle-color":"#fff","circle-stroke-color":"#8E8E93","circle-stroke-width":2,"circle-radius":["interpolate",["linear"],["zoom"],0,3,6,8],"circle-pitch-alignment":"map"}}
          ]}"""
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        MapLibre.getInstance(this)
        mapView = MapView(this)
        setContentView(mapView)
        mapView.onCreate(savedInstanceState)
        mapView.getMapAsync { m ->
            map = m
            m.setStyle(org.maplibre.android.maps.Style.Builder().fromJson(style())) {
                m.cameraPosition = CameraPosition.Builder().target(LatLng(30.0, 10.0)).zoom(1.5).build()
                if (intent.getBooleanExtra("fly", false)) fly(m)
            }
        }
    }

    // Spike for point 4/5 of the plan: move the camera every frame (tilt, bearing, zoom) and log frame times.
    private fun fly(m: MapLibreMap) {
        val start = SystemClock.uptimeMillis(); var last = start; var worst = 0L; var n = 0
        val cb = object : Choreographer.FrameCallback {
            override fun doFrame(t: Long) {
                val now = SystemClock.uptimeMillis(); val e = (now - start) / 8000.0
                worst = maxOf(worst, now - last); last = now; n++
                if (e < 1.0) {
                    val lon = -118.4 + e * 127.0
                    m.moveCamera(CameraUpdateFactory.newCameraPosition(CameraPosition.Builder().target(LatLng(35.0 + e * 15, lon)).zoom(2.5 + 2 * Math.sin(e * Math.PI)).tilt(60.0 * Math.sin(e * Math.PI)).bearing(e * 80).build()))
                    Choreographer.getInstance().postFrameCallback(this)
                } else android.util.Log.i("GlobeSpike", "frames=$n worstFrameMs=$worst avgMs=${(now - start) / n}")
            }
        }
        Choreographer.getInstance().postFrameCallback(cb)
    }

    override fun onStart() { super.onStart(); mapView.onStart() }
    override fun onResume() { super.onResume(); mapView.onResume() }
    override fun onPause() { mapView.onPause(); super.onPause() }
    override fun onStop() { mapView.onStop(); super.onStop() }
    override fun onDestroy() { mapView.onDestroy(); super.onDestroy() }
    override fun onLowMemory() { super.onLowMemory(); mapView.onLowMemory() }
}
