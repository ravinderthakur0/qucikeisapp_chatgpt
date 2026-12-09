package com.example.ui.screens

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Radio
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.model.RadioStation
import com.example.radio.RadioPlaybackState
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeBorder
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import com.example.ui.theme.StatusError
import com.example.ui.viewmodel.RadioDirectoryState

@Composable
fun RadioScreen(
    directoryState: RadioDirectoryState,
    playbackState: RadioPlaybackState,
    favoriteStations: List<RadioStation>,
    favoriteIds: Set<String>,
    onQueryChange: (String) -> Unit,
    onSelectWorldwide: (Boolean) -> Unit,
    onSelectFavoritesOnly: (Boolean) -> Unit,
    onRetryDirectory: () -> Unit,
    onPlayStation: (RadioStation) -> Unit,
    onToggleFavorite: (RadioStation) -> Unit,
    onDismissPlaybackError: () -> Unit,
    modifier: Modifier = Modifier
) {
    val displayedStations = if (directoryState.favoritesOnly) {
        val q = directoryState.query.trim().lowercase()
        if (q.isBlank()) favoriteStations else favoriteStations.filter {
            it.name.lowercase().contains(q) || it.tags.lowercase().contains(q) || it.country.lowercase().contains(q)
        }
    } else {
        directoryState.stations
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(QuickiesChromeBlack)
    ) {
        // Atmospheric dark broadcast studio header
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(112.dp)
        ) {
            Image(
                painter = painterResource(id = R.drawable.img_radio_studio_1796249403526),
                contentDescription = "Quickies Live Radio broadcast studio",
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            colors = listOf(
                                QuickiesChromeBlack.copy(alpha = 0.45f),
                                QuickiesChromeBlack.copy(alpha = 0.92f)
                            )
                        )
                    )
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                contentAlignment = Alignment.BottomStart
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Bottom,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(8.dp)
                                    .clip(CircleShape)
                                    .background(MapleCrimson)
                            )
                            Spacer(modifier = Modifier.width(6.dp))
                            Text(
                                text = "FREE LIVE RADIO",
                                style = MaterialTheme.typography.labelSmall.copy(
                                    color = MapleCrimson,
                                    fontWeight = FontWeight.Bold
                                )
                            )
                        }
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = if (directoryState.worldwide) "Worldwide Broadcasts" else "Canadian Radio",
                            style = MaterialTheme.typography.headlineMedium.copy(color = QuickiesChromeOnPrimary)
                        )
                    }
                    IconButton(
                        onClick = onRetryDirectory,
                        modifier = Modifier.testTag("radio_refresh_button")
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Refresh,
                            contentDescription = "Refresh stations",
                            tint = QuickiesChromeOnPrimary
                        )
                    }
                }
            }
        }

        // Search input
        OutlinedTextField(
            value = directoryState.query,
            onValueChange = onQueryChange,
            singleLine = true,
            placeholder = {
                Text(
                    text = "Search CBC, news, jazz, city…",
                    style = MaterialTheme.typography.bodyMedium.copy(color = QuickiesChromeMuted)
                )
            },
            leadingIcon = {
                Icon(
                    imageVector = Icons.Outlined.Search,
                    contentDescription = "Search radio stations",
                    tint = QuickiesChromeMuted
                )
            },
            trailingIcon = {
                if (directoryState.query.isNotEmpty()) {
                    IconButton(onClick = { onQueryChange("") }) {
                        Icon(
                            imageVector = Icons.Outlined.Close,
                            contentDescription = "Clear search",
                            tint = QuickiesChromeMuted
                        )
                    }
                }
            },
            colors = OutlinedTextFieldDefaults.colors(
                focusedContainerColor = QuickiesChromeSurface,
                unfocusedContainerColor = QuickiesChromeSurface,
                focusedBorderColor = MapleCrimson,
                unfocusedBorderColor = QuickiesChromeBorder,
                focusedTextColor = QuickiesChromeOnPrimary,
                unfocusedTextColor = QuickiesChromeOnPrimary
            ),
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 8.dp)
                .testTag("radio_search_input")
        )

        // Scope filter tabs: Canada | Worldwide | Favorites
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            RadioScopeSegment(
                label = "Canada",
                selected = !directoryState.worldwide && !directoryState.favoritesOnly,
                onClick = { onSelectWorldwide(false) },
                testTag = "radio_filter_canada",
                modifier = Modifier.weight(1f)
            )
            RadioScopeSegment(
                label = "Worldwide",
                selected = directoryState.worldwide && !directoryState.favoritesOnly,
                onClick = { onSelectWorldwide(true) },
                testTag = "radio_filter_worldwide",
                modifier = Modifier.weight(1f)
            )
            RadioScopeSegment(
                label = "Favorites (${favoriteStations.size})",
                selected = directoryState.favoritesOnly,
                onClick = { onSelectFavoritesOnly(!directoryState.favoritesOnly) },
                testTag = "radio_filter_favorites",
                modifier = Modifier.weight(1f)
            )
        }

        // Clean stream error banner when a stream is unavailable
        if (!playbackState.errorMessage.isNullOrBlank()) {
            Surface(
                color = StatusError.copy(alpha = 0.16f),
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 6.dp)
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Outlined.WarningAmber,
                        contentDescription = null,
                        tint = StatusError,
                        modifier = Modifier.size(20.dp)
                    )
                    Spacer(modifier = Modifier.width(10.dp))
                    Text(
                        text = playbackState.errorMessage,
                        style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeOnPrimary),
                        modifier = Modifier.weight(1f)
                    )
                    IconButton(onClick = onDismissPlaybackError) {
                        Icon(
                            imageVector = Icons.Outlined.Close,
                            contentDescription = "Dismiss stream error",
                            tint = QuickiesChromeMuted,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }
        }

        // Station list
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
        ) {
            when {
                directoryState.loading && displayedStations.isEmpty() -> {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(color = MapleCrimson)
                    }
                }
                !directoryState.error.isNullOrBlank() && displayedStations.isEmpty() -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(28.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Radio,
                            contentDescription = null,
                            tint = QuickiesChromeMuted,
                            modifier = Modifier.size(42.dp)
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        Text(
                            text = directoryState.error,
                            style = MaterialTheme.typography.bodyMedium.copy(color = QuickiesChromeMuted)
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        TextButton(onClick = onRetryDirectory) {
                            Text("Retry", color = MapleCrimson)
                        }
                    }
                }
                displayedStations.isEmpty() -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(28.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Radio,
                            contentDescription = null,
                            tint = QuickiesChromeMuted,
                            modifier = Modifier.size(42.dp)
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        Text(
                            text = if (directoryState.favoritesOnly) {
                                "No favorite stations saved yet"
                            } else {
                                "No HTTPS stations matched your search"
                            },
                            style = MaterialTheme.typography.titleMedium.copy(color = QuickiesChromeOnPrimary)
                        )
                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = if (directoryState.favoritesOnly) {
                                "Tap the heart icon on any Canadian or worldwide station to save it."
                            } else {
                                "Try another keyword or switch to Worldwide."
                            },
                            style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                        )
                    }
                }
                else -> {
                    LazyColumn(
                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier
                            .fillMaxSize()
                            .testTag("radio_station_list")
                    ) {
                        items(displayedStations, key = { it.stationUuid }) { station ->
                            val isCurrent = playbackState.activeStation?.stationUuid == station.stationUuid
                            val isPlaying = isCurrent && playbackState.playing
                            val isBuffering = isCurrent && playbackState.buffering
                            val isFav = station.stationUuid in favoriteIds
                            RadioStationRow(
                                station = station,
                                isCurrent = isCurrent,
                                isPlaying = isPlaying,
                                isBuffering = isBuffering,
                                isFavorite = isFav,
                                onPlayClick = { onPlayStation(station) },
                                onFavoriteClick = { onToggleFavorite(station) }
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun RadioScopeSegment(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    testTag: String,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .minimumInteractiveComponentSize()
            .clip(RoundedCornerShape(10.dp))
            .background(if (selected) MapleCrimson else QuickiesChromeSurface)
            .border(
                width = 1.dp,
                color = if (selected) MapleCrimson else QuickiesChromeBorder,
                shape = RoundedCornerShape(10.dp)
            )
            .clickable(onClick = onClick)
            .testTag(testTag)
            .padding(vertical = 10.dp, horizontal = 6.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium.copy(
                color = if (selected) Color.White else QuickiesChromeMuted,
                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
            ),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun RadioStationRow(
    station: RadioStation,
    isCurrent: Boolean,
    isPlaying: Boolean,
    isBuffering: Boolean,
    isFavorite: Boolean,
    onPlayClick: () -> Unit,
    onFavoriteClick: () -> Unit
) {
    Surface(
        color = if (isCurrent) QuickiesChromeSurface else QuickiesChromeBlack,
        shape = RoundedCornerShape(14.dp),
        modifier = Modifier
            .fillMaxWidth()
            .border(
                width = 1.dp,
                color = if (isCurrent) MapleCrimson else QuickiesChromeBorder,
                shape = RoundedCornerShape(14.dp)
            )
            .clickable(onClick = onPlayClick)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(if (isCurrent) MapleCrimson else QuickiesChromeBlack),
                contentAlignment = Alignment.Center
            ) {
                if (isBuffering) {
                    CircularProgressIndicator(
                        color = Color.White,
                        strokeWidth = 2.dp,
                        modifier = Modifier.size(20.dp)
                    )
                } else {
                    Icon(
                        imageVector = if (isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                        contentDescription = if (isPlaying) "Pause ${station.name}" else "Play ${station.name}",
                        tint = Color.White,
                        modifier = Modifier.size(22.dp)
                    )
                }
            }

            Spacer(modifier = Modifier.width(12.dp))

            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = station.name,
                    style = MaterialTheme.typography.titleSmall.copy(
                        color = QuickiesChromeOnPrimary,
                        fontWeight = FontWeight.SemiBold
                    ),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(modifier = Modifier.height(2.dp))
                val meta = buildString {
                    if (station.state.isNotBlank()) {
                        append(station.state)
                        append(", ")
                    }
                    append(station.country)
                    if (station.codec.isNotBlank()) {
                        append("  ·  ")
                        append(station.codec)
                    }
                    if (station.bitrate > 0) {
                        append(" ")
                        append(station.bitrate)
                        append("k")
                    }
                }
                Text(
                    text = meta,
                    style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            IconButton(
                onClick = onFavoriteClick,
                modifier = Modifier.testTag("radio_fav_${station.stationUuid}")
            ) {
                Icon(
                    imageVector = if (isFavorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                    contentDescription = if (isFavorite) "Remove favorite" else "Add favorite",
                    tint = if (isFavorite) MapleCrimson else QuickiesChromeMuted
                )
            }
        }
    }
}
