package site.wingspot.app

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import java.time.Instant
import java.time.LocalDate
import java.time.Month
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import site.wingspot.core.BadgeProgress
import site.wingspot.core.FlightTrack
import site.wingspot.core.GeoCoordinate
import site.wingspot.core.LocalCheckIn
import site.wingspot.core.Rank
import site.wingspot.core.ReferenceDatabase
import site.wingspot.core.UserProgress
import site.wingspot.core.YearReview

/** Whether "Your year in review" shows, and for which year (docs/YEAR-IN-REVIEW-PLAN.md, section 5). */
object YearReviewGate {
    const val FLAG = "year_review"

    /**
     * The moment the season is worked out for. A local debug build can force one, with the switch on:
     * `-PwingspotYearReview=2026-12-15`. The beta is a debug build too, but its workflow never passes that.
     */
    private val forced: Instant? =
        BuildConfig.YEAR_REVIEW_DATE.takeIf { it.isNotEmpty() }?.let { LocalDate.parse(it).atTime(12, 0).toInstant(ZoneOffset.UTC) }

    private val now: Instant get() = forced ?: Instant.now()

    fun year(flagOn: Boolean): Int? = if (flagOn || forced != null) YearReview.season(now, ZoneId.systemDefault()) else null

    /** In December the year is not over yet. */
    fun isSoFar(year: Int) = now.atZone(ZoneId.systemDefault()).year == year
}

/** The button on the Profile that opens the review. */
@Composable
fun YearReviewButton(onClick: () -> Unit) {
    Button(onClick = onClick, modifier = Modifier.fillMaxWidth().testTag("year-review")) { Text(stringResource(R.string.year_row)) }
}

private data class Loaded(val review: YearReview, val typeName: String?, val badges: List<BadgeProgress>, val level: Int?)

private suspend fun load(
    app: WingspotApp, local: List<LocalCheckIn>, database: ReferenceDatabase?, progress: UserProgress?, year: Int,
): Loaded = withContext(Dispatchers.Default) {
    val places = mutableMapOf<Long, YearReview.Place>()
    if (database != null) {
        val ids = local.flatMap { listOfNotNull(it.airportId, it.originId, it.destinationId) }.toSet()
        val countries = database.countryCodes(ids)
        for (id in ids) database.airport(id)?.let { places[id] = YearReview.Place(GeoCoordinate(it.latitude, it.longitude), countries[id]) }
    }
    val routes = withContext(Dispatchers.IO) {
        local.filter { it.kind == "flown" }.mapNotNull { flight ->
            app.tracks.load(flight.id)?.takeIf { it.size >= 2 }?.let { flight.id to FlightTrack.lengthKm(it) }
        }.toMap()
    }
    val review = YearReview.of(
        local, year, ZoneId.systemDefault(), airport = { places[it] }, routeKm = routes,
        badges = progress?.badges.orEmpty().map { YearReview.Badge(it.id, it.level, it.unlockedInstant()) },
    )
    val typeName = review.topType?.let { database?.aircraftType(it.name)?.name }
    val badges = review.badges.orEmpty().mapNotNull { id -> progress?.badges?.firstOrNull { it.id == id } }
    Loaded(review, typeName, badges, progress?.level)
}

private val ORANGE = Color(0xFFFF6B1A)
private val BACKGROUND = Brush.verticalGradient(listOf(Color(0xFF0A1633), Color(0xFF14244D)))

private enum class CardKind { YEAR, FLIGHTS, AIRPORTS, AIRCRAFT, BADGES, SUMMARY }

private fun cardsOf(review: YearReview) = buildList {
    add(CardKind.YEAR)
    if (review.flights != null) add(CardKind.FLIGHTS)
    if (review.airports != null) add(CardKind.AIRPORTS)
    if (review.aircraft != null || review.types != null) add(CardKind.AIRCRAFT)
    if (review.newBadges != null) add(CardKind.BADGES)
    add(CardKind.SUMMARY)
}

/** The full-screen cards, or one friendly page when the year has too few check-ins. [progress] is null signed out. */
@Composable
fun YearReviewDialog(
    app: WingspotApp, year: Int, local: List<LocalCheckIn>, database: ReferenceDatabase?, progress: UserProgress?, me: String?,
    onCheckIn: () -> Unit, onImport: () -> Unit, onClose: () -> Unit,
) {
    val loaded by produceState<Loaded?>(null, local, database, progress, year) { value = load(app, local, database, progress, year) }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        CompositionLocalProvider(LocalContentColor provides Color.White) {
            Box(Modifier.fillMaxSize().background(BACKGROUND).safeDrawingPadding()) {
                val current = loaded
                when {
                    current == null -> CircularProgressIndicator(Modifier.align(Alignment.Center), color = Color.White)
                    current.review.tooThin -> FriendlyPage(app, year, { onClose(); onCheckIn() }, { onClose(); onImport() })
                    else -> Cards(app, year, current, me)
                }
                val close = stringResource(R.string.close)
                TextButton(onClick = onClose, modifier = Modifier.align(Alignment.TopEnd).padding(end = 4.dp).semantics { contentDescription = close }.testTag("year-close")) {
                    Text("✕", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                }
            }
        }
    }
}

