package com.example.daily

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.Duration
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.roundToInt

@Composable
internal fun DailyWeatherSection(weather: DailyWeather, place: String, regional: Boolean, primary: Color, secondary: Color, animate: Boolean) {
    val context = LocalContext.current
    val zone = weather.zone
    val clock = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withZone(zone)
    val hourLabel = DateTimeFormatter.ofPattern("ha").withZone(zone)
    val temperature = weather.temperature ?: return
    Text(place, color = primary, style = MaterialTheme.typography.bodyMedium)
    if (regional) Text("Regional forecast", color = secondary, style = MaterialTheme.typography.labelSmall)
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("${temperature.roundToInt()}°C", color = primary, fontSize = 48.sp, lineHeight = 52.sp)
            val condition = listOfNotNull(weather.condition, weather.feelsLike?.let { "Feels like ${it.roundToInt()}°" })
            if (condition.isNotEmpty()) Text(condition.joinToString(" · "), color = primary, style = MaterialTheme.typography.bodyMedium)
            val range = listOfNotNull(weather.high?.let { "↑ ${it.roundToInt()}°" }, weather.low?.let { "↓ ${it.roundToInt()}°" })
            if (range.isNotEmpty()) Text(range.joinToString("   "), color = secondary, style = MaterialTheme.typography.bodySmall)
        }
        weather.icon?.let { WeatherGlassIcon(it, animate, iconSize = 71.dp) }
    }
    val scroll = LocalDensity.current.fontScale > 1.25f
    Row(Modifier.fillMaxWidth().then(if (scroll) Modifier.horizontalScroll(rememberScrollState()) else Modifier),
        horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        val cellWidth = if (scroll) Modifier.widthIn(min = 62.dp) else Modifier.weight(1f)
        val hourly = weather.hours.filter { it.time > Instant.now() }
        ForecastCell(if (weather.forecastOnly) "Forecast" else "Now", weather.icon, temperature, null, primary, secondary, cellWidth)
        hourly.forEach { hour ->
            ForecastCell(hourLabel.format(hour.time), hour.icon, hour.temperature, hour.precipitation,
                primary, secondary, cellWidth)
        }
    }
    val now = Instant.now()
    val today = now.atZone(zone).toLocalDate()
    val rise = weather.sunrise?.takeIf { it.atZone(zone).toLocalDate() == today }
    val set = weather.sunset?.takeIf { it.atZone(zone).toLocalDate() == today }
    if (rise != null || set != null) {
        HorizontalDivider(color = secondary.copy(alpha = .26f))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            rise?.let { Text("Sunrise ${clock.format(it)}", Modifier.weight(1f), color = secondary,
                style = MaterialTheme.typography.labelSmall) }
            set?.let { Text("Sunset ${clock.format(it)}", Modifier.weight(1f), color = secondary,
                textAlign = if (rise != null) TextAlign.End else TextAlign.Start, style = MaterialTheme.typography.labelSmall) }
        }
    }
    weather.alerts.filter { it.expires > now }.forEach { alert ->
        val amber = if (primary.red > .5f) Color(0xFFFFD486) else Color(0xFF765111)
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Button,
            onClick = { com.example.ui.components.openExternalUrl(context, alert.url) }),
            horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("⚠", color = amber)
            Text(alert.title.lowercase().replaceFirstChar { it.titlecase() }, Modifier.weight(1f),
                color = amber, style = MaterialTheme.typography.labelMedium)
            Text("›", color = amber)
        }
    }
    if (!weather.forecastOnly && Duration.between(weather.time, now).toMinutes() >= 45) {
        Text("Observed ${clock.format(weather.time)}", color = secondary, style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
private fun ForecastCell(label: String, icon: Int?, temperature: Double, chance: Int?,
    primary: Color, secondary: Color, modifier: Modifier
) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(label, color = secondary, style = MaterialTheme.typography.labelSmall, textAlign = TextAlign.Center)
        if (icon != null) WeatherGlassIcon(icon, animate = false, iconSize = 22.dp)
        else Spacer(Modifier.height(22.dp))
        if (chance != null) Text("$chance%", color = secondary, style = MaterialTheme.typography.labelSmall)
        else Spacer(Modifier.height(16.dp))
        Text("${temperature.roundToInt()}°", color = primary, style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.Bold)
    }
}
