package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.material.icons.outlined.MoreVert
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.radio.RadioCategory
import com.example.data.radio.RadioFilters
import com.example.data.radio.isManualRadioStation
import com.example.data.radio.matches
import com.example.data.radio.matchesRadio
import com.example.data.radio.validRadioUrl
import com.example.data.radio.verifyRadioPlayback
import com.example.model.RadioStation
import com.example.radio.RadioPlaybackState
import com.example.ui.components.openExternalUrl
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.MonochromeContent
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.viewmodel.RadioDirectoryState

private val languages = linkedMapOf(
    "Canada’s official languages" to listOf("English", "French"),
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
    onSelectCategory: (RadioCategory) -> Unit,
    onSelectFavoritesOnly: (Boolean) -> Unit,
    onChangeFilters: (RadioFilters) -> Unit,
    onRetryDirectory: () -> Unit,
    onLoadMore: () -> Unit,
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
    val favoriteIds = remember(favoriteStations) { favoriteStations.map { it.stationUuid }.toSet() }
    val favoriteUrls = remember(favoriteStations) { favoriteStations.map { it.streamUrl }.toSet() }
    val matchingManual = manualStations.filter { filters.matches(it) && matchesRadio(it, query, RadioCategory.POPULAR) && matchesRadio(it, "", category) }
    val recent = if (category == RadioCategory.POPULAR && query.isBlank()) recentStations.filter(filters::matches) else emptyList()
    val groups = if (favoritesOnly) {
        listOf("Favourites" to favoriteStations.filter { matchesRadio(it, query, RadioCategory.POPULAR) })
    } else {
        listOf("Recently played" to recent, "My stations" to matchingManual,
            (if (query.isBlank()) category.title else "Search results") to directoryState.stations)
    }

    Column(Modifier.fillMaxSize()) {
        Row(
            Modifier.fillMaxWidth().background(QuickiesChromeBlack).padding(start = 16.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("Live Radio", Modifier.weight(1f), color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.headlineSmall)
            IconButton({ editorId = "" }) { Icon(Icons.Outlined.Add, "Add station", tint = QuickiesChromeOnPrimary) }
        }
        OutlinedTextField(query, onQueryChange, Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("radio_search"),
            placeholder = { Text("Station, city, country, language or genre") }, singleLine = true,
            leadingIcon = { Icon(Icons.Outlined.Search, null) },
            trailingIcon = if (query.isBlank()) null else {
                { IconButton({ onQueryChange("") }) { Icon(Icons.Outlined.Close, "Clear search") } }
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
                    FilterChip(!favoritesOnly && category == option, { onSelectCategory(option) }, { Text(option.title) })
                }
            }
        }
        if (!favoritesOnly) {
            Row(
                Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                RadioFilterMenu("Language", filters.language, languages) { onChangeFilters(filters.copy(language = it)) }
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
        val listState = androidx.compose.foundation.lazy.rememberLazyListState()
        var shown by remember(query, category, filters, favoritesOnly) { mutableStateOf(30) }
        LaunchedEffect(query, category, filters, favoritesOnly) { listState.scrollToItem(0) }
        LazyColumn(state = listState, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
            val seenIds = mutableSetOf<String>()
            val seenUrls = mutableSetOf<String>()
            groups.forEach { (title, stations) ->
                val visibleStations = if (stations === directoryState.stations) stations.take(shown) else stations
                val distinct = visibleStations.filter { station ->
                    station.stationUuid !in seenIds && station.streamUrl !in seenUrls &&
                        seenIds.add(station.stationUuid) && seenUrls.add(station.streamUrl)
                }
                if (distinct.isNotEmpty()) {
                    item(key = "section_$title") {
                        Text(title, Modifier.padding(top = 10.dp, bottom = 4.dp),
                            style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    items(distinct, key = { it.stationUuid }) { station ->
                        val favorite = favoriteStations.firstOrNull { it.stationUuid == station.stationUuid || it.streamUrl == station.streamUrl }
                        CompactStationRow(station, playbackState,
                            station.stationUuid in favoriteIds || station.streamUrl in favoriteUrls,
                            { onPlayStation(station) }, { onToggleFavorite(favorite ?: station) },
                            { editorId = station.stationUuid }, { deleteId = station.stationUuid })
                    }
                }
            }
            if (!favoritesOnly && shown < directoryState.stations.size) item(key = "more_stations_$shown") {
                val currentLimit = shown
                LaunchedEffect(currentLimit) {
                    kotlinx.coroutines.delay(150)
                    if (shown == currentLimit) shown += 30
                }
            } else if (!favoritesOnly && directoryState.nextPage != null) item(key = "directory_page_${directoryState.nextPage}") {
                LaunchedEffect(directoryState.nextPage) { if (!directoryState.pagingError) onLoadMore() }
                if (directoryState.loadingMore) LinearProgressIndicator(Modifier.fillMaxWidth().padding(vertical = 8.dp))
                if (directoryState.pagingError) TextButton(onLoadMore) { Text("Retry loading more stations") }
            } else if (seenIds.isNotEmpty() && (favoritesOnly || !directoryState.loading)) item(key = "station_list_end") {
                Text("End of list", Modifier.padding(vertical = 14.dp), style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (!favoritesOnly && directoryState.error != null) item {
                Text(directoryState.error, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                TextButton(onRetryDirectory) { Text("Retry directories") }
            }
            if (seenIds.isEmpty() && (favoritesOnly || !directoryState.loading) && (favoritesOnly || directoryState.error == null)) item {
                Text(if (favoritesOnly && query.isBlank()) "No favourite stations yet." else "No stations match your search.",
                    Modifier.padding(vertical = 14.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun RadioFilterMenu(label: String, selected: String?, options: Map<String, List<String>>, onChange: (String?) -> Unit) {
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
                DropdownMenuItem(text = { Text("Any ${label.lowercase()}") }, onClick = { close(); onChange(null) })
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

@Composable
private fun CompactStationRow(
    station: RadioStation, playback: RadioPlaybackState, favorite: Boolean,
    onPlay: () -> Unit, onFavorite: () -> Unit, onEdit: () -> Unit, onDelete: () -> Unit
) {
    val context = LocalContext.current
    val selected = playback.activeStation?.stationUuid == station.stationUuid
    val playing = selected && playback.playing
    var actions by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onPlay) {
            if (selected && playback.buffering) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            else Icon(if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                if (playing) "Pause ${station.name}" else "Play ${station.name}",
                tint = if (playing) MapleCrimson else MaterialTheme.colorScheme.onSurface)
        }
        Column(Modifier.weight(1f).clickable(role = Role.Button, onClickLabel = "Play or pause", onClick = onPlay).padding(vertical = 6.dp)) {
            Text(station.name, color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.titleSmall)
            val details = listOf(station.state, station.country, station.language,
                station.tags.split(',').firstOrNull().orEmpty()).filter(String::isNotBlank).distinct()
            if (details.isNotEmpty()) Text(details.joinToString(" · "), color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
        }
        IconButton(onFavorite) {
            Icon(if (favorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                if (favorite) "Remove ${station.name} from favourites" else "Add ${station.name} to favourites",
                tint = if (favorite) MapleCrimson else MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (station.isManualRadioStation() || station.sourceWebsite.isNotBlank()) {
            androidx.compose.foundation.layout.Box {
                IconButton({ actions = true }) { Icon(Icons.Outlined.MoreVert, "Options for ${station.name}") }
                DropdownMenu(actions, { actions = false }) {
                    if (station.isManualRadioStation()) {
                        DropdownMenuItem({ Text("Edit station") }, { actions = false; onEdit() })
                        DropdownMenuItem({ Text("Delete station") }, { actions = false; onDelete() })
                    }
                    if (station.sourceWebsite.isNotBlank()) {
                        DropdownMenuItem({ Text("Broadcaster website") }, {
                            actions = false
                            openExternalUrl(context, station.sourceWebsite)
                        })
                    }
                }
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
                if (verification == false) Text("Playback could not be verified. Check the stream address and try again.",
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = {
            TextButton(enabled = !checking && name.isNotBlank() && url.isNotBlank(), onClick = {
                val address = validRadioUrl(url)
                when {
                    address == null -> error = "Enter a valid HTTPS URL without a username or password."
                    else -> { error = null; verification = null; checkingUrl = address }
                }
            }) { Text(if (verification == false) "Retry verification" else "Verify and save") }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } }
    )
}
