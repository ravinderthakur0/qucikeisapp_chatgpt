package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Headphones
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.ChevronRight
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Podcasts
import androidx.compose.material.icons.outlined.Radio
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil.compose.AsyncImage
import com.example.QuickiesApplication
import com.example.audio.AudioDirectory
import com.example.audio.AudioEpisode
import com.example.audio.AudioSearch
import com.example.audio.AudioSection
import com.example.audio.AudioSettings
import com.example.audio.AudioShow
import com.example.audio.SpokenTrack
import com.example.audio.latestBulletins
import com.example.audio.matchesAudio
import com.example.audio.podcastCategories
import com.example.audio.publicAudioUrl
import com.example.audio.sameAudioShow
import com.example.data.radio.isoRadioCountry
import com.example.data.radio.radioCountryName
import com.example.radio.RadioPlaybackController
import com.example.radio.RadioPlaybackState
import com.example.ui.theme.MonochromeContent
import androidx.compose.ui.platform.LocalUriHandler
import com.example.ui.theme.QuickiesChromeMuted
import java.text.DateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val audioRed = Color(0xFFB80000)
private val audioBorder = Color(0xFF343434)
private val audioTile = Color(0xFF151515)

@Composable
internal fun AudioSectionTabs(selected: AudioSection, onSelect: (AudioSection) -> Unit) {
    Row(Modifier.fillMaxWidth().background(Color.Black).padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        AudioSection.entries.forEach { section ->
            val active = section == selected
            val icon = when (section) {
                AudioSection.RADIO -> Icons.Outlined.Radio
                AudioSection.BRIEFS -> Icons.Filled.Headphones
                AudioSection.PODCASTS -> Icons.Outlined.Podcasts
            }
            val shape = RoundedCornerShape(10.dp)
            Column(Modifier.weight(1f).heightIn(min = 64.dp).clip(shape)
                .background(if (active) Color(0xFF222222) else audioTile)
                .border(1.dp, if (active) audioRed else audioBorder, shape)
                .clickable(role = androidx.compose.ui.semantics.Role.Tab) { onSelect(section) }
                .padding(horizontal = 2.dp, vertical = 7.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Icon(icon, null, tint = if (active) audioRed else QuickiesChromeMuted, modifier = Modifier.size(23.dp))
                Text(section.title, Modifier.padding(top = 4.dp), color = Color.White, maxLines = 1,
                    overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelMedium)
            }
        }
    }
}

@Composable
internal fun SpokenDirectoryScreen(
    section: AudioSection, directory: AudioDirectory, settings: AudioSettings, favoriteShows: List<AudioShow>,
    onFavorites: () -> Unit, onToggleFavorite: (AudioShow) -> Unit, onOpenShow: (AudioShow) -> Unit,
    play: (List<SpokenTrack>, Int) -> Unit, onMessage: (String) -> Unit,
    playback: RadioPlaybackState
) = MonochromeContent(true, Modifier.fillMaxSize()) {
    val brief = section == AudioSection.BRIEFS
    var query by rememberSaveable { mutableStateOf("") }
    var category by rememberSaveable { mutableStateOf("All") }
    var language by rememberSaveable { mutableStateOf("") }
    var country by rememberSaveable { mutableStateOf("") }
    var page by remember { mutableIntStateOf(1) }
    var loading by remember { mutableStateOf(false) }
    var hasMore by remember { mutableStateOf(false) }
    var shows by remember { mutableStateOf(emptyList<AudioShow>()) }
    var playbackJob by remember { mutableStateOf<Job?>(null) }
    var preparingQueue by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val filter = AudioSearch(query.trim(), category, language, country)
    val known = remember(section, settings) { directory.sources(section, settings) }
    val languages = remember(known) { known.map { it.language.substringBefore('-') }.filter(String::isNotBlank).distinct().sorted() }
    val countries = remember(known) { known.mapNotNull { isoRadioCountry(it.country) }.distinct().sorted() }
    LaunchedEffect(section, filter, settings, page) {
        loading = true
        if (page == 1 && query.isNotBlank()) delay(325)
        directory.search(section, filter, settings, page).collect {
            shows = it.shows
            hasMore = it.hasMore
        }
        loading = false
    }
    Column(Modifier.fillMaxSize().background(Color.Black)) {
        OutlinedTextField(query, { query = it.take(100); page = 1 },
            Modifier.fillMaxWidth().padding(horizontal = 14.dp), singleLine = true,
            placeholder = { Text(if (brief) "Search news briefings" else "Search podcasts, topics or hosts", maxLines = 1) },
            leadingIcon = { Icon(Icons.Outlined.Search, null) })
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            FilterChip(false, onFavorites, label = { Icon(Icons.Outlined.FavoriteBorder, "Favourites", Modifier.size(19.dp)) })
            if (!brief) podcastCategories.forEach { name ->
                FilterChip(category == name, { category = name; page = 1 }, label = { Text(name) })
            }
            if (brief) Button(onClick = {
                playbackJob?.cancel()
                preparingQueue = true
                playbackJob = scope.launch {
                    try {
                        val preference = filter.copy(text = "")
                    val favorites = favoriteShows.filter { it.briefing }
                    val chosen = if (favorites.isNotEmpty()) favorites.filter { saved ->
                        matchesAudio(known.firstOrNull { sameAudioShow(it, saved) } ?: saved, preference)
                    } else {
                        val preferredLanguage = language.ifBlank { Locale.getDefault().language }
                        known.filter { it.featured && matchesAudio(it, preference.copy(language = preferredLanguage)) }
                    }
                    val tracks = directory.makeBriefingQueue(chosen, skipPlayed = true).map { it.track }
                    if (tracks.isEmpty()) onMessage("No recent bulletins match your briefing preferences.")
                    else play(tracks, 0)
                    } finally { preparingQueue = false }
                }
            }, enabled = !preparingQueue, colors = ButtonDefaults.buttonColors(containerColor = audioRed)) {
                Text("Play Latest News", color = Color.White)
            }
        }
        if (brief || languages.isNotEmpty() || countries.isNotEmpty()) Row(
            Modifier.fillMaxWidth().padding(horizontal = 14.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            AudioFilter("Language", language, languages, { Locale.forLanguageTag(it).getDisplayLanguage(Locale.getDefault()) }) {
                language = it; page = 1
            }
            AudioFilter("Country", country, countries, ::radioCountryName) { country = it; page = 1 }
        }
        if (loading) LinearProgressIndicator(Modifier.fillMaxWidth(), color = audioRed)
        playback.errorMessage?.let { Text(it, Modifier.padding(horizontal = 14.dp), color = MaterialTheme.colorScheme.error) }
        LazyColumn(contentPadding = PaddingValues(horizontal = 14.dp)) {
            items(shows, key = { it.id }, contentType = { "audio_show" }) { show ->
                var feed by remember(show.id) { mutableStateOf<com.example.audio.EpisodeFeed?>(null) }
                LaunchedEffect(show) {
                    if (brief || show.artwork.isBlank()) feed = directory.episodes(show)
                }
                val enriched = feed?.show ?: show
                val latest = if (brief) latestBulletins(feed?.episodes.orEmpty(), System.currentTimeMillis()).firstOrNull() else null
                AudioShowRow(enriched, favoriteShows.any { sameAudioShow(it, show) || sameAudioShow(it, enriched) }, latest,
                    onPlay = {
                        if (brief) {
                            playbackJob?.cancel()
                            playbackJob = scope.launch {
                                val tracks = directory.makeBriefingQueue(listOf(enriched)).map { it.track }
                                if (tracks.isEmpty()) onMessage("No recent bulletin is available from " + enriched.title)
                                else play(tracks, 0)
                            }
                        } else onOpenShow(enriched)
                    }, onFavorite = { onToggleFavorite(enriched.copy(feed = show.feed)) })
            }
            if (hasMore && !loading) item { TextButton({ page++ }) { Text("Load more") } }
            if (shows.isEmpty() && !loading) item {
                Text(if (brief) "No news briefings match your search." else "No podcasts match your search.",
                    color = QuickiesChromeMuted, modifier = Modifier.padding(vertical = 12.dp))
            }
        }
    }
}

@Composable
private fun AudioFilter(label: String, current: String, values: List<String>, name: (String) -> String, select: (String) -> Unit) {
    var opened by remember { mutableStateOf(false) }
    Box {
        FilterChip(current.isNotBlank(), { opened = true }, label = {
            Text(if (current.isBlank()) label else name(current), maxLines = 1, overflow = TextOverflow.Ellipsis)
        })
        DropdownMenu(opened, { opened = false }) {
            DropdownMenuItem(text = { Text("All " + label.lowercase(Locale.ROOT)) }, onClick = { select(""); opened = false })
            values.forEach { value ->
                DropdownMenuItem(text = { Text(name(value)) }, onClick = { select(value); opened = false })
            }
        }
    }
}

@Composable
internal fun AudioShowRow(show: AudioShow, favorited: Boolean, latest: AudioEpisode? = null, onPlay: () -> Unit, onFavorite: () -> Unit) {
    val meta = listOf(show.publisher.takeUnless { it == show.title }.orEmpty(), show.category,
        isoRadioCountry(show.country)?.let(::radioCountryName).orEmpty(), show.language.takeIf(String::isNotBlank)
            ?.let { Locale.forLanguageTag(it).getDisplayLanguage(Locale.getDefault()) }.orEmpty(),
        latest?.let { dateLabel(it.date) }.orEmpty(), latest?.track?.durationMs?.takeIf { it > 0 }?.let(::audioClock).orEmpty())
        .filter(String::isNotBlank).distinct().joinToString(" | ")
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).clickable(onClick = onPlay).padding(vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AudioArtwork(show.artwork, show.briefing)
            Column(Modifier.weight(1f)) {
                Text(show.title, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleSmall)
                if (meta.isNotEmpty()) Text(meta, color = QuickiesChromeMuted, maxLines = 1,
                    overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
            }
            Icon(if (show.briefing) Icons.Filled.PlayArrow else Icons.Outlined.ChevronRight,
                if (show.briefing) "Play latest bulletin" else "Open episodes", tint = Color.White, modifier = Modifier.size(21.dp))
        }
        IconButton(onFavorite) { Icon(if (favorited) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
            if (favorited) "Remove from favourites" else "Add to favourites", tint = if (favorited) audioRed else Color.White) }
    }
    HorizontalDivider(color = audioBorder)
}

