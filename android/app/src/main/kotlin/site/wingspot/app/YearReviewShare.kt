package site.wingspot.app

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextPaint
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.FileProvider
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import site.wingspot.core.ApiException
import site.wingspot.core.InviteLink

/**
 * What the year's share picture says (docs/YEAR-IN-REVIEW-PLAN.md, section 8). Only the summary: no photos, dates,
 * flight numbers, seats, registrations, notes, friends or badges. Rows are label to value.
 */
data class YearShareModel(val title: String, val numbers: List<Pair<String, String>>, val favourites: List<Pair<String, String>>)

private const val WIDTH = 1080
private const val HEIGHT = 1920
private const val PAD = 84f
/** The top and bottom of the picture stay free: story apps put their buttons there. */
private const val SAFE = 252f
private const val ORANGE = 0xFFFF6B1A.toInt()
private const val WHITE = 0xFFFFFFFF.toInt()
private const val SOFT = 0xBFFFFFFF.toInt()

private fun paint(size: Float, color: Int, face: Typeface = Typeface.DEFAULT_BOLD) =
    TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = size; this.color = color; typeface = face }

/** Draws the picture, 1080 x 1920. [name] and [code] are null unless the name switch is on. */
private fun render(model: YearShareModel, name: String?, code: String?): Bitmap {
    val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.drawRect(0f, 0f, WIDTH.toFloat(), HEIGHT.toFloat(), Paint().apply {
        shader = LinearGradient(0f, 0f, 0f, HEIGHT.toFloat(), 0xFF0A1633.toInt(), 0xFF14244D.toInt(), Shader.TileMode.CLAMP)
    })
    // The name of the app, with the scope sign in front.
    val sign = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ORANGE; style = Paint.Style.STROKE; strokeWidth = 6f }
    val middle = SAFE + 36f
    canvas.drawCircle(PAD + 27f, middle, 21f, sign)
    canvas.drawLine(PAD, middle, PAD + 18f, middle, sign)
    canvas.drawLine(PAD + 36f, middle, PAD + 54f, middle, sign)
    canvas.drawLine(PAD + 27f, middle - 27f, PAD + 27f, middle - 9f, sign)
    canvas.drawLine(PAD + 27f, middle + 9f, PAD + 27f, middle + 27f, sign)
    canvas.drawText("Wingspotted", PAD + 78f, SAFE + 57f, paint(60f, WHITE))
    // The address only once the website is up.
    if (LegalLinks.PAGES_ARE_LIVE) {
        val address = paint(45f, ORANGE)
        canvas.drawText("wingspotted.app", WIDTH - PAD - address.measureText("wingspotted.app"), SAFE + 57f, address)
    }

    canvas.drawText(model.title, PAD, SAFE + 240f, paint(156f, ORANGE))

    var y = SAFE + 390f
    for ((label, value) in model.numbers) {
        val labelPaint = paint(51f, SOFT, Typeface.DEFAULT)
        canvas.drawText(label, PAD, y, labelPaint)
        val valuePaint = paint(84f, WHITE)
        val room = WIDTH - 2 * PAD - labelPaint.measureText(label) - 36f
        val wide = valuePaint.measureText(value)
        if (wide > room) valuePaint.textSize *= room / wide
        canvas.drawText(value, WIDTH - PAD - valuePaint.measureText(value), y, valuePaint)
        y += 108f
    }
    y -= 48f
    for ((label, value) in model.favourites) {
        canvas.drawText(label.uppercase(), PAD, y + 36f, paint(36f, ORANGE))
        // One line: a second one would push into the name.
        y += 54f + ShareCards.paragraph(canvas, value, PAD, y + 48f, WIDTH - 2 * PAD, 63f, WHITE, maxLines = 1) + 36f
    }

    // From the bottom up: the code, the name.
    var bottom = HEIGHT - SAFE
    code?.let {
        canvas.drawText(it, PAD, bottom, paint(45f, SOFT, Typeface.MONOSPACE))
        bottom -= 60f
    }
    name?.let { canvas.drawText(it, PAD, bottom, paint(48f, WHITE)) }
    return bitmap
}

/** The picture that was drawn last, with the switch position it was drawn for. */
private class Drawn(val withName: Boolean, val picture: Bitmap, val message: String)

/** The preview with the name switch ([me] is null signed out, then there is none). Share opens the system share sheet. */
@Composable
fun YearSharePreview(app: WingspotApp, model: YearShareModel, me: String?, onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var showName by remember { mutableStateOf(false) }
    val latest by produceState<Drawn?>(null, model, showName) {
        val name = if (showName && me != null) try { app.social.person(me)?.who } catch (e: ApiException) { null } else null
        val code = if (showName && me != null) try { app.social.myInviteCode() } catch (e: ApiException) { null } else null
        var message = context.getString(R.string.year_share_message, model.title)
        if (code != null) message += " " + context.getString(R.string.invite_share_text, code, InviteLink.url(code))
        value = Drawn(showName, withContext(Dispatchers.Default) { render(model, name, code) }, message)
    }
    // Never share a picture that doesn't match the switch.
    val drawn = latest?.takeIf { it.withName == showName }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.safeDrawingPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TextButton(onClick = onClose, modifier = Modifier.testTag("year-share-close")) { Text(stringResource(R.string.close)) }
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    if (drawn == null) CircularProgressIndicator() else Image(
                        drawn.picture.asImageBitmap(),
                        contentDescription = (model.numbers + model.favourites).joinToString { "${it.first}: ${it.second}" },
                        modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Fit,
                    )
                }
                if (me != null) Row(
                    Modifier.fillMaxWidth().toggleable(showName, role = Role.Switch) { showName = it }.testTag("year-share-name"),
                    horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(stringResource(R.string.year_share_name), Modifier.weight(1f))
                    Switch(checked = showName, onCheckedChange = null)
                }
                Button(
                    onClick = { drawn?.let { scope.launch { send(context, it) } } }, enabled = drawn != null,
                    modifier = Modifier.fillMaxWidth().testTag("year-share-send"),
                ) { Text(stringResource(R.string.invite_share)) }
            }
        }
    }
}

private suspend fun send(context: Context, drawn: Drawn) {
    val uri = withContext(Dispatchers.IO) {
        val file = File(context.cacheDir, "share/wingspot-year.png").also { it.parentFile?.mkdirs() }
        file.outputStream().use { drawn.picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
        FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    }
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "image/png"
        putExtra(Intent.EXTRA_STREAM, uri)
        putExtra(Intent.EXTRA_TEXT, drawn.message)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(intent, null))
}
