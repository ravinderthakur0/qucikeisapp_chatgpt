package com.example.daily

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.data.rss.StoryCluster
import com.example.model.NewsRegion
import com.example.ui.glass.glassMotionAllowed
import com.example.ui.glass.rememberGlassTilt
import com.example.ui.theme.MapleCrimson
import kotlinx.coroutines.delay
import quickies.core.DailyHoliday
import quickies.core.ReaderCore
import java.time.Duration
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.sin

internal val dailySections = listOf("Weather", "Audio briefing", "Around you", "Market snapshot", "Public holiday",
    "Today in history", "Word of the day", "Daily motivation")

@Composable
internal fun QuickiesDaily(
    dark: Boolean, visible: Boolean, region: NewsRegion?, local: List<StoryCluster>,
    briefingPlaying: Boolean, briefingLoading: Boolean, onBriefing: () -> Unit,
    onRead: (StoryCluster) -> Unit
) {
    val context = LocalContext.current
    val data = remember(context.applicationContext) { DailyData(context.applicationContext) }
    var now by remember { mutableStateOf(LocalDateTime.now()) }
    var city by remember(region) { mutableStateOf(region?.let { data.city(it.key) }) }
    var choosingCity by remember { mutableStateOf(false) }
    val enabled = dailySections.filter(data::enabled)
    val weather by produceState<DailyWeather?>(null, data, city, visible, "Weather" in enabled) {
        val selection = city
        if (selection == null) value = null
        else if (visible && "Weather" in enabled) {
            value = null
            value = data.weather(selection)
        }
    }
    val rate by produceState<Pair<Double, String>?>(null, data, visible, "Market snapshot" in enabled) {
        if (visible && "Market snapshot" in enabled) value = data.cadUsd()
    }
    LaunchedEffect(visible) {
        if (visible) while (true) {
            now = LocalDateTime.now()
            delay(30_000)
        }
    }
    val day = now.toLocalDate()
    val entry = remember(data, day) { data.content(day) }
    val tilt by rememberGlassTilt(visible && glassMotionAllowed())
    val primary = if (dark) Color(0xFFF0F3FF) else Color(0xFF1B2738)
    val secondary = if (dark) Color(0xFFBBC5D9) else Color(0xFF4F5C70)
    val base = if (dark) Color(0xFF171B2E) else Color(0xFFF1F3F9)
    val tint = when (now.hour) {
        in 5..10 -> Color(0xFFF1AC97)
        in 11..16 -> Color(0xFF91C8E8)
        in 17..20 -> Color(0xFFE7A3BF)
        else -> Color(0xFF8F91CC)
    }
    val layout = Modifier.fillMaxSize().padding(horizontal = 7.dp).clip(RoundedCornerShape(27.dp)).background(base)
    Box(layout) {
        Canvas(Modifier.matchParentSize()) {
            val center = Offset(size.width * (.75f + tilt.x * .12f), size.height * (.12f + tilt.y * .08f))
            val weatherTint = if ((weather?.icon ?: -1) in 10..18) Color(0xFF9EABBD) else tint
            drawRect(Brush.radialGradient(listOf(weatherTint.copy(alpha = if (dark) .28f else .48f), Color.Transparent), center, size.height * .66f))
            drawRect(Brush.linearGradient(listOf(Color.White.copy(alpha = if (dark) .1f else .58f), Color.Transparent,
                Color(0x38DBA1CC)), Offset.Zero, Offset(size.width, size.height)))
            drawRect(Brush.horizontalGradient(listOf(Color.White.copy(alpha = .21f), Color.Transparent, Color.White.copy(alpha = .19f))))
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 23.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(day.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL)), color = secondary, style = MaterialTheme.typography.labelLarge)
            Text(ReaderCore.greeting(now.hour), color = primary, style = MaterialTheme.typography.headlineLarge)

            if ("Weather" in enabled) {
                val selected = city
                if (selected != null) Text("${selected.name}, ${region?.label.orEmpty()}", color = secondary)
                when {
                    selected == null && region?.country == "CA" -> TextButton({ choosingCity = true }) { Text("Choose a weather city", color = primary) }
                    selected == null -> Text("Weather unavailable for this region", color = secondary)
                    weather == null -> Text("Weather unavailable", color = secondary)
                    else -> DailyWeatherSection(weather!!, primary, secondary)
                }
                if (selected != null) TextButton({ choosingCity = true }) { Text("Change weather city", color = primary) }
                SectionRule(secondary)
            }

            if ("Audio briefing" in enabled) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    FilledIconButton(onClick = onBriefing, enabled = !briefingLoading,
                        colors = IconButtonDefaults.filledIconButtonColors(containerColor = MapleCrimson, contentColor = Color.White)) {
                        if (briefingLoading) CircularProgressIndicator(Modifier.size(19.dp), color = primary, strokeWidth = 2.dp)
                        else Icon(if (briefingPlaying) Icons.Default.Pause else Icons.Default.PlayArrow,
                            if (briefingPlaying) "Pause briefing" else "Play today’s news")
                    }
                    Column(Modifier.weight(1f).padding(horizontal = 10.dp)) {
                        Text("Listen to today’s news", color = primary, fontWeight = FontWeight.SemiBold)
                        Text("Your daily audio briefing", color = secondary, style = MaterialTheme.typography.bodySmall)
                    }
                    DailyWaveform(briefingPlaying && visible && glassMotionAllowed())
                }
                SectionRule(secondary)
            }

            if ("Around you" in enabled && local.isNotEmpty()) {
                Text("Around you", color = primary, style = MaterialTheme.typography.titleLarge)
                region?.let { Text(it.label, color = secondary, style = MaterialTheme.typography.bodySmall) }
                local.take(3).forEachIndexed { index, story ->
                    TextButton(onClick = { onRead(story) }, modifier = Modifier.fillMaxWidth(),
                        contentPadding = PaddingValues(horizontal = 0.dp, vertical = 5.dp)) {
                        Text("0${index + 1}", color = MapleCrimson)
                        Text(story.leadArticle.headline, color = primary, modifier = Modifier.weight(1f).padding(horizontal = 10.dp))
                        Text("›", color = secondary)
                    }
                }
                SectionRule(secondary)
            }

            if ("Market snapshot" in enabled && rate != null) {
                val (value, asOf) = rate!!
                Text("CAD/USD  ${String.format(Locale.getDefault(), "%.4f", value)}", color = primary, fontWeight = FontWeight.SemiBold)
                Text("Daily indicative rate · $asOf · Bank of Canada", color = secondary, style = MaterialTheme.typography.bodySmall)
                SectionRule(secondary)
            }

            if ("Public holiday" in enabled && region != null) {
                val next = remember(day, region) {
                    sequenceOf(day.year, day.year + 1).flatMap { year ->
                        DailyHoliday.forYear(year, region.key).asSequence().map { holiday ->
                            java.time.LocalDate.of(year, holiday.month, holiday.day) to holiday.title
                        }
                    }.firstOrNull { (date, _) -> date >= day }
                }
                next?.let { (date, title) ->
                    val days = ChronoUnit.DAYS.between(day, date)
                    Text("◈  $title", color = primary, fontWeight = FontWeight.SemiBold)
                    Text((if (days == 0L) "Today" else "$days days away") +
                        " · " + date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)), color = secondary)
                    SectionRule(secondary)
                }
            }
            if ("Today in history" in enabled) entry?.optJSONObject("history")?.let { fact ->
                Text("Today in history", color = secondary, style = MaterialTheme.typography.labelLarge)
                Text("${fact.optInt("year")} — ${fact.optString("text")}", color = primary)
                TextButton({ com.example.ui.components.openExternalUrl(context, fact.optString("attribution")) }) {
                    Text("Wikipedia contributors · CC BY-SA", color = secondary, style = MaterialTheme.typography.bodySmall)
                }
                SectionRule(secondary)
            }
            if ("Word of the day" in enabled) entry?.optJSONArray("word")?.let { word ->
                Text("Word of the day", color = secondary, style = MaterialTheme.typography.labelLarge)
                Text("${word.optString(0)}  ·  ${word.optString(1)}", color = primary, style = MaterialTheme.typography.titleLarge)
                Text(word.optString(2), color = primary)
                Text(word.optString(3), color = secondary, fontStyle = FontStyle.Italic)
                SectionRule(secondary)
            }
            if ("Daily motivation" in enabled) entry?.optString("motivation")?.takeIf(String::isNotBlank)?.let { line ->
                Text(line, color = secondary, fontStyle = FontStyle.Italic, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center)
            }
            Spacer(Modifier.height(4.dp))
            Text("⌃\nSwipe up to explore your news", color = secondary, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        }
    }
    if (choosingCity && region != null) DailyCityPicker(data.cities.filter { it.province == region.key },
        onSelect = { data.save(it); city = it; choosingCity = false }, onDismiss = { choosingCity = false })
}

