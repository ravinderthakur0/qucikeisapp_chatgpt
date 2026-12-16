package com.example.daily

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.roundToInt

@Composable
internal fun DailyWeatherSection(weather: DailyWeather, primary: Color, secondary: Color, animate: Boolean) {
    val context = LocalContext.current
    val clock = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withZone(ZoneId.systemDefault())
    val temperature = weather.temperature
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            if (temperature != null) Text("${temperature.roundToInt()}°C", color = primary, fontSize = 54.sp, fontWeight = FontWeight.Bold)
            weather.condition?.let { Text(it, color = primary, style = MaterialTheme.typography.titleMedium) }
        }
        weather.icon?.let { WeatherGlassIcon(it, animate) }
    }
    val highLow = listOfNotNull(weather.high?.let { "H ${it.roundToInt()}°" }, weather.low?.let { "L ${it.roundToInt()}°" })
    if (highLow.isNotEmpty()) Text(highLow.joinToString("   "), color = secondary)
    weather.feelsLike?.let { Text("Feels like ${it.roundToInt()}°C", color = secondary) }
    if (temperature != null || weather.hours.isNotEmpty()) {
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(15.dp)) {
            temperature?.let { Column { Text("Now", color = secondary); Text("${it.roundToInt()}°", color = primary) } }
            weather.hours.forEach { hour ->
                Column {
                    Text(clock.format(hour.time), color = secondary, style = MaterialTheme.typography.labelSmall)
                    hour.icon?.let { WeatherGlassIcon(it, animate = false, iconSize = 25.dp) }
                    Text("${hour.temperature.roundToInt()}°", color = primary)
                    hour.precipitation?.let { Text("$it% precip.", color = secondary, style = MaterialTheme.typography.labelSmall) }
                }
            }
        }
    }
    val sun = listOfNotNull(weather.sunrise?.let { "Sunrise ${clock.format(it)}" }, weather.sunset?.let { "Sunset ${clock.format(it)}" })
    if (sun.isNotEmpty()) Text(sun.joinToString(" · "), color = secondary, style = MaterialTheme.typography.bodySmall)
    val now = Instant.now()
    weather.alerts.filter { it.expires > now }.forEach { alert ->
        val amber = if (primary.red > .5f) Color(0xFFFFD486) else Color(0xFF765111)
        Surface(onClick = { com.example.ui.components.openExternalUrl(context, alert.url) },
            shape = CircleShape, color = amber.copy(alpha = .12f),
            border = BorderStroke(1.dp, amber.copy(alpha = .45f))) {
            Text(alert.title, modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp),
                color = amber, style = MaterialTheme.typography.labelMedium)
        }
    }
    val stale = Duration.between(weather.time, now).toHours() >= 3
    TextButton({ com.example.ui.components.openExternalUrl(context, "https://eccc-msc.github.io/open-data/licence/readme_en/") },
        contentPadding = PaddingValues(0.dp)) {
        Text((if (stale) "Cached · " else "") + "${clock.format(weather.time)} · Environment and Climate Change Canada", color = secondary,
            style = MaterialTheme.typography.labelSmall)
    }
}
