package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Radio
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.foundation.shape.RoundedCornerShape
import coil.compose.AsyncImage
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.QuickiesApplication
import com.example.audio.AudioShow
import com.example.audio.AudioSearch
import com.example.audio.matchesAudio
import com.example.data.radio.RadioLogos
import com.example.data.radio.RadioCategory
import com.example.data.radio.combineRadioMetadata
import com.example.data.radio.radioSecondaryText
import com.example.data.radio.streamCandidates
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.conflate
import com.example.data.radio.RadioFilters
import com.example.data.radio.isManualRadioStation
import com.example.data.radio.matches
import com.example.data.radio.matchesRadio
import com.example.data.radio.validRadioUrl
import com.example.data.radio.verifyRadioPlayback
import com.example.model.RadioStation
import com.example.radio.RadioPlaybackState
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.MonochromeContent
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.viewmodel.RadioDirectoryState

private val languages = linkedMapOf(
    "South Asia" to listOf("Punjabi", "Hindi", "Bengali", "Urdu", "Tamil"),
    "East and Southeast Asia" to listOf("Chinese (Mandarin)", "Cantonese", "Filipino / Tagalog", "Indonesian", "Japanese"),
    "Europe and the Americas" to listOf("Spanish", "Portuguese", "Russian", "German"),
    "Africa and the Middle East" to listOf("Arabic", "Amharic")
)
private val countries = linkedMapOf(
    "North America" to listOf("Canada", "United States", "Mexico"),
    "Asia" to listOf("India", "China", "Indonesia", "Pakistan", "Bangladesh", "Philippines", "Japan"),
    "Europe" to listOf("Russia", "United Kingdom", "France", "Germany"),
    "Africa" to listOf("Nigeria", "Ethiopia"),
    "South America" to listOf("Brazil"),
    "Oceania" to listOf("Australia")
)

