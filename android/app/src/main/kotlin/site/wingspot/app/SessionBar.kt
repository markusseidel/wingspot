package site.wingspot.app

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import site.wingspot.core.SpotSessionEnded

/** The running session, shown above the tab bar on every tab (#493). Tapping it opens the sighting form. */
@Composable
fun SpotSessionBar(state: CheckInState, model: CheckInViewModel) {
    val session = state.session?.takeIf { it.isActive(java.time.Instant.now()) } ?: return
    var confirming by remember { mutableStateOf(false) }
    Surface(color = MaterialTheme.colorScheme.secondaryContainer, modifier = Modifier.fillMaxWidth().testTag("session-bar").clickable { model.openKind(Kind.SPOTTED) }) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.session_at, session.spotName), style = MaterialTheme.typography.titleSmall)
                Text(stringResource(R.string.session_bar_count, session.count), style = MaterialTheme.typography.bodySmall)
            }
            OutlinedButton(onClick = { confirming = true }) { Text(stringResource(R.string.end_session_short)) }
        }
    }
    if (confirming) AlertDialog(
        onDismissRequest = { confirming = false },
        title = { Text(stringResource(R.string.session_end_confirm, session.spotName)) },
        confirmButton = { TextButton(onClick = { confirming = false; model.endSession() }) { Text(stringResource(R.string.end_session)) } },
        dismissButton = { TextButton(onClick = { confirming = false }) { Text(stringResource(R.string.cancel)) } },
    )
}

/** Tells once what a session that ended brought: the aircraft, how long, where. */
@Composable
fun SpotSessionEndedDialog(ended: SpotSessionEnded, onDone: () -> Unit) {
    val minutes = ended.minutes
    val time = if (minutes < 60) stringResource(R.string.session_minutes, minutes.toInt()) else stringResource(R.string.session_hours_minutes, (minutes / 60).toInt(), (minutes % 60).toInt())
    AlertDialog(
        onDismissRequest = onDone,
        title = { Text(stringResource(R.string.session_ended_title)) },
        text = {
            Text(if (ended.count == 0) stringResource(R.string.session_summary_none, time, ended.spotName) else stringResource(R.string.session_summary, ended.count, time, ended.spotName))
        },
        confirmButton = { TextButton(onClick = onDone) { Text(stringResource(R.string.ok)) } },
    )
}