@Composable
private fun SectionRule(color: Color) = HorizontalDivider(color = color.copy(alpha = .2f))

@Composable
private fun DailyWaveform(playing: Boolean) {
    var cycle by remember { mutableIntStateOf(0) }
    LaunchedEffect(playing) { if (playing) while (true) { delay(160); cycle = (cycle + 1) % 32 } }
    Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
        repeat(5) { bar ->
            val amplitude by animateFloatAsState(if (playing) 12f + 7f * sin(cycle / 2f + bar) else 5f + bar % 3 * 4f, label = "Briefing waveform")
            Box(Modifier.width(3.dp).height(amplitude.dp).clip(RoundedCornerShape(2.dp)).background(MapleCrimson))
        }
    }
}

@Composable
internal fun DailySectionPreferences(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val data = remember(context) { DailyData(context.applicationContext) }
    val sections = remember { mutableStateMapOf<String, Boolean>().apply { dailySections.forEach { put(it, data.enabled(it)) } } }
    AlertDialog(onDismissRequest = onDismiss, title = { Text("Quickies Daily") },
        text = {
            Column(Modifier.heightIn(max = 360.dp).verticalScroll(rememberScrollState())) {
                dailySections.forEach { name ->
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(name, Modifier.weight(1f))
                        Switch(sections.getValue(name), { sections[name] = it; data.setEnabled(name, it) })
                    }
                }
            }
        }, confirmButton = { TextButton(onDismiss) { Text("Done") } })
}

@Composable
private fun DailyCityPicker(cities: List<ForecastCity>, onSelect: (ForecastCity) -> Unit, onDismiss: () -> Unit) {
    var query by remember { mutableStateOf("") }
    val shown = remember(cities, query) { cities.filter { it.name.contains(query.trim(), true) }.take(100) }
    AlertDialog(onDismissRequest = onDismiss, title = { Text("Weather city") }, text = {
        Column {
            OutlinedTextField(query, { query = it }, label = { Text("Find a city") }, singleLine = true)
            Column(Modifier.heightIn(max = 230.dp).verticalScroll(rememberScrollState())) {
                shown.forEach { city -> TextButton({ onSelect(city) }) { Text(city.name) } }
            }
        }
    }, confirmButton = { TextButton(onDismiss) { Text("Cancel") } })
}