@Composable
internal fun RadioScreen(
    directoryState: RadioDirectoryState,
    dark: Boolean,
    playbackState: RadioPlaybackState,
    favoriteStations: List<RadioStation>,
    recentStations: List<RadioStation>,
    manualStations: List<RadioStation>,
    onQueryChange: (String) -> Unit,
    onSelectCategory: (RadioCategory, String) -> Unit,
    onSelectFavoritesOnly: (Boolean) -> Unit,
    onChangeFilters: (RadioFilters) -> Unit,
    onRetryDirectory: () -> Unit,
    onLoadMore: () -> Unit,
    audioFavorites: List<AudioShow>,
    onOpenAudioFavorite: (AudioShow) -> Unit,
    onRemoveAudioFavorite: (AudioShow) -> Unit,
    onPlayStation: (RadioStation) -> Unit,
    onToggleFavorite: (RadioStation) -> Unit,
    onSaveStation: (String?, String, String, String, String) -> Boolean,
    onDeleteStation: (RadioStation) -> Unit,
    onDismissPlaybackError: () -> Unit
) = MonochromeContent(dark, Modifier.fillMaxSize()) {
    var editorId by rememberSaveable { mutableStateOf<String?>(null) }
    var deleteId by rememberSaveable { mutableStateOf<String?>(null) }
    val manualById = remember(manualStations) { manualStations.associateBy { it.stationUuid } }
    editorId?.let { id ->
        ManualStationDialog(manualById[id], onSaveStation) { editorId = null }
    }
    deleteId?.let { id ->
        manualById[id]?.let { station ->
            AlertDialog(
                onDismissRequest = { deleteId = null },
                title = { Text("Delete ${station.name}?") },
                text = { Text("The station will be removed from this device and its favourites.") },
                confirmButton = { TextButton({ onDeleteStation(station); deleteId = null }) { Text("Delete") } },
                dismissButton = { TextButton({ deleteId = null }) { Text("Cancel") } }
            )
        }
    }

    val category = directoryState.category
    val favoritesOnly = directoryState.favoritesOnly
    val query = if (favoritesOnly) directoryState.favoritesQuery else directoryState.query
    val filters = directoryState.filters
    val backToDirectory = { onSelectFavoritesOnly(false) }
    BackHandler(enabled = favoritesOnly, onBack = backToDirectory)
    val favoritesById = remember(favoriteStations) { favoriteStations.associateBy { it.stationUuid } }
    val favoritesByStream = remember(favoriteStations) {
        favoriteStations.flatMap { station -> station.streamCandidates().map { it to station } }.toMap()
    }
    val directoryByStream = remember(directoryState.stations, recentStations) {
        (recentStations + directoryState.stations).flatMap { station -> station.streamCandidates().map { it to station } }.toMap()
    }
    val groups = remember(favoritesOnly, favoriteStations, recentStations, manualStations, filters, query, category, directoryState.stations, directoryByStream) {
        val sourceGroups = if (favoritesOnly) {
            listOf("Favourites" to favoriteStations.filter { matchesRadio(it, query, RadioCategory.POPULAR) }.map { station ->
                directoryByStream[station.streamUrl]?.let { combineRadioMetadata(station, it) } ?: station
            })
        } else {
            val matchingManual = manualStations.filter { filters.matches(it) && matchesRadio(it, query, RadioCategory.POPULAR) }
            val recent = if (category == RadioCategory.POPULAR && query.isBlank()) recentStations.filter(filters::matches) else emptyList()
            val title = if (query.isNotBlank()) "Search results" else if (category == RadioCategory.POPULAR) "Popular" else category.title
            listOf("Recently played" to recent, "My stations" to matchingManual, title to directoryState.stations)
        }
        val seenIds = mutableSetOf<String>()
        val seenUrls = mutableSetOf<String>()
        sourceGroups.mapNotNull { (title, stations) ->
            val distinct = stations.filter { station ->
                station.stationUuid !in seenIds && station.streamUrl !in seenUrls &&
                    seenIds.add(station.stationUuid) && seenUrls.add(station.streamUrl)
            }
            (title to distinct).takeIf { distinct.isNotEmpty() }
        }
    }
    val listState = rememberLazyListState()
    val context = LocalContext.current
    val logos = (context.applicationContext as QuickiesApplication).radioLogos
    val matchingAudioFavorites = remember(audioFavorites, query, favoritesOnly) {
        if (favoritesOnly) audioFavorites.filter { matchesAudio(it, AudioSearch(query)) } else emptyList()
    }
    val rows = remember(groups) { groups.flatMap { it.second } }
    val rowPositions = remember(rows) { rows.mapIndexed { index, station -> station.stationUuid to index }.toMap() }
    LaunchedEffect(listState, rows) {
        val prefetched = mutableSetOf<String>()
        snapshotFlow {
            listState.layoutInfo.visibleItemsInfo.asReversed().firstNotNullOfOrNull { (it.key as? String)?.let(rowPositions::get) }
        }.conflate().collect { lastVisible ->
            if (lastVisible == null) return@collect
            val urls = rows.asSequence().drop(lastVisible + 1).take(18)
                .mapNotNull { validRadioUrl(it.favicon) }.filter(prefetched::add).toList()
            for (batch in urls.chunked(3)) {
                coroutineScope { batch.map { url -> async { logos.loader.execute(logos.request(context, url)) } }.awaitAll() }
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        OutlinedTextField(query, onQueryChange, Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("radio_search"),
            placeholder = { Text("Station, city, country, language or genre") }, singleLine = true,
            leadingIcon = { Icon(Icons.Outlined.Search, null) },
            trailingIcon = {
                Row {
                    if (query.isNotBlank()) IconButton({ onQueryChange("") }) { Icon(Icons.Outlined.Close, "Clear search") }
                    if (!favoritesOnly) IconButton({ editorId = "" }) { Icon(Icons.Outlined.Add, "Add station") }
                }
            })
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            FilterChip(
                selected = favoritesOnly,
                onClick = { onSelectFavoritesOnly(!favoritesOnly) },
                label = {
                    Icon(
                        if (favoritesOnly) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                        "Favourites",
                        tint = if (favoritesOnly) MapleCrimson else MaterialTheme.colorScheme.onSurface,
                        modifier = Modifier.size(18.dp)
                    )
                }
            )
            Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()).padding(end = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                RadioCategory.entries.filter { it in setOf(RadioCategory.POPULAR, RadioCategory.NEWS, RadioCategory.MUSIC, RadioCategory.TALK) }.forEach { option ->
                    FilterChip(!favoritesOnly && category == option, { onSelectCategory(option, directoryState.query) }, { Text(option.title) })
                }
            }
        }
        if (!favoritesOnly) {
            Row(
                Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                RadioFilterMenu("Language", filters.language, languages, listOf("English", "French")) { onChangeFilters(filters.copy(language = it)) }
                RadioFilterMenu("Country", filters.country, countries) { onChangeFilters(filters.copy(country = it)) }
            }
        }

        if (directoryState.loading && !favoritesOnly) LinearProgressIndicator(Modifier.fillMaxWidth(), color = MapleCrimson)
        playbackState.errorMessage?.let { error ->
            Row(Modifier.fillMaxWidth().padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(error, Modifier.weight(1f), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                IconButton(onDismissPlaybackError) { Icon(Icons.Outlined.Close, "Dismiss playback error") }
            }
        }
        LazyColumn(state = listState, contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
            groups.forEach { (title, stations) ->
                item(key = "section_" + title) {
                    Text(title, Modifier.padding(top = 10.dp, bottom = 4.dp),
                        style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                items(stations, key = { it.stationUuid }, contentType = { "station" }) { station ->
                    val favorite = remember(station, favoritesById, favoritesByStream) {
                        favoritesById[station.stationUuid] ?: station.streamCandidates().firstNotNullOfOrNull(favoritesByStream::get)
                    }
                    CompactStationRow(station, playbackState.activeStation?.stationUuid == station.stationUuid,
                        playbackState.playing, playbackState.buffering, favorite != null, logos,
                        { onPlayStation(station) }, { onToggleFavorite(favorite ?: station) },
                        { editorId = station.stationUuid }, { deleteId = station.stationUuid })
                }
            }
            if (matchingAudioFavorites.isNotEmpty() && groups.isEmpty()) item(key = "section_Favourites") {
                Text("Favourites", Modifier.padding(top = 10.dp, bottom = 4.dp),
                    style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            items(matchingAudioFavorites, key = { it.id }, contentType = { "audio_favorite" }) { show ->
                AudioShowRow(show, favorited = true, onPlay = { onOpenAudioFavorite(show) },
                    onFavorite = { onRemoveAudioFavorite(show) })
            }
            if (!favoritesOnly && directoryState.hasMore) item(key = "more_stations") {
                TextButton(onLoadMore) { Text("Load more stations") }
            }
            if (!favoritesOnly && directoryState.error != null) item {
                Text(directoryState.error, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                TextButton(onRetryDirectory) { Text("Retry directories") }
            }
            if (groups.isEmpty() && matchingAudioFavorites.isEmpty() && (favoritesOnly || !directoryState.loading) && (favoritesOnly || directoryState.error == null)) item {
                Text(if (favoritesOnly && query.isBlank()) "No favourite stations yet." else "No stations match your search.",
                    Modifier.padding(vertical = 14.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun RadioFilterMenu(label: String, selected: String?, options: Map<String, List<String>>, direct: List<String> = emptyList(), onChange: (String?) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    var group by remember { mutableStateOf<String?>(null) }
    fun close() { expanded = false; group = null }
    Box {
        FilterChip(
            selected = selected != null,
            onClick = { expanded = !expanded },
            label = { Text(selected ?: label) },
            trailingIcon = { Icon(Icons.Filled.ArrowDropDown, null, modifier = Modifier.size(18.dp)) }
        )
        DropdownMenu(
            expanded = expanded, onDismissRequest = ::close,
            modifier = Modifier.heightIn(max = 304.dp).widthIn(min = 196.dp)
        ) {
            val current = group
            if (current == null) {
                DropdownMenuItem(text = { Text("All") }, onClick = { close(); onChange(null) })
                direct.forEach { option ->
                    DropdownMenuItem(text = { Text(option) }, onClick = { close(); onChange(option) })
                }
                options.keys.forEach { name ->
                    DropdownMenuItem(text = { Text(name) }, onClick = { group = name })
                }
            } else {
                DropdownMenuItem(text = { Text("‹  All groups") }, onClick = { group = null })
                options[current].orEmpty().forEach { option ->
                    DropdownMenuItem(text = { Text(option) }, onClick = { close(); onChange(option) })
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CompactStationRow(
    station: RadioStation, selected: Boolean, playing: Boolean, buffering: Boolean, favorite: Boolean, logos: RadioLogos,
    onPlay: () -> Unit, onFavorite: () -> Unit, onEdit: () -> Unit, onDelete: () -> Unit
) {
    val isPlaying = selected && playing
    var actions by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onPlay) {
            if (selected && buffering) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            else Icon(if (isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                if (isPlaying) "Pause ${station.name}" else "Play ${station.name}",
                tint = if (isPlaying) MapleCrimson else MaterialTheme.colorScheme.onSurface)
        }
        val context = LocalContext.current
        val logo = remember(station.favicon, context, logos) {
            validRadioUrl(station.favicon)?.let { logos.request(context, it) }
        }
        val stationIcon = rememberVectorPainter(Icons.Outlined.Radio)
        Box(
            Modifier.size(32.dp).clip(RoundedCornerShape(6.dp)).background(MaterialTheme.colorScheme.surfaceVariant),
            contentAlignment = Alignment.Center
        ) {
            Icon(stationIcon, contentDescription = null, modifier = Modifier.size(22.dp),
                tint = MaterialTheme.colorScheme.onSurfaceVariant)
            if (logo != null) AsyncImage(model = logo, contentDescription = null, imageLoader = logos.loader,
                modifier = Modifier.size(32.dp))
        }
        Column(Modifier.weight(1f).combinedClickable(role = Role.Button, onClickLabel = "Play or pause",
            onLongClickLabel = if (station.isManualRadioStation()) "Manage station" else null,
            onLongClick = if (station.isManualRadioStation()) {{ actions = true }} else null,
            onClick = onPlay).padding(start = 8.dp, top = 6.dp, bottom = 6.dp)) {
            Text(station.name, color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.titleSmall)
            val details = remember(station) { station.radioSecondaryText() }
            if (details.isNotEmpty()) Text(details, color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
        }
        IconButton(onFavorite) {
            Icon(if (favorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                if (favorite) "Remove ${station.name} from favourites" else "Add ${station.name} to favourites",
                tint = if (favorite) MapleCrimson else MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (station.isManualRadioStation()) {
            DropdownMenu(actions, { actions = false }) {
                DropdownMenuItem({ Text("Edit station") }, { actions = false; onEdit() })
                DropdownMenuItem({ Text("Delete station") }, { actions = false; onDelete() })
            }
        }
    }
    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
}

@Composable
private fun ManualStationDialog(
    station: RadioStation?,
    onSave: (String?, String, String, String, String) -> Boolean,
    onDismiss: () -> Unit
) {
    var name by rememberSaveable(station?.stationUuid) { mutableStateOf(station?.name.orEmpty()) }
    var url by rememberSaveable(station?.stationUuid) { mutableStateOf(station?.streamUrl.orEmpty()) }
    var language by rememberSaveable(station?.stationUuid) { mutableStateOf(station?.language.orEmpty()) }
    var country by rememberSaveable(station?.stationUuid) { mutableStateOf(station?.country.orEmpty()) }
    var checkingUrl by remember { mutableStateOf<String?>(null) }
    var verification by remember { mutableStateOf<Boolean?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val checking = checkingUrl != null

    LaunchedEffect(checkingUrl) {
        val address = checkingUrl ?: return@LaunchedEffect
        val ready = verifyRadioPlayback(address) != null
        checkingUrl = null
        if (ready) {
            if (onSave(station?.stationUuid, name, address, language, country)) onDismiss()
            else error = "The station could not be saved."
        } else {
            verification = false
        }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (station == null) "Add station" else "Edit station") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                OutlinedTextField(name, { name = it.take(145) }, label = { Text("Station name") },
                    singleLine = true, enabled = !checking)
                OutlinedTextField(url, { url = it.take(2048); verification = null; error = null },
                    label = { Text("HTTPS stream or playlist URL") }, singleLine = true, enabled = !checking,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri), isError = error != null)
                OutlinedTextField(language, { language = it.take(120) }, label = { Text("Language (optional)") },
                    singleLine = true, enabled = !checking)
                OutlinedTextField(country, { country = it.take(95) }, label = { Text("Country (optional)") },
                    singleLine = true, enabled = !checking)
                if (checking) LinearProgressIndicator(Modifier.fillMaxWidth())
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                if (verification == false) Text("Playback could not be verified. Check the stream or retry.",
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = {
            TextButton(enabled = !checking && name.isNotBlank() && url.isNotBlank(), onClick = {
                val address = validRadioUrl(url)
                when {
                    address == null -> error = "Enter a valid HTTPS URL without a username or password."
                    else -> { error = null; checkingUrl = address }
                }
            }) { Text(if (verification == false) "Retry verification" else "Verify and save") }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } }
    )
}