@Composable
private fun FriendlyPage(app: WingspotApp, year: Int, onCheckIn: () -> Unit, onImport: () -> Unit) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 96.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp), horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(stringResource(R.string.year_thin_title, year.toString()), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        Text(stringResource(R.string.year_thin_text, YearReview.MINIMUM_CHECK_INS, year.toString()), textAlign = TextAlign.Center, color = Color.White.copy(alpha = 0.8f))
        Button(onClick = onCheckIn, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.tab_check_in)) }
        if (app.prefs.kmlImportOn) OutlinedButton(onClick = onImport, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(R.string.year_import), color = Color.White)
        }
    }
}

@Composable
private fun Cards(app: WingspotApp, year: Int, loaded: Loaded, me: String?) {
    val cards = cardsOf(loaded.review)
    val pager = rememberPagerState { cards.size }
    val scope = rememberCoroutineScope()
    var sharing by remember { mutableStateOf(false) }
    if (sharing) YearSharePreview(app, shareModel(app, year, loaded), me) { sharing = false }
    Column(Modifier.fillMaxSize().padding(top = 48.dp)) {
        HorizontalPager(pager, Modifier.weight(1f).testTag("year-cards")) { index ->
            val position = stringResource(R.string.year_card_position, index + 1, cards.size)
            BoxWithConstraints(
                // A tap on the right half moves on, on the left half back, like a story. Screen readers swipe instead.
                Modifier.fillMaxSize().pointerInput(cards.size) {
                    detectTapGestures { offset ->
                        val step = if (offset.x < size.width / 2) -1 else 1
                        scope.launch { pager.animateScrollToPage((pager.currentPage + step).coerceIn(0, cards.size - 1)) }
                    }
                },
            ) {
                Column(
                    Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(32.dp),
                    verticalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterVertically),
                ) {
                    // One element for TalkBack: the card reads as its title and then its lines.
                    Column(
                        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { stateDescription = position },
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) { Card(app, year, cards[index], loaded) }
                    if (cards[index] == CardKind.SUMMARY) Button(onClick = { sharing = true }, modifier = Modifier.fillMaxWidth().testTag("year-share")) {
                        Text(stringResource(R.string.invite_share))
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
            repeat(cards.size) { Box(Modifier.size(8.dp).clip(CircleShape).background(if (it == pager.currentPage) Color.White else Color.White.copy(alpha = 0.35f))) }
        }
    }
}

/** The numbers and favourites of the summary card. */
@Composable
private fun shareModel(app: WingspotApp, year: Int, loaded: Loaded): YearShareModel {
    val review = loaded.review
    val locale: Locale = LocalConfiguration.current.locales[0]
    fun number(value: Int) = String.format(locale, "%,d", value)
    return YearShareModel(
        title = stringResource(R.string.year_share_title, year.toString()),
        numbers = listOfNotNull(
            stringResource(R.string.year_label_check_ins) to number(review.checkIns),
            review.flights?.let { stringResource(R.string.year_label_flights) to number(it) },
            review.flightKm?.let { stringResource(R.string.year_label_distance) to app.prefs.unit.format(it) },
            review.airports?.let { stringResource(R.string.year_label_airports) to number(it) },
            review.countries?.let { stringResource(R.string.year_label_countries) to number(it.size) },
            review.aircraft?.let { stringResource(R.string.year_label_aircraft) to number(it) },
        ),
        favourites = listOfNotNull(
            review.topType?.let { stringResource(R.string.year_label_favourite_type) to (loaded.typeName ?: it.name) },
            review.topAirport?.let { stringResource(R.string.year_label_top_airport) to it.name },
        ),
    )
}

@Composable
private fun CardLabel(text: String) =
    Text(text.uppercase(), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = ORANGE)

@Composable
private fun Big(value: String, caption: String) {
    Text(value, fontSize = if (value.length > 8) 44.sp else 64.sp, lineHeight = 72.sp, fontWeight = FontWeight.ExtraBold)
    Text(caption, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Normal, modifier = Modifier.padding(bottom = 8.dp))
}

@Composable
private fun Line(text: String) = Text(text, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Normal)

@Composable
private fun Note(text: String) = Text(text, style = MaterialTheme.typography.bodySmall, color = Color.White.copy(alpha = 0.7f))

@Composable
private fun Card(app: WingspotApp, year: Int, kind: CardKind, loaded: Loaded) {
    val review = loaded.review
    val unit = app.prefs.unit
    val locale: Locale = LocalConfiguration.current.locales[0]
    val yearText = year.toString()
    fun number(value: Int) = String.format(locale, "%,d", value)
    when (kind) {
        CardKind.YEAR -> {
            CardLabel(stringResource(R.string.year_title, yearText))
            if (YearReviewGate.isSoFar(year)) Text(stringResource(R.string.year_so_far), color = Color.White.copy(alpha = 0.7f))
            Big(number(review.checkIns), stringResource(R.string.year_check_ins_caption))
            review.sightings?.let { Line(stringResource(R.string.year_spotted, it)) }
            review.flights?.let { Line(stringResource(R.string.year_flights, it)) }
            review.visits?.let { Line(stringResource(R.string.year_visits, it)) }
            review.daysOut?.let { Line(stringResource(R.string.year_days_out, it)) }
            review.busiestMonth?.let { Line(stringResource(R.string.year_busiest_month, Month.of(it).getDisplayName(TextStyle.FULL_STANDALONE, locale))) }
        }
        CardKind.FLIGHTS -> {
            CardLabel(stringResource(R.string.year_your_flights))
            val km = review.flightKm
            if (km != null) {
                Big(unit.format(km), stringResource(R.string.year_flown_in, yearText))
                review.flights?.let { Line(stringResource(R.string.year_flights, it)) }
            } else {
                Big(number(review.flights ?: 0), stringResource(R.string.year_flights_caption))
            }
            review.earthPercent?.let {
                Line(if (it >= 100) stringResource(R.string.year_earth_times, String.format(locale, "%.1f", it / 100.0)) else stringResource(R.string.year_earth_percent, it))
            }
            review.longest?.let { leg -> leg.km?.let { Line(stringResource(R.string.year_longest, "${leg.from} → ${leg.to} · ${unit.format(it)}")) } }
            review.topRoute?.let { Line(stringResource(R.string.year_most_flown, "${it.from} ↔ ${it.to} · ${it.count}×")) }
            val flown = review.flownKm
            if (flown != null) Line(stringResource(R.string.year_real_distance, unit.format(flown), review.flownRoutes ?: 0, review.flights ?: 0))
        }
        CardKind.AIRPORTS -> {
            CardLabel(stringResource(R.string.year_your_airports))
            Big(number(review.airports ?: 0), stringResource(R.string.year_airports_caption))
            review.countries?.let { codes ->
                Line(stringResource(R.string.year_countries, codes.size))
                val names = codes.joinToString { Locale.Builder().setRegion(it).build().getDisplayCountry(locale) }
                Text(flags(codes), fontSize = 32.sp, lineHeight = 44.sp, modifier = Modifier.semantics { contentDescription = names })
            }
            review.topAirport?.let { Line(stringResource(R.string.year_most_visited, "${it.name} · ${it.count}×")) }
            review.newAirports?.let { Line(stringResource(R.string.year_new_airports, it)) }
        }
        CardKind.AIRCRAFT -> {
            CardLabel(stringResource(R.string.year_your_aircraft))
            val aircraft = review.aircraft
            if (aircraft != null) {
                Big(number(aircraft), stringResource(R.string.year_aircraft_caption))
                review.types?.let { Line(stringResource(R.string.year_types, it)) }
            } else {
                Big(number(review.types ?: 0), stringResource(R.string.year_types_caption))
            }
            review.newAircraft?.let { Line(stringResource(R.string.year_new_to_you, it)) }
            review.topAircraft?.let { Line(stringResource(R.string.year_seen_most, "${it.name} · ${it.count}×")) }
            review.topType?.let { Line(stringResource(R.string.year_favourite_type, loaded.typeName ?: it.name)) }
        }
        CardKind.BADGES -> {
            CardLabel(stringResource(R.string.year_your_badges))
            Big(number(review.newBadges ?: 0), stringResource(R.string.year_badges_caption))
            val languages = languages()
            for (badge in loaded.badges) Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                BadgeSymbol(badge.category, badge.level, badge.levels.size, 36)
                Text(badge.title(languages), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Normal)
            }
            loaded.level?.let { Line(stringResource(R.string.year_level, it, stringResource(rankTitle(Rank.of(it))))) }
        }
        CardKind.SUMMARY -> {
            CardLabel(stringResource(R.string.year_title, yearText))
            Line(stringResource(R.string.year_check_ins, review.checkIns))
            review.flights?.let { Line(stringResource(R.string.year_flights, it)) }
            review.flightKm?.let { Line(stringResource(R.string.year_distance, unit.format(it))) }
            review.airports?.let { Line(stringResource(R.string.year_airports, it)) }
            review.countries?.let { Line(stringResource(R.string.year_countries, it.size)) }
            review.aircraft?.let { Line(stringResource(R.string.year_aircraft, it)) }
            review.topType?.let { Line(stringResource(R.string.year_favourite_type, loaded.typeName ?: it.name)) }
            review.topAirport?.let { Line(stringResource(R.string.year_most_visited, it.name)) }
            Note(stringResource(R.string.year_from_phone))
            Note(stringResource(if (app.prefs.kmlImportOn) R.string.year_missing else R.string.year_missing_no_import))
        }
    }
}

/** Up to 12 flags, then "+3" for the rest. */
private fun flags(codes: List<String>): String {
    val shown = codes.take(12).joinToString(" ") { code ->
        code.uppercase().map { String(Character.toChars(127_397 + it.code)) }.joinToString("")
    }
    return if (codes.size > 12) "$shown +${codes.size - 12}" else shown
}
