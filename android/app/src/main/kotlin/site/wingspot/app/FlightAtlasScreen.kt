package site.wingspot.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.geometry.Offset
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.Dash
import com.google.android.gms.maps.model.Gap
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import com.google.maps.android.compose.Circle
import com.google.maps.android.compose.GoogleMap
import com.google.maps.android.compose.MapUiSettings
import com.google.maps.android.compose.Marker
import com.google.maps.android.compose.MarkerState
import com.google.maps.android.compose.Polyline
import com.google.maps.android.compose.rememberCameraPositionState
import java.time.ZoneId
import java.util.UUID
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import site.wingspot.core.FlightAtlas
import site.wingspot.core.ApiException
import site.wingspot.core.FlightTrack
import site.wingspot.core.GeoCoordinate
import site.wingspot.core.LocalCheckIn

/** How a route is drawn: the real way if one of its flights has a stored route, the shortest way if not. */
private class AtlasLine(val id: List<Long>, val points: List<GeoCoordinate>, val isFlown: Boolean, val count: Int)

/**
 * The Flight atlas (docs/ATLAS-AND-ANDROID-TABLETS.md): your own flights on a map, with a panel beside it. Wide windows only.
 * The same rules and the same panel as the iPad; the map is flat here.
 */
@Composable
fun FlightAtlasTab(app: WingspotApp, me: String?, local: List<LocalCheckIn>, reference: ReferenceState, social: SocialViewModel, onCheckIn: () -> Unit) {
    val flights = remember(local) { FlightAtlas.flightsOf(local) }
    if (flights.isEmpty()) {
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            EmptyState(R.drawable.ic_glyph_globe, stringResource(R.string.atlas_no_flights), stringResource(R.string.atlas_no_flights_text)) {
                Button(onClick = onCheckIn) { Text(stringResource(R.string.tab_check_in)) }
            }
        }
        return
    }
    // Friends' routes (E3): the people switched on, and only the flights the server lets this person see.
    val friendFlights = remember { androidx.compose.runtime.mutableStateMapOf<String, List<FlightAtlas.Flight>>() }
    var friendFailed by remember { mutableStateOf(false) }
    val following by produceState(emptyList<site.wingspot.core.Person>(), me) {
        value = if (me == null) emptyList() else try { app.social.following(me) } catch (e: ApiException) { emptyList() }
    }
    LaunchedEffect(app.prefs.atlasFriends) {
        friendFailed = false
        for (id in app.prefs.atlasFriends) if (id !in friendFlights) {
            try {
                friendFlights[id] = app.social.friendFlights(id).mapNotNull { row ->
                    val at = runCatching { java.time.OffsetDateTime.parse(row.occurredAt).toInstant() }.getOrNull() ?: return@mapNotNull null
                    FlightAtlas.Flight(UUID.randomUUID(), row.originId, row.destinationId, null, null, at)
                }
            } catch (e: ApiException) {
                app.prefs.setAtlasFriend(id, false)
                friendFailed = true
            }
        }
    }
    val ids = remember(flights, friendFlights.toMap()) {
        (flights + friendFlights.values.flatten()).flatMap { listOfNotNull(it.originId, it.destinationId) }.toSet()
    }
    // The airports and their countries come from the downloaded airport data, so this works offline.
    val places by produceState<Pair<Map<Long, site.wingspot.core.Airport>, Map<Long, String>>?>(null, ids, reference.database) {
        val db = reference.database ?: return@produceState
        value = withContext(Dispatchers.IO) {
            buildMap { for (id in ids) db.airport(id)?.let { put(id, it) } } to db.countryCodes(ids)
        }
    }
    val loaded = places
    if (loaded == null || loaded.first.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            if (reference.database != null) CircularProgressIndicator()
            else Text(stringResource(R.string.map_needs_data), modifier = Modifier.padding(24.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        return
    }
    val (airports, countries) = loaded

    // Stored routes by check-in, simplified. They are on this phone only.
    var tracks by remember { mutableStateOf<Map<UUID, List<GeoCoordinate>>>(emptyMap()) }
    var hasReadTracks by remember { mutableStateOf(false) }
    LaunchedEffect(flights) {
        val known = tracks
        tracks = withContext(Dispatchers.IO) {
            buildMap {
                for (flight in flights) if (app.tracks.has(flight.id)) {
                    val line = known[flight.id] ?: app.tracks.load(flight.id)?.takeIf { it.size >= 2 }?.let { FlightTrack.simplified(it, 1500.0) }
                    if (line != null) put(flight.id, line)
                }
            }
        }
        hasReadTracks = true
    }

    var year by rememberSaveable { mutableStateOf<Int?>(null) }
    var selectedPair by rememberSaveable { mutableStateOf<List<Long>?>(null) }
    // "Fly this route": set while a flight runs (docs/ATLAS-FLY-ROUTE-PLAN.md). Choosing another route or leaving ends it.
    var fly by remember { mutableStateOf<site.wingspot.core.FlyRoute?>(null) }
    LaunchedEffect(selectedPair) { fly = null }
    // The replay (E2): while it runs or is stepped, the flights up to and including this year count, whatever year is picked.
    var replayYear by remember { mutableStateOf<Int?>(null) }
    val zone = ZoneId.systemDefault()
    val allYears = remember(flights) { flights.map { it.at.atZone(zone).year }.distinct().sorted() }
    val counted = remember(flights, replayYear) { replayYear?.let { last -> flights.filter { it.at.atZone(zone).year <= last } } ?: flights }
    val atlas = remember(counted, year, replayYear, airports, countries) {
        FlightAtlas.of(
            counted, if (replayYear == null) year else null, zone,
            coordinate = { id -> airports[id]?.let { GeoCoordinate(it.latitude, it.longitude) } }, country = { countries[it] },
        )
    }
    // The chosen year can lose its last flight, and the chosen route can drop out with the year.
    LaunchedEffect(atlas) {
        if (year != null && year !in atlas.years) year = null
        if (selectedPair != null && atlas.routes.none { it.id == selectedPair }) selectedPair = null
    }
    val selected = atlas.routes.firstOrNull { it.id == selectedPair }
    // Their routes: only the shortest way, for the year or the replay that is shown, never a stored route.
    val friendLines = run {
        val theirs = app.prefs.atlasFriends.flatMap { friendFlights[it].orEmpty() }
            .filter { f -> replayYear.let { last -> last == null || f.at.atZone(zone).year <= last } }
        FlightAtlas.of(
            theirs, if (replayYear == null) year else null, zone,
            coordinate = { id -> airports[id]?.let { GeoCoordinate(it.latitude, it.longitude) } }, country = { null },
        ).routes.mapNotNull { route ->
            val a = airports[route.id[0]]; val b = airports[route.id[1]]
            if (a == null || b == null || a.id == b.id) null else listOf(GeoCoordinate(a.latitude, a.longitude), GeoCoordinate(b.latitude, b.longitude))
        }
    }
    val lines = remember(atlas, tracks, airports) {
        atlas.routes.mapNotNull { route ->
            val track = route.flights.firstNotNullOfOrNull { tracks[it.id] }
            val from = airports[route.id[0]]
            val to = airports[route.id[1]]
            when {
                track != null -> AtlasLine(route.id, track, true, route.flights.size)
                from != null && to != null && from.id != to.id ->
                    AtlasLine(route.id, listOf(GeoCoordinate(from.latitude, from.longitude), GeoCoordinate(to.latitude, to.longitude)), false, route.flights.size)
                else -> null
            }
        }
    }

    Row(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxHeight()) {
            AtlasMap(atlas, lines, friendLines, airports, selectedPair, fly, onFlightEnd = { fly = null }) { selectedPair = it }
        }
        Column(Modifier.width(320.dp).fillMaxHeight().padding(start = 16.dp)) {
            val unit = app.prefs.unit
            LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (selected != null) {
                    item {
                        TextButton(onClick = { selectedPair = null }, modifier = Modifier.testTag("atlas-all-routes")) { Text("‹ " + stringResource(R.string.atlas_all_routes)) }
                    }
                    item { Text(name(selected), style = MaterialTheme.typography.titleMedium) }
                    item {
                        val noMotion = android.provider.Settings.Global.getFloat(
                            androidx.compose.ui.platform.LocalContext.current.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f,
                        ) == 0f
                        val path = flightPath(selected, lines.firstOrNull { it.id == selected.id }, airports)
                        if (!noMotion && path != null) {
                            if (fly == null) {
                                TextButton(onClick = { fly = site.wingspot.core.FlyRoute(path.first, path.second) }, modifier = Modifier.testTag("atlas-fly")) {
                                    Text(stringResource(R.string.atlas_fly))
                                }
                            } else {
                                TextButton(onClick = { fly = null }, modifier = Modifier.testTag("atlas-stop-flight")) { Text(stringResource(R.string.atlas_stop_flight)) }
                            }
                        }
                    }
                    val byId = local.associateBy { it.id }
                    val places = airports.mapValues { GeoCoordinate(it.value.latitude, it.value.longitude) }
                    // A flight opens once the server has it, as in the collections.
                    items(selected.flights.mapNotNull { byId[it.id] }, key = { it.id }) { checkIn ->
                        FlightRow(app, checkIn, places) { social.open(Route.CheckInPage(checkIn.id.toString())) }
                    }
                } else {
                    if (hasReadTracks && tracks.isEmpty() && !app.prefs.atlasRouteNoteDismissed) item {
                        Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerHigh, MaterialTheme.shapes.medium).padding(12.dp)) {
                            Text(stringResource(R.string.atlas_route_note), style = MaterialTheme.typography.bodyMedium)
                            TextButton(onClick = app.prefs::dismissAtlasRouteNote) { Text(stringResource(R.string.ok)) }
                        }
                    }
                    item {
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            if (replayYear != null) FilterChip(selected = true, onClick = {}, label = { Text(replayYear.toString()) })
                            else {
                                FilterChip(selected = year == null, onClick = { year = null }, label = { Text(stringResource(R.string.atlas_all_time)) })
                                for (y in atlas.years) FilterChip(selected = year == y, onClick = { year = y }, label = { Text(y.toString()) })
                            }
                        }
                    }
                    item {
                        // About a second per year, oldest first; with animations off the button steps one year at a time.
                        val noMotion = android.provider.Settings.Global.getFloat(
                            androidx.compose.ui.platform.LocalContext.current.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f,
                        ) == 0f
                        var running by remember { mutableStateOf(false) }
                        LaunchedEffect(running) {
                            if (!running) return@LaunchedEffect
                            selectedPair = null
                            for (y in allYears) { replayYear = y; kotlinx.coroutines.delay(1000) }
                            replayYear = null; year = null; running = false
                        }
                        // Leaving the atlas ends the replay.
                        androidx.compose.runtime.DisposableEffect(Unit) { onDispose { replayYear = null } }
                        when {
                            running -> TextButton(onClick = { running = false; replayYear = null; year = null }, modifier = Modifier.testTag("atlas-replay")) { Text(stringResource(R.string.atlas_stop_replay)) }
                            noMotion -> TextButton(onClick = {
                                selectedPair = null
                                replayYear = allYears.firstOrNull { it > (replayYear ?: Int.MIN_VALUE) }
                                if (replayYear == null) year = null
                            }, modifier = Modifier.testTag("atlas-replay")) { Text(stringResource(R.string.atlas_next_year)) }
                            else -> TextButton(onClick = { running = true }, modifier = Modifier.testTag("atlas-replay")) { Text(stringResource(R.string.atlas_replay)) }
                        }
                    }
                    item { Total(R.string.atlas_flights, "%,d".format(atlas.flights)) }
                    item { Total(R.string.atlas_distance, unit.format(atlas.km)) }
                    item { Total(R.string.atlas_airports, "%,d".format(atlas.airportIds.size)) }
                    item { Total(R.string.atlas_countries, "%,d".format(atlas.countries.size)) }
                    if (me != null) item {
                        val context = androidx.compose.ui.platform.LocalContext.current
                        val scope = rememberCoroutineScope()
                        val title = year?.toString() ?: stringResource(R.string.atlas_all_time)
                        val heading = stringResource(R.string.tab_atlas)
                        val totals = listOf(
                            "%,d".format(atlas.flights) to stringResource(R.string.atlas_flights), unit.format(atlas.km) to stringResource(R.string.atlas_distance),
                            "%,d".format(atlas.airportIds.size) to stringResource(R.string.atlas_airports), "%,d".format(atlas.countries.size) to stringResource(R.string.atlas_countries),
                        )
                        // Only the shortest ways, never a stored route: a shared picture is public.
                        val pairs = atlas.routes.mapNotNull { route ->
                            val a = airports[route.id[0]]; val b = airports[route.id[1]]
                            if (a == null || b == null || a.id == b.id) null else GeoCoordinate(a.latitude, a.longitude) to GeoCoordinate(b.latitude, b.longitude)
                        }
                        TextButton(onClick = {
                            scope.launch { ShareCards.send(app, context, me, "") { name, code -> AtlasShareCard.render(pairs, title, heading, totals, name, code) } }
                        }, modifier = Modifier.testTag("atlas-share")) { Text(stringResource(R.string.invite_share)) }
                    }
                    if (following.isNotEmpty()) {
                        item { SectionHeader(stringResource(R.string.atlas_people), Modifier.padding(top = 8.dp)) }
                        items(following, key = { "person-" + it.id }) { person ->
                            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Text(person.who, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                                androidx.compose.material3.Switch(checked = person.id in app.prefs.atlasFriends, onCheckedChange = { app.prefs.setAtlasFriend(person.id, it) })
                            }
                        }
                        item {
                            Text(
                                stringResource(if (friendFailed) R.string.atlas_people_failed else R.string.atlas_people_note),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    item { SectionHeader(stringResource(R.string.atlas_routes), Modifier.padding(top = 8.dp)) }
                    items(atlas.routes, key = { it.id.toString() }) { route ->
                        Row(Modifier.fillMaxWidth().clickable { selectedPair = route.id }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(name(route), style = MaterialTheme.typography.bodyLarge)
                                route.km?.let { Text(unit.format(it), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                            }
                            Text("${route.flights.size}×", style = MaterialTheme.typography.bodyLarge)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Total(label: Int, value: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Text(stringResource(label), Modifier.weight(1f))
        Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private fun name(route: FlightAtlas.Route) = "${route.flights[0].originCode ?: "?"} – ${route.flights[0].destinationCode ?: "?"}"

/** Back into ±180°: the simplified routes go beyond it at the date line. */
private fun latLng(point: GeoCoordinate) = LatLng(point.latitude, point.longitude - 360 * (point.longitude / 360).roundToInt())

@Composable
private fun AtlasMap(
    atlas: FlightAtlas, lines: List<AtlasLine>, friends: List<List<GeoCoordinate>>, airports: Map<Long, site.wingspot.core.Airport>, selected: List<Long>?,
    fly: site.wingspot.core.FlyRoute?, onFlightEnd: () -> Unit, onSelect: (List<Long>?) -> Unit,
) {
    if (!BuildConfig.MAPS_KEY_SET) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text(stringResource(R.string.map_not_set_up), modifier = Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        return
    }
    val camera = rememberCameraPositionState { position = CameraPosition.fromLatLngZoom(LatLng(30.0, 10.0), 1.5f) }
    // Opens centred on the most used airport.
    val first = atlas.airportIds.firstOrNull()?.let { airports[it] }
    var isCentred by remember { mutableStateOf(false) }
    LaunchedEffect(first?.id) {
        if (!isCentred && first != null) {
            isCentred = true
            camera.move(CameraUpdateFactory.newLatLngZoom(LatLng(first.latitude, first.longitude), 3f))
        }
    }
    // The plane and the part already flown, while a flight runs.
    var frame by remember { mutableStateOf<site.wingspot.core.FlyRoute.Frame?>(null) }
    LaunchedEffect(fly) {
        val route = fly
        if (route == null) { frame = null; return@LaunchedEffect }
        val start = System.nanoTime()
        while (true) {
            val t = minOf(1.0, (System.nanoTime() - start) / 1e9 / route.duration)
            val f = route.frame(t)
            frame = f
            // A flat map: the distance becomes a zoom for a map about 1,000 px wide, the heading the bearing.
            val zoom = (ln(156_543.03 * max(0.2, cos(f.position.latitude * PI / 180)) / f.distanceKm) / ln(2.0)).coerceIn(1.5, 14.0)
            camera.move(CameraUpdateFactory.newCameraPosition(CameraPosition.Builder().target(LatLng(f.position.latitude, f.position.longitude)).zoom(zoom.toFloat()).tilt(f.pitch.toFloat()).bearing(f.heading.toFloat()).build()))
            if (t >= 1.0) break
            kotlinx.coroutines.delay(33)
        }
        kotlinx.coroutines.delay(1000)
        onFlightEnd()
    }
    // Choosing a route turns the map to it, tilted a little. Also when a flight ends.
    LaunchedEffect(selected, fly == null) {
        if (fly != null) return@LaunchedEffect
        val line = lines.firstOrNull { it.id == selected } ?: return@LaunchedEffect
        val ends = selected.orEmpty().mapNotNull { airports[it] }.map { LatLng(it.latitude, it.longitude) }
        val bounds = LatLngBounds.builder().apply { (ends + line.points.map(::latLng)).forEach { include(it) } }.build()
        try {
            camera.animate(CameraUpdateFactory.newLatLngBounds(bounds, 120))
            camera.animate(CameraUpdateFactory.newCameraPosition(CameraPosition.Builder(camera.position).tilt(40f).bearing(0f).build()))
        } catch (e: Exception) { /* not laid out yet: the view stays */ }
    }
    // The airport dots are drawn onto the map, about 5 dp in radius at any zoom.
    val density = LocalDensity.current.density
    fun dotMeters(latitude: Double) = 156_543.03 * cos(latitude * PI / 180) / 2.0.pow(camera.position.zoom.toDouble()) * 5 * density
    // The selected route is drawn last, so it lies on top.
    val ordered = lines.filter { it.id != selected } + lines.filter { it.id == selected }
    GoogleMap(
        modifier = Modifier.fillMaxSize(), cameraPositionState = camera,
        uiSettings = MapUiSettings(rotationGesturesEnabled = false, tiltGesturesEnabled = true, mapToolbarEnabled = false),
        onMapClick = { if (fly != null) onFlightEnd() else onSelect(null) },
    ) {
        frame?.let { f ->
            Polyline(points = f.flown.map(::latLng), geodesic = true, color = Color(0xFFFFCC00), width = 5 * density, zIndex = 3f)
            Marker(state = MarkerState(LatLng(f.position.latitude, f.position.longitude)), icon = planeIcon(f.heading.toFloat()), anchor = Offset(0.5f, 0.5f), flat = true, zIndex = 4f)
        }
        // Friends' routes: thin, dashed, blue, under your own.
        for (points in friends) Polyline(points = points.map(::latLng), geodesic = true, color = Color(0xCC00C7FF), width = 1.5f * density, pattern = listOf(Dash(8f), Gap(10f)))
        for (line in ordered) {
            val isSelected = line.id == selected
            // Solid: the route really flown. Dashed: the shortest way. Thicker when flown more often.
            Polyline(
                points = line.points.map(::latLng), geodesic = true, clickable = true, onClick = { onSelect(line.id) },
                color = if (selected == null) Color(0xFFFF9500) else if (isSelected) Color(0xFFFFCC00) else Color(0x59FF9500),
                width = (2 + min(line.count - 1, 3) + (if (isSelected) 2 else 0)) * density,
                pattern = if (line.isFlown) null else listOf(Dash(14f), Gap(12f)), zIndex = if (isSelected) 1f else 0f,
            )
        }
        for (id in atlas.airportIds) airports[id]?.let {
            Circle(center = LatLng(it.latitude, it.longitude), radius = dotMeters(it.latitude), fillColor = Color.White, strokeColor = Color(0xFF8E8E93), strokeWidth = 2f, zIndex = 2f)
        }
    }
}

/** The line to fly for a route: the points and the length of the route. The same rules as the iPad (docs/ATLAS-FLY-ROUTE-PLAN.md). */
private fun flightPath(route: FlightAtlas.Route, line: AtlasLine?, airports: Map<Long, site.wingspot.core.Airport>): Pair<List<GeoCoordinate>, Int>? {
    val latest = route.flights.firstOrNull() ?: return null
    val origin = latest.originId?.let { airports[it] } ?: return null
    val destination = latest.destinationId?.let { airports[it] } ?: return null
    if (origin.id == destination.id || line == null) return null
    val from = GeoCoordinate(origin.latitude, origin.longitude)
    val to = GeoCoordinate(destination.latitude, destination.longitude)
    var points = if (line.points.size > 2) line.points else site.wingspot.core.GreatCircle.points(from, to, 50.0)
    // A stored route may run the other way round.
    if (site.wingspot.core.GreatCircle.distanceKm(points.first(), from) > site.wingspot.core.GreatCircle.distanceKm(points.last(), from)) points = points.reversed()
    return points to Math.round(site.wingspot.core.GreatCircle.distanceKm(from, to)).toInt()
}

/** A small white plane pointing along [heading], drawn once per degree. */
private val planeIcons = HashMap<Int, com.google.android.gms.maps.model.BitmapDescriptor>()

private fun planeIcon(heading: Float): com.google.android.gms.maps.model.BitmapDescriptor = planeIcons.getOrPut(heading.roundToInt() % 360) {
    val size = 72
    val bitmap = android.graphics.Bitmap.createBitmap(size, size, android.graphics.Bitmap.Config.ARGB_8888)
    val canvas = android.graphics.Canvas(bitmap)
    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE; style = android.graphics.Paint.Style.FILL }
    val shadow = android.graphics.Paint(paint).apply { color = 0x99000000.toInt() }
    // A plane pointing up, drawn into a square.
    val path = android.graphics.Path().apply {
        moveTo(36f, 4f); lineTo(42f, 26f); lineTo(66f, 42f); lineTo(66f, 50f); lineTo(42f, 44f); lineTo(40f, 58f); lineTo(50f, 66f)
        lineTo(50f, 70f); lineTo(36f, 66f); lineTo(22f, 70f); lineTo(22f, 66f); lineTo(32f, 58f); lineTo(30f, 44f); lineTo(6f, 50f)
        lineTo(6f, 42f); lineTo(30f, 26f); close()
    }
    canvas.rotate(heading, size / 2f, size / 2f)
    canvas.save(); canvas.translate(2f, 2f); canvas.drawPath(path, shadow); canvas.restore()
    canvas.drawPath(path, paint)
    com.google.android.gms.maps.model.BitmapDescriptorFactory.fromBitmap(bitmap)
}
