package com.example.ui.screens

import android.Manifest
import android.provider.Settings
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import coil.imageLoader
import com.example.ui.components.rememberAdConsent
import com.example.model.BottomTab
import com.example.model.Article
import com.example.model.RadioStation
import com.example.model.toRadioStation
import com.example.radio.RadioPlaybackController
import com.example.radio.RadioPlaybackState
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeBorder
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import com.example.ui.viewmodel.QuickiesViewModel

@OptIn(coil.annotation.ExperimentalCoilApi::class)
@Composable
fun QuickiesAppShell(
    viewModel: QuickiesViewModel,
    onSignOut: () -> Unit,
    onRequestSignIn: () -> Unit
) {
    val context = LocalContext.current
    val tabState = rememberSaveableStateHolder()
    val snackbarHostState = remember { SnackbarHostState() }
    var showExit by remember { mutableStateOf(false) }

    val selectedTab by viewModel.selectedTab.collectAsStateWithLifecycle()
    val selectedCategory by viewModel.selectedCategory.collectAsStateWithLifecycle()
    val categoryOrder by viewModel.feedCategoryOrder.collectAsStateWithLifecycle()
    val hiddenCategories by viewModel.hiddenFeedCategories.collectAsStateWithLifecycle()
    val feedTopics = remember(categoryOrder, hiddenCategories) { listOf("My Feed", "Local") + categoryOrder.filterNot { it in hiddenCategories } }
    val region by viewModel.localRegion.collectAsStateWithLifecycle()
    var pickingRegion by remember { mutableStateOf(false) }
    LaunchedEffect(selectedCategory) { if (selectedCategory == "Local" && region == null) pickingRegion = true }
    if (pickingRegion) LocalRegionPicker(
        onSelect = { viewModel.chooseRegion(it); pickingRegion = false },
        onDismiss = { pickingRegion = false }
    )
    val refreshingFeed by viewModel.isRefreshingFeed.collectAsStateWithLifecycle()
    val darkCardTheme by viewModel.darkCardTheme.collectAsStateWithLifecycle()
    val clustersByCategoryState by viewModel.clustersByCategoryState.collectAsStateWithLifecycle()
    val offlineBanner by viewModel.offlineBanner.collectAsStateWithLifecycle()
    val savedArticles by viewModel.savedArticles.collectAsStateWithLifecycle()
    val favoriteStationsCloud by viewModel.favoriteStations.collectAsStateWithLifecycle()
    val favoriteStationsLocal by viewModel.localFavoriteStations.collectAsStateWithLifecycle()
    val appConfig by viewModel.appConfig.collectAsStateWithLifecycle()
    val betaSettings by viewModel.betaSettings.collectAsStateWithLifecycle()
    val adConsent by rememberAdConsent(appConfig.adsEnabled)
    val announcement by viewModel.announcement.collectAsStateWithLifecycle()
    announcement?.let { item ->
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { viewModel.dismissAnnouncement(item.id) },
            title = { Text(item.article.headline) },
            text = { Text(item.article.summary) },
            confirmButton = { androidx.compose.material3.TextButton({ viewModel.dismissAnnouncement(item.id) }) { Text("Dismiss") } }
        )
    }
    val sponsoredCards by viewModel.sponsoredCards.collectAsStateWithLifecycle()
    val radioDirectory by viewModel.radioDirectory.collectAsStateWithLifecycle()
    val manualStations by viewModel.manualStations.collectAsStateWithLifecycle()
    val manualRadioFavorites by viewModel.manualRadioFavorites.collectAsStateWithLifecycle()
    val recentStations by viewModel.recentStations.collectAsStateWithLifecycle()
    val playbackState by RadioPlaybackController.state.collectAsStateWithLifecycle()
    LaunchedEffect(playbackState.activeStation?.stationUuid, playbackState.playing) {
        if (playbackState.playing) playbackState.activeStation?.let(viewModel::rememberRadioPlayback)
    }
    val detailCluster by viewModel.detailCluster.collectAsStateWithLifecycle()
    val detailInitialTab by viewModel.detailInitialTab.collectAsStateWithLifecycle()
    val archiveFilter by viewModel.archiveFilter.collectAsStateWithLifecycle()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(viewModel, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            val connectivity = context.getSystemService(android.net.ConnectivityManager::class.java)
            val callback = object : android.net.ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: android.net.Network) {
                    android.os.Handler(android.os.Looper.getMainLooper()).post {
                        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) viewModel.networkAvailable()
                    }
                }
            }
            val registered = runCatching { connectivity?.registerDefaultNetworkCallback(callback) != null }.getOrDefault(false)
            try { viewModel.refreshWhileForeground() }
            finally { if (registered) connectivity?.unregisterNetworkCallback(callback) }
        }
    }
    val customPrompt by viewModel.customAiPrompt.collectAsStateWithLifecycle()
    val personalizationEnabled by viewModel.personalizationEnabled.collectAsStateWithLifecycle()
    val hidden by viewModel.hiddenArticles.collectAsStateWithLifecycle()
    val isAdmin by viewModel.isAdmin.collectAsStateWithLifecycle()
    val showAdminConsole by viewModel.showAdminConsole.collectAsStateWithLifecycle()
    val adminFeeds by viewModel.adminFeeds.collectAsStateWithLifecycle()
    val adminArticles by viewModel.adminArticles.collectAsStateWithLifecycle()
    val adminBusy by viewModel.adminBusy.collectAsStateWithLifecycle()
    val snackbarMessage by viewModel.snackbarMessage.collectAsStateWithLifecycle()

    BackHandler {
        when {
            detailCluster != null -> viewModel.closeStoryDetails()
            selectedTab != BottomTab.NEWS -> viewModel.selectTab(BottomTab.NEWS)
            selectedCategory != "My Feed" -> viewModel.selectCategory("My Feed")
            else -> showExit = true
        }
    }

    if (showExit) androidx.compose.material3.AlertDialog(
        onDismissRequest = { showExit = false },
        title = { Text("Exit Quickies?") },
        confirmButton = { androidx.compose.material3.TextButton({
            showExit = false
            (context as? android.app.Activity)?.finish()
        }) { Text("Exit") } },
        dismissButton = { androidx.compose.material3.TextButton({ showExit = false }) { Text("Stay") } }
    )

    var pendingPlayStation by remember { mutableStateOf<RadioStation?>(null) }
    var notificationPermAsked by remember { mutableStateOf(false) }

    val notificationPermLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { _ ->
        pendingPlayStation?.let { RadioPlaybackController.playStation(context, it) }
        pendingPlayStation = null
    }

    fun startStationWithNotificationCheck(station: RadioStation) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !notificationPermAsked) {
            notificationPermAsked = true
            pendingPlayStation = station
            notificationPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            RadioPlaybackController.playStation(context, station)
        }
    }

    LaunchedEffect(snackbarMessage) {
        val msg = snackbarMessage
        if (!msg.isNullOrBlank()) {
            snackbarHostState.showSnackbar(msg)
            viewModel.consumeSnackbar()
        }
    }

    if (showAdminConsole && isAdmin) {
        AdminConsoleScreen(
            feeds = adminFeeds,
            articles = adminArticles,
            appConfig = appConfig,
            busy = adminBusy,
            onClose = { viewModel.closeAdminConsole() },
            onAddFeed = { name, url, cat, mode, img, credit ->
                viewModel.addFeedAndOptionallyTest(name, url, cat, mode, img, credit)
            },
            onUpdateFeed = { id, name, url, cat, mode, enabled, img, credit ->
                viewModel.updateFeed(id, name, url, cat, mode, enabled, img, credit)
            },
            onTestFeedUrl = { url, cb -> viewModel.testFeedUrl(url, cb) },
            onToggleFeedEnabled = { viewModel.toggleFeedEnabled(it) },
            onDeleteFeed = { viewModel.deleteFeed(it) },
            onRefreshFeed = { viewModel.refreshFeed(it) },
            onRefreshAllFeeds = { viewModel.refreshAllEnabledFeeds() },
            onApproveArticle = { viewModel.approveArticle(it) },
            onUnpublishArticle = { viewModel.unpublishArticle(it) },
            onDeleteArticle = { viewModel.deleteArticle(it) },
            onCreateManualStory = { h, s, c, p, a, cr, u, img, showImg, pubNow, spon ->
                viewModel.createManualStory(h, s, c, p, a, cr, u, img, showImg, pubNow, spon)
            },
            betaSettings = betaSettings,
            onSaveSettings = viewModel::saveBetaSettings
        )
        return
    }

    val savedArticleIds = remember(savedArticles) {
        savedArticles.flatMap { listOf(it.articleId, it.originalUrl) }.toSet()
    }
    val mergedFavoriteStations = remember(favoriteStationsCloud, favoriteStationsLocal, manualStations, manualRadioFavorites) {
        (manualStations.filter { it.stationUuid in manualRadioFavorites } +
            favoriteStationsCloud.map { it.toRadioStation() } + favoriteStationsLocal).distinctBy { it.stationUuid }
    }

    Scaffold(
        containerColor = QuickiesChromeBlack,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
        bottomBar = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(QuickiesChromeBlack)
            ) {
                AnimatedVisibility(
                    visible = playbackState.activeStation != null && selectedTab == BottomTab.RADIO
                ) {
                    playbackState.activeStation?.let { activeStation ->
                        RadioMiniPlayerBar(
                            station = activeStation,
                            playbackState = playbackState,
                            onTogglePlayPause = { RadioPlaybackController.togglePlayPause(context) },
                            onStop = { RadioPlaybackController.stop(context) }
                        )
                    }
                }

                // SLEEK, COMPACT ICON-ONLY TRUE AMOLED (#000000) BOTTOM NAVIGATION BAR
                QuickiesCompactIconBottomBar(
                    selectedTab = selectedTab,
                    radioPlaying = playbackState.playing,
                    onSelectTab = { viewModel.selectTab(it) }
                )
            }
        }
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(QuickiesChromeBlack)
                .padding(innerPadding)
                .statusBarsPadding()
        ) {
            when (selectedTab) {
                BottomTab.RADIO -> {
                    LaunchedEffect(Unit) { viewModel.openRadioDirectory() }
                    RadioScreen(
                        directoryState = radioDirectory,
                        dark = true,
                        playbackState = playbackState,
                        favoriteStations = mergedFavoriteStations,
                        recentStations = recentStations,
                        manualStations = manualStations,
                        onQueryChange = { viewModel.updateRadioQuery(it) },
                        onSelectCategory = viewModel::selectRadioCategory,
                        onSelectFavoritesOnly = { viewModel.toggleRadioFavoritesFilter(it) },
                        onChangeFilters = viewModel::setRadioFilters,
                        onRetryDirectory = { viewModel.reloadRadioStations() },
                        onPlayStation = { startStationWithNotificationCheck(it) },
                        onToggleFavorite = viewModel::toggleFavoriteStation,
                        onSaveStation = viewModel::saveManualStation,
                        onDeleteStation = viewModel::deleteManualStation,
                        onDismissPlaybackError = { RadioPlaybackController.clearError() }
                    )
                }
                BottomTab.NEWS -> tabState.SaveableStateProvider("news") {
                    NewsFeedScreen(
                        clustersByCategoryState = clustersByCategoryState,
                        topics = feedTopics,
                        selectedCategory = selectedCategory,
                        localRegionName = region?.label,
                        onChooseRegion = { pickingRegion = true },
                        darkCardTheme = darkCardTheme,
                        savedArticleIds = savedArticleIds,
                        offlineMode = offlineBanner,
                        adEnabled = appConfig.adsEnabled && adConsent,
                        adFrequency = appConfig.adFrequency.toInt(),
                        sponsoredCards = sponsoredCards,
                        customPrompt = customPrompt,
                        providers = appConfig.externalAiProviders,
                        masterPrompt = appConfig.masterPrompt,
                        hiddenArticles = hidden,
                        onSignal = viewModel::recordReadingSignal,
                        onSelectCategory = { viewModel.selectCategory(it) },
                        onRefreshFeed = { viewModel.refreshPublicLiveRss(userTriggered = true) },
                        onNearEnd = { viewModel.refreshPublicLiveRss(userTriggered = false) },
                        onToggleSave = { viewModel.toggleSave(it) },
                        onOpenDetails = { cluster, tab -> viewModel.openStoryDetails(cluster, tab) }
                    )
                }
                BottomTab.PROFILE -> {
                    ProfileScreen(
                        isAuthenticated = viewModel.isAuthenticated,
                        isAdmin = isAdmin,
                        darkCardTheme = darkCardTheme,
                        savedArticles = savedArticles,
                        customPrompt = customPrompt,
                        onSavePrompt = viewModel::saveCustomAiPrompt,
                        categoryOrder = categoryOrder,
                        hiddenCategories = hiddenCategories,
                        personalizationEnabled = personalizationEnabled,
                        onSetPersonalization = viewModel::setPersonalizationEnabled,
                        onClearCache = { viewModel.clearReadingCache(); context.imageLoader.diskCache?.clear(); context.imageLoader.memoryCache?.clear() },
                        onResetPersonalization = viewModel::resetPersonalization,
                        onToggleCategoryVisibility = viewModel::toggleFeedCategoryVisibility,
                        onMoveCategory = viewModel::moveFeedCategory,
                        onToggleCardTheme = { viewModel.toggleCardTheme() },
                        isRefreshingFeed = refreshingFeed,
                        onRefreshFeed = { viewModel.refreshPublicLiveRss() },
                        onSignIn = onRequestSignIn,
                        onSignOut = onSignOut,
                        onOpenAdmin = { viewModel.openAdminConsole() },
                        onRemoveSaved = { viewModel.toggleSave(it) },
                        onOpenDetails = { viewModel.openStoryDetailsForArticle(it) }
                    )
                }
            }
        }
    }

    // Story Coverage & Details Bottom Sheet (All Sources | Free Archive | ChatGPT)
    val activeCluster = detailCluster
    if (activeCluster != null) {
        val archiveMatches = remember(activeCluster, archiveFilter, clustersByCategoryState) {
            viewModel.searchArchive(activeCluster.leadArticle, archiveFilter)
        }
        StoryDetailsSheet(
            cluster = activeCluster,
            initialTab = detailInitialTab,
            customPrompt = customPrompt,
            providers = appConfig.externalAiProviders,
            masterPrompt = appConfig.masterPrompt,
            archiveFilter = archiveFilter,
            archiveMatches = archiveMatches,
            onDismiss = { viewModel.closeStoryDetails() },
            onUpdateArchiveFilter = { viewModel.updateArchiveFilter(it) }
        )
    }
}

