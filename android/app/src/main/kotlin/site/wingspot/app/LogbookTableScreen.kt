package site.wingspot.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.ui.graphics.Color
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.UUID
import site.wingspot.core.GeoCoordinate
import site.wingspot.core.GreatCircle
import site.wingspot.core.LocalCheckIn
import site.wingspot.core.LogbookRow
import site.wingspot.core.LogbookTable
import site.wingspot.core.SyncState

/**
 * The check-in history as a table in a wide window (docs/LOGBOOK-TABLE-PLAN.md), the same columns, search, kind, year and
 * sort as on the iPad. A narrow window keeps the list of [CheckInHistoryPage]. Edit and delete stay in the row's menu.
 * A row opens its check-in in a pane beside the table (docs/LOGBOOK-OPEN-CHECKIN-PLAN.md).
 */
@Composable
fun CheckInTable(
    app: WingspotApp, state: CheckInState, model: CheckInViewModel, reference: ReferenceState, social: SocialViewModel, me: String?, onBack: () -> Unit,
) {
    val zone = ZoneId.systemDefault()
    var search by remember { mutableStateOf("") }
    var kind by remember { mutableStateOf<LogbookRow.Kind?>(null) }
    var year by remember { mutableStateOf<Int?>(null) }
    var sort by remember { mutableStateOf(LogbookTable.SortKey.DATE) }
    var ascending by remember { mutableStateOf(false) }
    val km = remember { mutableStateMapOf<UUID, Int>() }
    var deleting by remember { mutableStateOf<LocalCheckIn?>(null) }
    // The check-in open beside the table (docs/LOGBOOK-OPEN-CHECKIN-PLAN.md).
    var selected by remember { mutableStateOf<UUID?>(null) }

    // The shortest way of each flight, as in the atlas.
    LaunchedEffect(state.all, reference.database) {
        val db = reference.database ?: return@LaunchedEffect
        val points = HashMap<Long, GeoCoordinate>()
        km.clear()
        for (c in state.all) {
            val a = c.originId ?: continue
            val b = c.destinationId ?: continue
            if (c.kind != "flown") continue
            for (id in listOf(a, b)) if (id !in points) db.airport(id)?.let { points[id] = GeoCoordinate(it.latitude, it.longitude) }
            val from = points[a] ?: continue
            val to = points[b] ?: continue
            km[c.id] = GreatCircle.distanceKm(from, to).let { Math.round(it).toInt() }
        }
    }

    val byId = state.all.associateBy { it.id }
    val rows = state.all.map { c ->
        LogbookRow(
            c.id, when (c.kind) { "flown" -> LogbookRow.Kind.FLOWN; "airport" -> LogbookRow.Kind.AIRPORT; else -> LogbookRow.Kind.SPOTTED },
            c.occurredAt, if (c.kind == "flown") "${c.originCode ?: "?"} → ${c.destinationCode ?: "?"}" else c.airportCode,
            c.flightNumber, c.registration, c.typeIcao, km[c.id],
        )
    }
    val years = state.all.map { it.occurredAt.atZone(zone).year }.distinct().sortedDescending()
    val shown = LogbookTable.rows(rows, search, kind, year, zone, sort, ascending)
    // A check-in that the filter or search has hidden closes its pane.
    val open = selected?.let { id -> if (shown.any { it.id == id }) byId[id] else null }
    fun sortBy(key: LogbookTable.SortKey) { if (sort == key) ascending = !ascending else { sort = key; ascending = key != LogbookTable.SortKey.DATE && key != LogbookTable.SortKey.DISTANCE } }

    Row(Modifier.fillMaxSize()) {
    Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PageHeader(stringResource(R.string.check_in_history), onBack)
        OutlinedTextField(
            search, { search = it }, Modifier.fillMaxWidth().testTag("logbook-search"), singleLine = true,
            label = { Text(stringResource(R.string.logbook_search)) },
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            FilterChip(kind == null, { kind = null }, { Text(stringResource(R.string.logbook_all)) })
            FilterChip(kind == LogbookRow.Kind.FLOWN, { kind = LogbookRow.Kind.FLOWN }, { Text(stringResource(R.string.flown_title)) })
            FilterChip(kind == LogbookRow.Kind.SPOTTED, { kind = LogbookRow.Kind.SPOTTED }, { Text(stringResource(R.string.spotted_title)) })
            FilterChip(kind == LogbookRow.Kind.AIRPORT, { kind = LogbookRow.Kind.AIRPORT }, { Text(stringResource(R.string.airport_title)) })
            var open by remember { mutableStateOf(false) }
            Box {
                FilterChip(year != null, { open = true }, { Text(year?.toString() ?: stringResource(R.string.logbook_all_time)) })
                DropdownMenu(open, { open = false }) {
                    DropdownMenuItem({ Text(stringResource(R.string.logbook_all_time)) }, { year = null; open = false })
                    for (y in years) DropdownMenuItem({ Text(y.toString()) }, { year = y; open = false })
                }
            }
            Box(Modifier.weight(1f))
            Text(stringResource(R.string.logbook_count, shown.size), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Header(R.string.col_date, LogbookTable.SortKey.DATE, sort, ascending, 150.dp, ::sortBy)
            Header(R.string.col_route, LogbookTable.SortKey.ROUTE, sort, ascending, 140.dp, ::sortBy)
            Header(R.string.col_flight, LogbookTable.SortKey.FLIGHT, sort, ascending, 90.dp, ::sortBy)
            Header(R.string.col_registration, LogbookTable.SortKey.REGISTRATION, sort, ascending, 120.dp, ::sortBy)
            Header(R.string.col_type, LogbookTable.SortKey.TYPE, sort, ascending, 80.dp, ::sortBy)
            Header(R.string.col_distance, LogbookTable.SortKey.DISTANCE, sort, ascending, 110.dp, ::sortBy)
            Text(stringResource(R.string.col_status), Modifier.weight(1f).padding(vertical = 8.dp), style = MaterialTheme.typography.labelLarge)
            Box(Modifier.size(48.dp))
        }
        HorizontalDivider()
        val format = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
        val formatTime = DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
        LazyColumn(Modifier.weight(1f)) {
            items(shown, key = { it.id }) { row ->
                val c = byId.getValue(row.id)
                Row(
                    Modifier.fillMaxWidth().background(if (c.id == selected) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent)
                        .clickable { selected = c.id }.testTag("row-${c.id}"),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Cell((if (c.timeKnown) formatTime else format).format(row.at.atZone(zone)), 150.dp)
                    Cell(row.route.orEmpty(), 140.dp, mono = true)
                    Cell(row.flightNumber.orEmpty(), 90.dp)
                    Cell(row.registration.orEmpty(), 120.dp)
                    Cell(row.type.orEmpty(), 80.dp)
                    Cell(row.km?.let { app.prefs.unit.format(it) }.orEmpty(), 110.dp)
                    Text(
                        stringResource(
                            when (c.syncState) {
                                SyncState.PENDING -> R.string.state_pending
                                SyncState.SYNCED -> R.string.state_synced
                                SyncState.REJECTED -> R.string.state_rejected
                            },
                        ),
                        Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                    var menu by remember { mutableStateOf(false) }
                    Box {
                        IconButton({ menu = true }, Modifier.size(48.dp).testTag("more-${c.id}")) { MoreIcon() }
                        DropdownMenu(menu, { menu = false }) {
                            if (c.kind == "flown") DropdownMenuItem({ Text(stringResource(R.string.edit_details)) }, { menu = false; model.edit(c.id) })
                            DropdownMenuItem({ Text(stringResource(R.string.delete)) }, { menu = false; deleting = c })
                        }
                    }
                }
                HorizontalDivider()
            }
        }
    }
    if (open != null) {
        VerticalDivider()
        Box(Modifier.width(400.dp).fillMaxHeight()) {
            // One that is still waiting or was not accepted has no page on the server yet.
            if (open.syncState == SyncState.SYNCED && me != null) {
                androidx.compose.runtime.key(open.id) { CheckInPage(app, social, model, open.id.toString(), me, reference, onBack = { selected = null }) }
            } else {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(listOfNotNull(open.originCode, open.destinationCode).joinToString(" → ").ifEmpty { open.airportCode.orEmpty() }, style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                        TextButton({ selected = null }) { Text(stringResource(R.string.close)) }
                    }
                    Text(stringResource(R.string.logbook_opens_when_uploaded), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
    }
    deleting?.let { c ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text(stringResource(R.string.delete_title)) },
            text = { Text(stringResource(R.string.delete_message)) },
            confirmButton = { TextButton({ deleting = null; model.delete(c.id) }) { Text(stringResource(R.string.delete), color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ deleting = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun Header(title: Int, key: LogbookTable.SortKey, sort: LogbookTable.SortKey, ascending: Boolean, width: Dp, onSort: (LogbookTable.SortKey) -> Unit) {
    val arrow = if (sort != key) "" else if (ascending) " ↑" else " ↓"
    Text(
        stringResource(title) + arrow, Modifier.width(width).clickable { onSort(key) }.padding(vertical = 8.dp),
        style = MaterialTheme.typography.labelLarge, maxLines = 1,
    )
}

@Composable
private fun Cell(text: String, width: Dp, mono: Boolean = false) {
    Text(
        text, Modifier.width(width).padding(vertical = 8.dp), style = MaterialTheme.typography.bodyMedium, maxLines = 1,
        overflow = TextOverflow.Ellipsis, fontFamily = if (mono) FontFamily.Monospace else null,
    )
}
