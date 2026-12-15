package com.example.daily

import androidx.compose.foundation.layout.*
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.roundToInt

@Composable
internal fun DailyWeatherSection(weather: DailyWeather, primary: Color, secondary: Color) {
    val context = LocalContext.current
    val clock = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withZone(ZoneId.systemDefault())
    val temperature = weather.temperature
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            if (temperature != null) Text("${temperature.roundToInt()}°C", color = primary, fontSize = 53.sp)
            weather.condition?.let { Text(it, color = primary, style = MaterialTheme.typography.titleMedium) }
        }
        weather.icon?.let { icon ->
            val symbol = when (icon) {
                0, 1 -> "☀️"
                2, 3 -> "🌤️"
                4, 5, 6 -> "☁️"
                in 7..14 -> "🌧️"
                in 15..19 -> "❄️"
                20, 21 -> "⛈️"
                30, 31, 32 -> "🌙"
                else -> ""
            }
            if (symbol.isNotEmpty()) Text(symbol, fontSize = 49.sp)
        }
    }
    val highLow = listOfNotNull(weather.high?.let { "H ${it.roundToInt()}°" }, weather.low?.let { "L ${it.roundToInt()}°" })
    if (highLow.isNotEmpty()) Text(highLow.joinToString("   "), color = secondary)
    if (temperature != null || weather.hours.isNotEmpty()) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            temperature?.let { Column { Text("Now", color = secondary); Text("${it.roundToInt()}°", color = primary) } }
            weather.hours.forEach { hour ->
                Column {
                    Text(clock.format(hour.time), color = secondary, style = MaterialTheme.typography.labelSmall)
                    Text("${hour.temperature.roundToInt()}°", color = primary)
                }
            }
        }
    }
    val sun = listOfNotNull(weather.sunrise?.let { "Sunrise ${clock.format(it)}" }, weather.sunset?.let { "Sunset ${clock.format(it)}" })
    if (sun.isNotEmpty()) Text(sun.joinToString(" · "), color = secondary, style = MaterialTheme.typography.bodySmall)
    val stale = Duration.between(weather.time, Instant.now()).toHours() >= 3
    TextButton({ com.example.ui.components.openExternalUrl(context, "https://eccc-msc.github.io/open-data/licence/readme_en/") },
        contentPadding = PaddingValues(0.dp)) {
        Text((if (stale) "Stale · " else "") + "Environment and Climate Change Canada", color = secondary,
            style = MaterialTheme.typography.labelSmall)
    }
}