@Composable
private fun RadioMiniPlayerBar(
    station: RadioStation,
    playbackState: RadioPlaybackState,
    onTogglePlayPause: () -> Unit,
    onStop: () -> Unit
) {
    Surface(
        color = QuickiesChromeSurface,
        shape = RoundedCornerShape(16.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .testTag("radio_mini_player")
    ) {
        Column {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(if (playbackState.playing) MapleCrimson else QuickiesChromeMuted)
                )
                Spacer(modifier = Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = when {
                            playbackState.buffering -> "Connecting…"
                            playbackState.playing -> "Now playing"
                            !playbackState.errorMessage.isNullOrBlank() -> "Stream unavailable"
                            else -> "Paused"
                        },
                        style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeMuted),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = station.name,
                        style = MaterialTheme.typography.labelLarge.copy(
                            color = QuickiesChromeOnPrimary,
                            fontWeight = FontWeight.SemiBold
                        ),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                IconButton(
                    onClick = onTogglePlayPause,
                    modifier = Modifier.testTag("mini_player_toggle")
                ) {
                    if (playbackState.buffering) {
                        CircularProgressIndicator(
                            color = MapleCrimson,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(18.dp)
                        )
                    } else {
                        Icon(
                            imageVector = if (playbackState.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                            contentDescription = if (playbackState.playing) "Pause radio" else "Resume radio",
                            tint = QuickiesChromeOnPrimary
                        )
                    }
                }
                IconButton(
                    onClick = onStop,
                    modifier = Modifier.testTag("mini_player_stop")
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Close,
                        contentDescription = "Stop radio",
                        tint = QuickiesChromeMuted
                    )
                }
            }
        }
    }
}


