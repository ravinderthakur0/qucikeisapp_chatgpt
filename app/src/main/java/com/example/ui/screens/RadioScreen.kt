package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Favorite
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.radio.RadioCategory
import com.example.data.radio.isManualRadioStation
import com.example.data.radio.matchesRadio
import com.example.data.radio.validRadioUrl
import com.example.data.radio.verifyRadioPlayback
import com.example.model.RadioStation
import com.example.radio.RadioPlaybackState
import com.example.ui.components.openExternalUrl
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBorder
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.viewmodel.RadioDirectoryState

private val languages = listOf("Punjabi", "Hindi", "Tamil", "French", "Urdu", "English", "Spanish", "Arabic")
private val countries = listOf("India", "Canada", "Australia", "USA", "UK", "France", "Pakistan", "Germany")

@Composable
internal fun RadioScreen(
    directoryState: RadioDirectoryState,
    playbackState: RadioPlaybackState,
    favoriteStations: List<RadioStation>,
    recentStations: List<RadioStation>,
    manualStations: List<RadioStation>,
    onQueryChange: (String) -> Unit,
    onSelectCategory: (RadioCategory, String) -> Unit,
    onSelectFavoritesOnly: (Boolean) -> Unit,
    onRetryDirectory: () -> Unit,
    onPlayStation: (RadioStation) -> Unit,
    onToggleFavorite: (RadioStation) -> Unit,
    onSaveStation: (String?, String, String, String, String) -> Boolean,
    onDeleteStation: (RadioStation) -> Unit,
    onDismissPlaybackError: () -> Unit
) {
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

    val query = directoryState.query
    val category = directoryState.category
    val favoritesOnly = directoryState.favoritesOnly
    val backToDirectory = { onSelectFavoritesOnly(false) }
    BackHandler(enabled = favoritesOnly, onBack = backToDirectory)
    val favoriteIds = remember(favoriteStations) { favoriteStations.map { it.stationUuid }.toSet() }
    val favoriteUrls = remember(favoriteStations) { favoriteStations.map { it.streamUrl }.toSet() }
    val matchingManual = manualStations.filter { matchesRadio(it, query, RadioCategory.POPULAR) }
    val recent = if (category == RadioCategory.POPULAR && query.isBlank()) recentStations else emptyList()
    val options = when (category) {
        RadioCategory.LANGUAGES -> languages
        RadioCategory.COUNTRIES -> countries
        else -> emptyList()
    }
    val groups = if (favoritesOnly) {
        listOf("Favourites" to favoriteStations.filter { matchesRadio(it, query, RadioCategory.POPULAR) })
    } else {
        listOf("Recently played" to recent, "My stations" to matchingManual,
            (if (query.isBlank()) category.title else "Search results") to directoryState.stations)
    }

    Column(Modifier.fillMaxSize().background(Color.Black)) {
        Row(
            Modifier.fillMaxWidth().padding(start = if (favoritesOnly) 4.dp else 16.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (favoritesOnly) {
                IconButton(onClick = backToDirectory) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to radio directory", tint = QuickiesChromeOnPrimary)
                }
            }
            Text("Live Radio", Modifier.weight(1f), color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.headlineSmall)
            IconButton({ onSelectFavoritesOnly(!favoritesOnly) }) {
                Icon(if (favoritesOnly) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                    if (favoritesOnly) "Show all stations" else "Show favourites",
                    tint = if (favoritesOnly) MapleCrimson else QuickiesChromeOnPrimary)
            }
            IconButton({ editorId = "" }) { Icon(Icons.Outlined.Add, "Add station", tint = QuickiesChromeOnPrimary) }
        }
        OutlinedTextField(query, onQueryChange, Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("radio_search"),
            placeholder = { Text("Station, city, country, language or genre") }, singleLine = true,
            leadingIcon = { Icon(Icons.Outlined.Search, null) },
            trailingIcon = if (query.isBlank()) null else {
                { IconButton({ onQueryChange("") }) { Icon(Icons.Outlined.Close, "Clear search") } }
            })
        if (!favoritesOnly) {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                RadioCategory.entries.forEach { option ->
                    FilterChip(category == option, { onSelectCategory(option, "") }, { Text(option.title) })
                }
            }
            if (options.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                options.forEach { option ->
                    FilterChip(option == query, { onSelectCategory(category, option) }, { Text(option) })
                }
            }
        }

        if (directoryState.loading && !favoritesOnly) LinearProgressIndicator(Modifier.fillMaxWidth(), color = MapleCrimson)
        playbackState.errorMessage?.let { error ->
            Row(Modifier.fillMaxWidth().padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(error, Modifier.weight(1f), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                IconButton(onDismissPlaybackError) { Icon(Icons.Outlined.Close, "Dismiss playback error") }
            }
        }
        LazyColumn(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
            val seenIds = mutableSetOf<String>()
            val seenUrls = mutableSetOf<String>()
            groups.forEach { (title, stations) ->
                val distinct = stations.filter { station ->
                    station.stationUuid !in seenIds && station.streamUrl !in seenUrls &&
                        seenIds.add(station.stationUuid) && seenUrls.add(station.streamUrl)
                }
                if (distinct.isNotEmpty()) {
                    item(key = "section_$title") {
                        Text(title, Modifier.padding(top = 10.dp, bottom = 4.dp),
                            style = MaterialTheme.typography.titleSmall, color = QuickiesChromeMuted)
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
            if (!favoritesOnly && directoryState.error != null) item {
                Text(directoryState.error, color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall)
                TextButton(onRetryDirectory) { Text("Retry directories") }
            }
            if (seenIds.isEmpty() && (favoritesOnly || !directoryState.loading) && (favoritesOnly || directoryState.error == null)) item {
                Text(if (favoritesOnly && query.isBlank()) "No favourite stations yet." else "No stations match your search.",
                    Modifier.padding(vertical = 14.dp), color = QuickiesChromeMuted)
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
                tint = if (playing) MapleCrimson else QuickiesChromeOnPrimary)
        }
        Column(Modifier.weight(1f).clickable(role = Role.Button, onClickLabel = "Play or pause", onClick = onPlay).padding(vertical = 6.dp)) {
            Text(station.name, color = QuickiesChromeOnPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.titleSmall)
            val details = listOf(station.state, station.country, station.language,
                station.tags.split(',').firstOrNull().orEmpty()).filter(String::isNotBlank).distinct()
            if (details.isNotEmpty()) Text(details.joinToString(" · "), color = QuickiesChromeMuted,
                maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
        }
        IconButton(onFavorite) {
            Icon(if (favorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                if (favorite) "Remove ${station.name} from favourites" else "Add ${station.name} to favourites",
                tint = if (favorite) MapleCrimson else QuickiesChromeMuted)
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
    HorizontalDivider(color = QuickiesChromeBorder)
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
                if (verification == false) Text("Playback could not be verified. You can still save and retry later.",
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = {
            TextButton(enabled = !checking && name.isNotBlank() && url.isNotBlank(), onClick = {
                val address = validRadioUrl(url)
                when {
                    address == null -> error = "Enter a valid HTTPS URL without a username or password."
                    verification == false -> {
                        if (onSave(station?.stationUuid, name, address, language, country)) onDismiss()
                        else error = "The station could not be saved."
                    }
                    else -> { error = null; checkingUrl = address }
                }
            }) { Text(if (verification == false) "Save anyway" else "Verify and save") }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } }
    )
}
