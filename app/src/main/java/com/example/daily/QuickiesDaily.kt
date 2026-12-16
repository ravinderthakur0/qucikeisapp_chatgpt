package com.example.daily

import androidx.compose.animation.core.*
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.KeyboardDoubleArrowUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.example.data.rss.StoryCluster
import com.example.model.NewsRegion
import com.example.ui.glass.glassMotionAllowed
import com.example.ui.glass.rememberGlassTilt
import kotlinx.coroutines.delay
import quickies.core.DailyHoliday
import quickies.core.ReaderCore
import androidx.compose.ui.text.font.FontFamily
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import java.util.Locale

internal val dailySections = listOf("Weather", "Audio briefing", "Around you", "Market snapshot", "Public holiday",
    "Today in history", "Word of the day", "Daily motivation")

@Composable
internal fun QuickiesDaily(
    dark: Boolean, visible: Boolean, region: NewsRegion?, local: List<StoryCluster>,
    briefingPlaying: Boolean, briefingLoading: Boolean, briefingDurationMs: Long,
    onContinue: (() -> Unit)?, onBriefing: () -> Unit, onChooseRegion: () -> Unit,
    onRead: (StoryCluster) -> Unit
) {
    val context = LocalContext.current
    val data = remember(context.applicationContext) { DailyData(context.applicationContext) }
    var now by remember { mutableStateOf(LocalDateTime.now()) }
    var city by remember(region) { mutableStateOf(region?.let { data.city(it.key) }) }
    var choosingCity by remember { mutableStateOf(false) }
    val enabled = dailySections.filter(data::enabled)
    val lifecycleState by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val motion = visible && lifecycleState.isAtLeast(Lifecycle.State.RESUMED) && glassMotionAllowed()
    val weather by produceState<DailyWeather?>(null, data, city, visible, now.hour, "Weather" in enabled) {
        val selection = city
        if (selection == null) value = null
        else if (visible && "Weather" in enabled) {
            value = null
            value = data.weather(selection)
        }
    }
    val rate by produceState<DailyRate?>(null, data, visible, now.toLocalDate(), "Market snapshot" in enabled) {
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
    val tilt by rememberGlassTilt(motion)
    val primary = if (dark) Color(0xFFF0F3FF) else Color(0xFF1B2738)
    val secondary = if (dark) Color(0xFFBBC5D9) else Color(0xFF4F5C70)
    val base = if (dark) Color(0xFF10141A) else Color(0xFFEDF3F9)
    val tint = when (now.hour) {
        in 5..10 -> Color(0xFFF1AC97)
        in 11..16 -> Color(0xFF91C8E8)
        in 17..20 -> Color(0xFFE7A3BF)
        else -> Color(0xFF8F91CC)
    }
    val shape = RoundedCornerShape(27.dp)
    val border = Brush.linearGradient(listOf(Color.White.copy(alpha = .55f), Color.Transparent,
        tint.copy(alpha = .5f)))
    val layout = Modifier.fillMaxSize().padding(horizontal = 7.dp).clip(shape)
        .background(base.copy(alpha = if (dark) .72f else .88f)).border(1.dp, border, shape)
    Box(layout) {
        Canvas(Modifier.matchParentSize()) {
            val center = Offset(size.width * (.75f + tilt.x * .12f), size.height * (.12f + tilt.y * .08f))
            val weatherTint = if ((weather?.icon ?: -1) in 10..18) Color(0xFF9EABBD) else tint
            drawRect(Brush.radialGradient(listOf(weatherTint.copy(alpha = if (dark) .28f else .48f), Color.Transparent), center, size.height * .66f))
            drawRect(Brush.linearGradient(listOf(Color.White.copy(alpha = if (dark) .1f else .58f), Color.Transparent,
                Color(0x38DBA1CC)), Offset.Zero, Offset(size.width, size.height)))
            drawRect(Brush.horizontalGradient(listOf(Color.White.copy(alpha = .06f), Color.Transparent, Color.White.copy(alpha = .08f))))
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 23.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(ReaderCore.greeting(now.hour), color = primary,
                style = MaterialTheme.typography.headlineLarge, fontFamily = FontFamily.Serif)
            val selected = city
            val place = selected?.let { "${it.name}, ${region?.label.orEmpty()}" } ?: region?.label
            val date = day.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL))
            Text(listOfNotNull(date, place).joinToString(" · "), color = secondary,
                style = MaterialTheme.typography.labelLarge)

            if (region == null) {
                TextButton(onClick = onChooseRegion, contentPadding = PaddingValues(0.dp)) {
                    Text("Choose your region", color = primary)
                }
            }

            if ("Weather" in enabled && region != null) {
                DailyGlassPanel(dark, Color(0xFF58A6CE)) {
                    val forecast = weather
                    if (forecast != null) DailyWeatherSection(forecast, primary, secondary, motion)
                    if (selected == null && region.country != "CA") Text("Weather unavailable for this region", color = secondary)
                    if (selected != null && forecast == null) Text("Weather unavailable", color = secondary)
                    if (region.country == "CA") TextButton({ choosingCity = true }) {
                        Text(if (selected == null) "Choose a weather city" else "Change weather city", color = primary)
                    }
                }
            }

            if ("Audio briefing" in enabled) {
                val seconds = briefingDurationMs / 1000
                val duration = if (briefingDurationMs > 0) String.format(Locale.getDefault(), "%d:%02d", seconds / 60, seconds % 60) else null
                AudioBriefingCard(listOfNotNull("Your daily audio briefing", duration).joinToString(" · "),
                    briefingPlaying, briefingLoading, motion, dark, primary, secondary, onBriefing)
            }

            if ("Around you" in enabled) {
                Text(listOfNotNull("Around you", region?.label).joinToString(" · "),
                    color = primary, style = MaterialTheme.typography.titleLarge)
                if (local.isEmpty()) Text("No local headlines available", color = secondary)
                local.take(3).forEach { story ->
                    HeadlineGlassRow(story.leadArticle.headline, story.leadArticle.publisher, dark, primary, secondary) { onRead(story) }
                }
            }

            if ("Market snapshot" in enabled) {
                DailyGlassPanel(dark) {
                    Text("Financial markets", color = primary, style = MaterialTheme.typography.titleMedium)
                    rate?.let { (value, asOf, change, history) ->
                        val trendColor = when {
                            change == null || change == 0.0 -> secondary
                            change > 0 -> if (dark) Color(0xFF9FE2B5) else Color(0xFF236B47)
                            else -> if (dark) Color(0xFFFFA7AE) else Color(0xFFAC253E)
                        }
                        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                            Text("CAD/USD  ${String.format(Locale.getDefault(), "%.4f", value)}", color = primary,
                                fontWeight = FontWeight.SemiBold)
                            change?.let { Text(String.format(Locale.getDefault(), "%+.2f%%", it), color = trendColor) }
                            GlowingSparklineCanvas(history, trendColor, Modifier.weight(1f).height(26.dp))
                        }
                        Text("Daily reference rate · $asOf · ${quickies.core.DailyMarket.attribution}",
                            color = secondary, style = MaterialTheme.typography.bodySmall)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        TextButton({ com.example.ui.components.openExternalUrl(context, "https://money.tmx.com/en/quote/%5ETSX") }) {
                            Text("TSX index", color = primary)
                        }
                        TextButton({ com.example.ui.components.openExternalUrl(context, "https://fred.stlouisfed.org/series/SP500") }) {
                            Text("S&P 500", color = primary)
                        }
                    }
                }
            }

            if ("Public holiday" in enabled && region != null) {
                val upcoming = remember(day, region) {
                    sequenceOf(day.year, day.year + 1).flatMap { year ->
                        DailyHoliday.forYear(year, region.key).asSequence().map { holiday ->
                            java.time.LocalDate.of(year, holiday.month, holiday.day) to holiday.title
                        }
                    }.filter { (date, _) -> date >= day }.take(2).toList()
                }
                if (upcoming.isNotEmpty()) DailyGlassPanel(dark) {
                    Text("Upcoming holidays", color = primary, style = MaterialTheme.typography.titleMedium)
                    upcoming.forEach { (date, title) ->
                        val days = ChronoUnit.DAYS.between(day, date)
                        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(title, color = primary, fontWeight = FontWeight.SemiBold)
                                Text(date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)), color = secondary)
                            }
                            Text(if (days == 0L) "Today" else "$days days", color = primary)
                        }
                    }
                }
            }
            if ("Today in history" in enabled) entry?.optJSONObject("history")?.let { fact ->
                DailyGlassPanel(dark) {
                    Text("Today in history", color = secondary, style = MaterialTheme.typography.labelLarge)
                    Text("${fact.optInt("year")} — ${fact.optString("text")}", color = primary)
                    TextButton({ com.example.ui.components.openExternalUrl(context, fact.optString("attribution")) }) {
                        Text("Wikipedia contributors · CC BY-SA", color = secondary, style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
            if ("Word of the day" in enabled) entry?.optJSONArray("word")?.let { word ->
                DailyGlassPanel(dark) {
                    Text("Word of the day", color = secondary, style = MaterialTheme.typography.labelLarge)
                    Text(word.optString(0), color = primary, style = MaterialTheme.typography.titleLarge)
                    Text(word.optString(2), color = primary)
                }
            }
            if ("Daily motivation" in enabled) entry?.optString("motivation")?.takeIf(String::isNotBlank)?.let { line ->
                Text(line, color = secondary, fontStyle = FontStyle.Italic, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center)
            }
            if (onContinue != null) SwipeUpFooterSection(secondary, motion, onContinue)
        }
    }
    if (choosingCity && region != null) DailyCityPicker(data.cities.filter { it.province == region.key },
        onSelect = { data.save(it); city = it; choosingCity = false }, onDismiss = { choosingCity = false })
}

@Composable
private fun SwipeUpFooterSection(textColor: Color, animate: Boolean, onContinue: () -> Unit) {
    val bounceY = if (animate) {
        val transition = rememberInfiniteTransition(label = "swipeHint")
        transition.animateFloat(
            initialValue = 0f, targetValue = -5f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 900, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse
            ),
            label = "chevronBounce"
        ).value
    } else 0f
    Column(
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClick = onContinue),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Icon(Icons.Rounded.KeyboardDoubleArrowUp, contentDescription = null, tint = textColor,
            modifier = Modifier.size(20.dp).offset(y = bounceY.dp))
        Text("Swipe up or tap for news", color = textColor, style = MaterialTheme.typography.labelMedium)
    }
}

@Composable
private fun GlowingSparklineCanvas(samples: List<Double>, color: Color, modifier: Modifier) {
    if (samples.size < 2) return
    Canvas(modifier) {
        val minimum = samples.min()
        val range = samples.max() - minimum
        val line = Path()
        samples.forEachIndexed { index, value ->
            val x = size.width * index / samples.lastIndex
            val fraction = if (range > 0) ((value - minimum) / range).toFloat() else .5f
            val y = size.height * (.9f - .8f * fraction)
            if (index == 0) line.moveTo(x, y) else line.lineTo(x, y)
        }
        drawPath(line, color.copy(alpha = .18f), style = Stroke(5.dp.toPx(), cap = StrokeCap.Round))
        drawPath(line, color, style = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round))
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