@Composable
private fun QuickiesCompactIconBottomBar(
    selectedTab: BottomTab,
    radioPlaying: Boolean,
    onSelectTab: (BottomTab) -> Unit
) {
    val resolver = LocalContext.current.contentResolver
    val reduceMotion = Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    val pulse = if (radioPlaying && !reduceMotion) {
        val transition = rememberInfiniteTransition(label = "Radio playback")
        transition.animateFloat(
            0f, 1f,
            infiniteRepeatable(tween(1_800, easing = FastOutSlowInEasing), RepeatMode.Reverse),
            label = "Radio pulse"
        )
    } else null

    Column(Modifier.fillMaxWidth().background(QuickiesChromeBlack).navigationBarsPadding()) {
        HorizontalDivider(color = QuickiesChromeBorder, thickness = 0.75.dp)
        Row(Modifier.fillMaxWidth().height(44.dp).selectableGroup()) {
            CompactIconNavItem(
                "Live Radio", selectedTab == BottomTab.RADIO, { onSelectTab(BottomTab.RADIO) },
                "bottom_tab_radio", Modifier.weight(1f)
            ) { tint ->
                Canvas(Modifier.size(25.dp)) {
                    val radius = size.minDimension / 2
                    val phase = pulse?.value ?: 0f
                    val color = if (radioPlaying) MapleCrimson else tint
                    val stroke = Stroke(1.4.dp.toPx())
                    val dotAlpha = if (pulse == null) 1f else .32f + .68f * phase
                    drawCircle(color.copy(alpha = dotAlpha), radius * (.19f + .04f * phase))
                    drawCircle(color.copy(alpha = .90f - .16f * phase), radius * (.47f + .05f * phase), style = stroke)
                    drawCircle(color.copy(alpha = .72f - .26f * phase), radius * (.78f + .09f * phase), style = stroke)
                }
            }
            CompactIconNavItem(
                "My Feed", selectedTab == BottomTab.NEWS, { onSelectTab(BottomTab.NEWS) },
                "bottom_tab_news", Modifier.weight(1f)
            ) { tint ->
                Canvas(Modifier.size(26.dp)) {
                    val w = size.width
                    val h = size.height
                    val house = Path().apply {
                        moveTo(w * .12f, h * .43f)
                        lineTo(w * .5f, h * .10f)
                        lineTo(w * .88f, h * .43f)
                        lineTo(w * .88f, h * .88f)
                        lineTo(w * .62f, h * .88f)
                        lineTo(w * .62f, h * .61f)
                        lineTo(w * .38f, h * .61f)
                        lineTo(w * .38f, h * .88f)
                        lineTo(w * .12f, h * .88f)
                        close()
                    }
                    if (selectedTab == BottomTab.NEWS) drawPath(house, tint)
                    else drawPath(house, tint, style = Stroke(1.6.dp.toPx()))
                }
            }
            CompactIconNavItem(
                "Profile", selectedTab == BottomTab.PROFILE, { onSelectTab(BottomTab.PROFILE) },
                "bottom_tab_profile", Modifier.weight(1f)
            ) { tint ->
                Canvas(Modifier.size(24.dp)) {
                    val line = 1.65.dp.toPx()
                    drawCircle(tint, size.width * .15f, Offset(size.width * .5f, size.height * .31f), style = Stroke(line))
                    val shoulders = Path().apply {
                        moveTo(size.width * .15f, size.height * .83f)
                        cubicTo(size.width * .16f, size.height * .54f, size.width * .84f, size.height * .54f,
                            size.width * .85f, size.height * .83f)
                    }
                    drawPath(shoulders, tint, style = Stroke(line, cap = StrokeCap.Round))
                }
            }
        }
    }
}

@Composable
private fun CompactIconNavItem(
    description: String,
    selected: Boolean,
    onClick: () -> Unit,
    testTag: String,
    modifier: Modifier,
    icon: @Composable (androidx.compose.ui.graphics.Color) -> Unit
) {
    Box(
        modifier = modifier.height(44.dp)
            .selectable(selected = selected, onClick = onClick, role = Role.Tab)
            .semantics { contentDescription = description }
            .testTag(testTag),
        contentAlignment = Alignment.Center
    ) {
        icon(if (selected) QuickiesChromeOnPrimary else QuickiesChromeMuted)
        if (selected) {
            Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 3.dp)
                .size(width = 15.dp, height = 2.dp).background(MapleCrimson, CircleShape))
        }
    }
}