@Composable
private fun AudioArtwork(url: String, brief: Boolean, large: Boolean = false) {
    val context = LocalContext.current
    val logos = (context.applicationContext as QuickiesApplication).radioLogos
    val model = remember(url, context) { publicAudioUrl(url)?.let { logos.request(context, it) } }
    val size = if (large) 58.dp else 34.dp
    Box(Modifier.size(size).clip(RoundedCornerShape(7.dp)).background(audioTile), contentAlignment = Alignment.Center) {
        Icon(if (brief) Icons.Filled.Headphones else Icons.Outlined.Podcasts, null, tint = QuickiesChromeMuted)
        if (model != null) AsyncImage(model, contentDescription = null, imageLoader = logos.loader, modifier = Modifier.size(size))
    }
}

@Composable
internal fun PodcastEpisodesScreen(
    show: AudioShow, directory: AudioDirectory, playback: RadioPlaybackState,
    close: () -> Unit, play: (List<SpokenTrack>, Int) -> Unit
) = MonochromeContent(true, Modifier.fillMaxSize()) {
    BackHandler(onBack = close)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val links = LocalUriHandler.current
    var queue by remember(show.id) { mutableStateOf<List<AudioEpisode>>(emptyList()) }
    var next by remember(show.id) { mutableStateOf<String?>(null) }
    var displayed by remember(show.id) { mutableIntStateOf(20) }
    var loaded by remember(show.id) { mutableStateOf(false) }
    var loadingMore by remember(show.id) { mutableStateOf(false) }
    var details by remember(show.id) { mutableStateOf(show) }
    LaunchedEffect(show.id) {
        directory.episodes(show)?.let { feed -> queue = feed.episodes; next = feed.next; details = feed.show }
        loaded = true
    }
    LazyColumn(Modifier.fillMaxSize().background(Color.Black), contentPadding = PaddingValues(horizontal = 14.dp)) {
        item {
            Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(close) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to podcasts", tint = Color.White) }
                AudioArtwork(details.artwork, false, large = true)
                Column(Modifier.weight(1f)) {
                    Text(details.title, color = Color.White, style = MaterialTheme.typography.titleMedium)
                    if (details.publisher.isNotBlank()) Text(details.publisher, color = QuickiesChromeMuted)
                    if (details.site.isNotBlank()) TextButton({ runCatching { links.openUri(details.site) } },
                        contentPadding = PaddingValues(0.dp)) {
                        Text(details.terms.takeIf { it == "CC BY-SA 4.0" } ?: "Publisher or directory page",
                            color = QuickiesChromeMuted, style = MaterialTheme.typography.labelSmall)
                    }
                }
            }
        }
        items(queue.take(displayed), key = { it.track.id }, contentType = { "episode" }) { episode ->
            val playing = playback.spoken?.id == episode.track.id && playback.playing
            Row(Modifier.fillMaxWidth().padding(vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton({
                    if (playback.spoken?.id == episode.track.id) {
                        RadioPlaybackController.togglePlayPause(context)
                    } else play(queue.map { it.track }, queue.indexOf(episode))
                }) {
                    Icon(if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playing) "Pause episode" else "Play episode")
                }
                Column(Modifier.weight(1f)) {
                    Text(episode.track.title, color = Color.White, style = MaterialTheme.typography.titleSmall)
                    Text(listOf(dateLabel(episode.date), episode.track.durationMs.takeIf { it > 0 }?.let(::audioClock).orEmpty())
                        .filter(String::isNotBlank).joinToString(" | "), color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall)
                    if (episode.summary.isNotBlank()) Text(episode.summary, color = QuickiesChromeMuted, maxLines = 2,
                        overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
                }
            }
            HorizontalDivider(color = audioBorder)
        }
        if (!loaded || loadingMore) item { LinearProgressIndicator(Modifier.fillMaxWidth(), color = audioRed) }
        if (loaded && queue.isEmpty()) item { Text("No playable episodes are available.", color = QuickiesChromeMuted) }
        if (loaded && !loadingMore && (queue.size > displayed || next != null)) item {
            TextButton({
                val nextPage = next
                if (queue.size > displayed) displayed += 20
                else if (nextPage != null) scope.launch {
                    loadingMore = true
                    directory.episodes(details, next = nextPage)?.let { feed ->
                        queue = (queue + feed.episodes).distinctBy { it.track.id }.distinctBy { it.track.url }.sortedByDescending { it.date }
                        next = feed.next?.takeUnless { it == nextPage }
                        displayed += 20
                    }
                    loadingMore = false
                }
            }) { Text("Older episodes") }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AudioPlayerSheet(state: RadioPlaybackState, close: () -> Unit) {
    val context = LocalContext.current
    val queue by RadioPlaybackController.queue.collectAsStateWithLifecycle()
    val spoken = state.spoken
    var dragging by remember(spoken?.id) { mutableStateOf(false) }
    var slider by remember(spoken?.id) { mutableFloatStateOf(0f) }
    var showQueue by remember { mutableStateOf(false) }
    var showSpeed by remember { mutableStateOf(false) }
    var showTimer by remember { mutableStateOf(false) }
    val links = LocalUriHandler.current
    ModalBottomSheet(onDismissRequest = close, containerColor = audioTile, contentColor = Color.White) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text(spoken?.let { it.publisher.ifBlank { if (it.briefing) "News Brief" else "Podcast" } } ?: "Live Radio",
                color = QuickiesChromeMuted, style = MaterialTheme.typography.labelMedium)
            Text(state.activeStation?.name.orEmpty(), style = MaterialTheme.typography.titleMedium)
            if (spoken != null && spoken.source.isNotBlank()) TextButton({ runCatching { links.openUri(spoken.source) } },
                contentPadding = PaddingValues(0.dp)) { Text("Publisher page", color = QuickiesChromeMuted) }
            if (spoken != null && state.durationMs > 0) {
                val progress = if (dragging) slider else state.positionMs.coerceIn(0, state.durationMs).toFloat()
                Slider(progress, { slider = it; dragging = true }, valueRange = 0f..state.durationMs.toFloat(),
                    onValueChangeFinished = { RadioPlaybackController.seek(context, slider.toLong()); dragging = false })
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(audioClock(progress.toLong()), color = QuickiesChromeMuted)
                    Text("−" + audioClock((state.durationMs - progress.toLong()).coerceAtLeast(0)), color = QuickiesChromeMuted)
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
                if (spoken != null) {
                    TextButton({ RadioPlaybackController.skip(context, queue.index - 1) }, enabled = queue.index > 0) { Text("Previous") }
                    TextButton({ RadioPlaybackController.seek(context, state.positionMs - 15_000) }, enabled = state.durationMs > 0) { Text("−15s") }
                }
                IconButton({ RadioPlaybackController.togglePlayPause(context) }) {
                    Icon(if (state.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (state.playing) "Pause" else "Play")
                }
                if (spoken != null) {
                    TextButton({ RadioPlaybackController.seek(context, state.positionMs + 30_000) }, enabled = state.durationMs > 0) { Text("+30s") }
                    TextButton({ RadioPlaybackController.skip(context, queue.index + 1) }, enabled = queue.index < queue.tracks.lastIndex) { Text("Next") }
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                if (spoken != null) Box {
                    TextButton({ showSpeed = true }) { Text(state.speed.toString() + "×") }
                    DropdownMenu(showSpeed, { showSpeed = false }) {
                        listOf(0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f).forEach { speed ->
                            DropdownMenuItem(text = { Text(speed.toString() + "×") },
                                onClick = { RadioPlaybackController.speed(context, speed); showSpeed = false })
                        }
                    }
                }
                Box {
                    TextButton({ showTimer = true }) { Text("Sleep timer") }
                    DropdownMenu(showTimer, { showTimer = false }) {
                        listOf(0, 15, 30, 45, 60).forEach { minutes ->
                            DropdownMenuItem(text = { Text(if (minutes == 0) "Off" else "$minutes min") },
                                onClick = { RadioPlaybackController.sleep(context, minutes); showTimer = false })
                        }
                    }
                }
                if (spoken != null) TextButton({ showQueue = !showQueue }) { Text("Queue") }
            }
            if (showQueue && spoken != null) LazyColumn(Modifier.heightIn(max = 240.dp)) {
                items(queue.tracks.size, key = { queue.tracks[it].id }) { index ->
                    val track = queue.tracks[index]
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(track.title, Modifier.weight(1f).clickable { RadioPlaybackController.skip(context, index) },
                            maxLines = 1, overflow = TextOverflow.Ellipsis, color = if (queue.index == index) Color.White else QuickiesChromeMuted)
                        TextButton({ RadioPlaybackController.moveQueueItem(index, index - 1) }, enabled = index > 0) { Text("Up") }
                        TextButton({ RadioPlaybackController.moveQueueItem(index, index + 1) }, enabled = index < queue.tracks.lastIndex) { Text("Down") }
                    }
                }
            }
        }
    }
}

private fun dateLabel(date: Long): String =
    date.takeIf { it > 0 }?.let { DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(it)) }.orEmpty()

private fun audioClock(ms: Long): String {
    val seconds = ms / 1000
    return String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60)
}
