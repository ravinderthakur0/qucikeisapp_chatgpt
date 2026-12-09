package com.example.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

@Immutable
data class ReadingCardPalette(
    val surface: Color,
    val surfaceVariant: Color,
    val headline: Color,
    val body: Color,
    val meta: Color,
    val divider: Color,
    val accent: Color,
    val isDark: Boolean
)

val LightReadingCardPalette = ReadingCardPalette(
    surface = CardLightSurface,
    surfaceVariant = CardLightSurfaceVariant,
    headline = CardLightInk,
    body = CardLightBody,
    meta = CardLightMeta,
    divider = CardLightDivider,
    accent = MapleCrimson,
    isDark = false
)

val DarkReadingCardPalette = ReadingCardPalette(
    surface = CardDarkSurface,
    surfaceVariant = CardDarkSurfaceVariant,
    headline = CardDarkInk,
    body = CardDarkBody,
    meta = CardDarkMeta,
    divider = CardDarkDivider,
    accent = MapleCrimson,
    isDark = true
)

val LocalReadingCardPalette = staticCompositionLocalOf { LightReadingCardPalette }

private val QuickiesDarkColorScheme = darkColorScheme(
    primary = MapleCrimson,
    onPrimary = Color.White,
    primaryContainer = MapleCrimsonDark,
    onPrimaryContainer = Color.White,
    secondary = QuickiesChromeMuted,
    onSecondary = QuickiesChromeBlack,
    background = QuickiesChromeBlack,
    onBackground = QuickiesChromeOnPrimary,
    surface = QuickiesChromeBlack,
    onSurface = QuickiesChromeOnPrimary,
    surfaceVariant = QuickiesChromeSurface,
    onSurfaceVariant = QuickiesChromeMuted,
    outline = QuickiesChromeBorder,
    error = StatusError,
    onError = Color.White
)

@Composable
fun QuickiesTheme(
    content: @Composable () -> Unit
) {
    MaterialTheme(
        colorScheme = QuickiesDarkColorScheme,
        typography = QuickiesTypography,
        content = content
    )
}
