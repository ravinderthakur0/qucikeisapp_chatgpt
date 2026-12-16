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
import quickies.core.ReaderCore
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import com.example.ui.theme.PlusJakartaSansFontFamily
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

internal val dailySections = listOf("Weather", "Audio briefing", "Around you", "Market snapshot", "Public holiday",
    "Today in history", "Word of the day", "Daily motivation")

@Composable
internal fun QuickiesDaily(
    dark: Boolean, visible: Boolean, region: NewsRegion?, local: List<StoryCluster>,
    briefingPlaying: Boolean, briefingLoading: Boolean,
    onContinue: (() -> Unit)?, onBriefing: () -> Unit, onChooseRegion: () -> Unit,
    onRead: (StoryCluster) -> Unit
) {
    val context = LocalContext.current
    val data = remember(context.applicationContext) { DailyData(context.applicationContext) }
    var now by remember { mutableStateOf(LocalDateTime.now()) }
    val enabled = dailySections.filter(data::enabled)
    val lifecycleState by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val motion = visible && lifecycleState.isAtLeast(Lifecycle.State.RESUMED) && glassMotionAllowed()
    val city by produceState<ForecastCity?>(null, region, visible, "Weather" in enabled) {
        if (visible && "Weather" in enabled) value = data.resolveWeatherCity(region)
    }
    val weather by produceState<DailyWeather?>(null, data, city, visible, now.hour, "Weather" in enabled) {
        if (visible && "Weather" in enabled) value = city?.let { data.weather(it) }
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
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 15.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(day.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG)), color = secondary,
                style = MaterialTheme.typography.bodyMedium)
            Text(ReaderCore.greeting(now.hour), color = primary,
                style = MaterialTheme.typography.headlineMedium, fontFamily = PlusJakartaSansFontFamily,
                fontWeight = FontWeight.Bold)

            if ("Weather" in enabled) {
                val forecast = weather
                val selected = city
                if (selected != null && forecast?.temperature != null) {
                    val province = NewsRegion.localRegions.firstOrNull { it.key == selected.province }?.label
                    DailyGlassPanel(dark, Color(0xFF58A6CE)) {
                        DailyWeatherSection(forecast, listOfNotNull(selected.name, province).joinToString(", "),
                            primary, secondary, motion)
                    }
                } else if (region == null && selected == null) {
                    TextButton(onClick = onChooseRegion, contentPadding = PaddingValues(0.dp)) {
                        Text("Choose your region", color = primary)
                    }
                } else {
                    Text(if (selected == null && region?.country == "CA")
                        "Choose a weather location in Preferences." else "Weather currently unavailable.",
                        color = secondary, style = MaterialTheme.typography.bodySmall)
                }
            }

            if ("Audio briefing" in enabled) {
                AudioBriefingCard(briefingPlaying, briefingLoading, motion, dark, primary, secondary, onBriefing)
                DailyRule(secondary)
            }

            if ("Around you" in enabled && local.isNotEmpty()) {
                Column {
                    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                        Text("Around you", color = primary, fontWeight = FontWeight.Bold,
                            modifier = Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                        region?.let { Text(it.label, color = secondary, style = MaterialTheme.typography.bodySmall) }
                    }
                    local.take(3).forEachIndexed { index, story ->
                        DailyHeadlineRow(index, story.leadArticle.headline, dark, primary, secondary) { onRead(story) }
                    }
                }
                DailyRule(secondary)
            }

            if ("Market snapshot" in enabled) {
                DailyMarketLinks(dark, primary, secondary)
                DailyRule(secondary)
            }

            if ("Public holiday" in enabled) {
                val upcoming = remember(day, region) { upcomingDailyEvents(day, region) }
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    upcoming.forEach { event ->
                        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                            Text(event.icon, style = MaterialTheme.typography.titleLarge)
                            Column(Modifier.weight(1f)) {
                                Text(event.name, color = primary, fontWeight = FontWeight.SemiBold)
                                Text(event.date.format(DateTimeFormatter.ofPattern("MMM d")),
                                    color = secondary, style = MaterialTheme.typography.bodySmall)
                            }
                            Text(event.countdown(day), color = secondary, style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
                DailyRule(secondary)
            }
            if ("Today in history" in enabled) entry?.optJSONObject("history")?.let { fact ->
                val url = fact.optString("attribution")
                Column(Modifier.fillMaxWidth().clickable(role = Role.Button,
                    onClick = { com.example.ui.components.openExternalUrl(context, url) }).padding(vertical = 3.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("Today in history", color = secondary, style = MaterialTheme.typography.labelLarge)
                        Text("›", color = secondary)
                    }
                    Text("${fact.optInt("year")} — ${fact.optString("text")}", color = primary,
                        maxLines = 3, overflow = TextOverflow.Ellipsis)
                    if (url.contains("wikipedia.org/"))
                        Text("Wikipedia contributors · CC BY-SA", color = secondary, style = MaterialTheme.typography.labelSmall)
                }
                DailyRule(secondary)
            }
            if ("Word of the day" in enabled) entry?.optJSONArray("word")?.let { word ->
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("Word of the day", color = secondary, style = MaterialTheme.typography.labelLarge)
                    Text(androidx.compose.ui.text.buildAnnotatedString {
                        pushStyle(androidx.compose.ui.text.SpanStyle(fontWeight = FontWeight.Bold))
                        append(word.optString(0))
                        pop()
                        append(" · " + word.optString(2))
                    }, color = primary)
                }
                DailyRule(secondary)
            }
            if ("Daily motivation" in enabled) entry?.optString("motivation")?.takeIf(String::isNotBlank)?.let { line ->
                Text(line, color = secondary, fontStyle = FontStyle.Italic,
                    modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center)
            }
            if (onContinue != null) SwipeUpFooterSection(secondary, motion, onContinue)
        }
    }
}

@Composable
private fun DailyRule(color: Color) = HorizontalDivider(color = color.copy(alpha = .23f))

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
