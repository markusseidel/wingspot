package site.wingspot.app

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * The Sign in with Google button, drawn by Google's branding rules for a custom button (#438): the standard colour "G" from
 * Google's pre-approved assets (the google_g_light and google_g_dark images in the drawable folders, see docs/BRANDING-ASSETS.md), and the fill, border and text
 * colours of Google's light or dark theme. The text may be translated. The font is the system's medium weight, not Google Sans.
 */
@Composable
internal fun GoogleSignInButton(onClick: () -> Unit, enabled: Boolean, modifier: Modifier = Modifier) {
    val dark = isSystemInDarkTheme()
    val fill = if (dark) Color(0xFF131314) else Color(0xFFFFFFFF)
    val stroke = if (dark) Color(0xFF8E918F) else Color(0xFF747775)
    val text = if (dark) Color(0xFFE3E3E3) else Color(0xFF1F1F1F)
    Button(
        onClick = onClick, enabled = enabled, modifier = modifier, shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = fill, contentColor = text, disabledContainerColor = fill.copy(alpha = 0.6f), disabledContentColor = text.copy(alpha = 0.6f),
        ),
        border = BorderStroke(1.dp, stroke),
        contentPadding = PaddingValues(horizontal = 12.dp),
    ) {
        Image(painterResource(if (dark) R.drawable.google_g_dark else R.drawable.google_g_light), contentDescription = null, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(stringResource(R.string.sign_in_google), fontWeight = FontWeight.Medium, fontSize = 14.sp)
    }
}
