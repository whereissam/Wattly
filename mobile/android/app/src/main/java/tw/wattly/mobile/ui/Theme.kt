package tw.wattly.mobile.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import tw.wattly.mobile.core.Diagnosis

object WattlyColors {
    val bg = Color(0xFF0E1013)
    val card = Color(0xFF181B20)
    val cardHigh = Color(0xFF22262D)
    val lime = Color(0xFFC8F560)
    val amber = Color(0xFFFFB547)
    val red = Color(0xFFFF6B5E)
    val sky = Color(0xFF6EC8FF)
    val text = Color(0xFFF2F4F7)
    val dim = Color(0xFF8A919C)

    fun of(s: Diagnosis.Severity) = when (s) {
        Diagnosis.Severity.GOOD -> lime
        Diagnosis.Severity.INFO -> sky
        Diagnosis.Severity.WARNING -> amber
    }
}

@Composable
fun WattlyTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = WattlyColors.lime,
            onPrimary = Color.Black,
            background = WattlyColors.bg,
            surface = WattlyColors.bg,
            surfaceContainer = WattlyColors.card,
            onSurface = WattlyColors.text,
            onSurfaceVariant = WattlyColors.dim,
        ),
        content = content,
    )
}
