package com.example.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color

@Composable
internal fun MonochromeContent(dark: Boolean, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val paper = if (dark) Color.Black else Color.White
    val ink = if (dark) Color(0xFFF2F2F2) else Color(0xFF161616)
    val muted = if (dark) Color(0xFFB7B7B7) else Color(0xFF565656)
    val panel = if (dark) Color(0xFF1A1A1A) else Color(0xFFF1F1F1)
    val edge = if (dark) Color(0xFF666666) else Color(0xFF727272)
    val divider = if (dark) Color(0xFF343434) else Color(0xFFD8D8D8)
    val defaults = if (dark) darkColorScheme() else lightColorScheme()
    MaterialTheme(colorScheme = defaults.copy(
        primary = ink, onPrimary = paper, primaryContainer = panel, onPrimaryContainer = ink,
        secondary = muted, onSecondary = paper, secondaryContainer = panel, onSecondaryContainer = ink,
        surface = paper, onSurface = ink, background = paper, onBackground = ink,
        surfaceVariant = panel, onSurfaceVariant = muted, surfaceContainer = panel, surfaceContainerHigh = panel,
        outline = edge, outlineVariant = divider, error = ink, onError = paper, errorContainer = panel, onErrorContainer = ink
    )) {
        Surface(modifier = modifier, color = paper, contentColor = ink, content = content)
    }
}
