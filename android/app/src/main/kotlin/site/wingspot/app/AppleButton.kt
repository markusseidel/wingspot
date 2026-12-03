package site.wingspot.app

import androidx.compose.foundation.Image
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * The Sign in with Apple button (#438): Apple's logo (ic_apple_logo, see docs/BRANDING-ASSETS.md) on a black button, or white in dark
 * mode, with the text translated. The same round shape and text size as the Google button.
 */
@Composable
internal fun AppleSignInButton(onClick: () -> Unit, enabled: Boolean, modifier: Modifier = Modifier) {
    val dark = isSystemInDarkTheme()
    val fill = if (dark) Color.White else Color.Black
    val content = if (dark) Color.Black else Color.White
    Button(
        onClick = onClick, enabled = enabled, modifier = modifier, shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = fill, contentColor = content, disabledContainerColor = fill.copy(alpha = 0.6f), disabledContentColor = content.copy(alpha = 0.6f),
        ),
        contentPadding = PaddingValues(horizontal = 12.dp),
    ) {
        Image(painterResource(R.drawable.ic_apple_logo), contentDescription = null, colorFilter = ColorFilter.tint(content))
        Spacer(Modifier.width(8.dp))
        Text(stringResource(R.string.sign_in_apple), fontWeight = FontWeight.Medium, fontSize = 14.sp)
    }
}
