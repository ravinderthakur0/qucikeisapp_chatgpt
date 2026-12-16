package com.example.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.BookmarkRemove
import androidx.compose.material.icons.outlined.Bookmarks
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.DarkMode
import androidx.compose.material.icons.outlined.DragHandle
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.SendToMobile
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.BuildConfig
import com.example.data.radio.ONLINE_RADIOS_ATTRIBUTION_URL
import com.example.data.rss.StoryCluster
import com.example.model.Article
import com.example.model.SavedArticle
import com.example.model.toArticle
import com.example.ui.components.StoryReadingCard
import com.example.ui.components.openExternalUrl
import com.example.ui.theme.DarkReadingCardPalette
import com.example.ui.theme.LightReadingCardPalette
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeBorder
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import com.example.ui.theme.StatusError
import com.example.ui.theme.StatusLiveGreen
import androidx.compose.material3.OutlinedTextField
import com.example.util.RelativeTimeFormatter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.zip.ZipFile
import java.util.Locale

import androidx.compose.foundation.layout.heightIn
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.DeleteSweep
import androidx.compose.material.icons.outlined.FilterList
import androidx.compose.material.icons.outlined.LocationOn
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.RestartAlt
import androidx.compose.animation.animateContentSize
import androidx.compose.ui.text.font.FontFamily
import com.example.data.rss.FeedRefreshProgress
import com.example.data.ai.defaultResearchInstructions
import androidx.compose.material.icons.outlined.Settings
import com.example.model.NewsRegion
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material3.AlertDialog
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics

@Composable
private fun FeedCategoryEditor(
    order: List<String>,
    hidden: Set<String>,
    onToggle: (String) -> Unit,
    onMove: (String, Int) -> Unit,
    onRemoveRegion: (String) -> Unit
) {
    val move by rememberUpdatedState(onMove)
    Column {
        Text("Drag to reorder. Tap the eye to show or hide a category.", color = QuickiesChromeMuted,
            style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(bottom = 8.dp))
        Column(Modifier.fillMaxWidth().background(QuickiesChromeSurface, RoundedCornerShape(14.dp))) {
            order.forEachIndexed { index, category ->
                key(category) {
                    val visible = category !in hidden
                    val region = NewsRegion.fromTopic(category)
                    val label = region?.tabLabel ?: category
                    var dragging by remember { mutableStateOf(false) }
                    Row(
                        Modifier.fillMaxWidth().height(48.dp)
                            .background(if (dragging) MapleCrimson.copy(alpha = .22f) else Color.Transparent)
                            .padding(start = 4.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Box(
                            Modifier.size(48.dp).semantics {
                                customActions = buildList {
                                    if (index > 0) add(CustomAccessibilityAction("Move $category up") { move(category, -1); true })
                                    if (index < order.lastIndex) add(CustomAccessibilityAction("Move $category down") { move(category, 1); true })
                                }
                            }.pointerInput(category) {
                                var distance = 0f
                                val rowHeight = 48.dp.toPx()
                                detectDragGesturesAfterLongPress(
                                    onDragStart = { distance = 0f; dragging = true },
                                    onDragEnd = { dragging = false },
                                    onDragCancel = { dragging = false }
                                ) { change, delta ->
                                    change.consume()
                                    distance += delta.y
                                    while (kotlin.math.abs(distance) >= rowHeight) {
                                        val direction = if (distance > 0) 1 else -1
                                        move(category, direction)
                                        distance -= direction * rowHeight
                                    }
                                }
                            },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(Icons.Outlined.DragHandle, "Reorder $category", tint = QuickiesChromeMuted)
                        }
                        Text(label, Modifier.weight(1f), color = if (visible) QuickiesChromeOnPrimary else QuickiesChromeMuted)
                        IconButton(onClick = { onToggle(category) }) {
                            Icon(
                                if (visible) Icons.Outlined.Visibility else Icons.Outlined.VisibilityOff,
                                if (visible) "Hide $label" else "Show $label",
                                tint = if (visible) QuickiesChromeOnPrimary else QuickiesChromeMuted
                            )
                        }
                        if (region != null) TextButton({ onRemoveRegion(category) }) { Text("Remove") }
                    }
                    if (index < order.lastIndex) SettingsDivider()
                }
            }
        }
    }
}

private enum class ProfilePage(val title: String) {
    HOME("Profile"), SAVED("Saved Articles"), PREFERENCES("Preferences"),
    CATEGORIES("Feed categories"), PROMPTS("Research instructions"), DIAGNOSTICS("Developer Diagnostics"),
    ABOUT("About Quickies"), SOURCES("News sources"), LICENCES("Open-source licences")
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ProfileScreen(
    darkCardTheme: Boolean,
    savedArticles: List<SavedArticle>,
    customPrompt: String,
    masterPrompt: String,
    regionLabel: String?,
    onWeatherLocation: (() -> Unit)?,
    newsPublishers: () -> List<String>,
    openRefreshRequest: Int,
    onRefreshEntryOpened: () -> Unit,
    onSavePrompt: (String) -> Unit,
    categoryOrder: List<String>,
    hiddenCategories: Set<String>,
    onClearCache: () -> Unit,
    onResetPersonalization: () -> Unit,
    onToggleCategoryVisibility: (String) -> Unit,
    onMoveCategory: (String, Int) -> Unit,
    onAddNewsRegion: () -> Unit,
    onRemoveNewsRegion: (String) -> Unit,
    onToggleCardTheme: () -> Unit,
    feedRefresh: FeedRefreshProgress?,
    onRefreshFeed: () -> Unit,
    onChooseRegion: () -> Unit,
    onRemoveSaved: (Article) -> Unit,
    onOpenDetails: (Article) -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    var promptDraft by rememberSaveable(customPrompt) { mutableStateOf(customPrompt) }

    var selectedArticle by remember { mutableStateOf<Article?>(null) }

    var showDailyPreferences by remember { mutableStateOf(false) }
    if (showDailyPreferences) com.example.daily.DailySectionPreferences(darkCardTheme) { showDailyPreferences = false }
    var page by rememberSaveable(key = "profile_page_v3") { mutableStateOf(ProfilePage.HOME) }
    val listState = key(page) { rememberLazyListState() }
    var clearCacheConfirmation by rememberSaveable { mutableStateOf<Boolean?>(null) }
    val back = {
        page = when (page) {
            ProfilePage.CATEGORIES, ProfilePage.PROMPTS, ProfilePage.DIAGNOSTICS -> ProfilePage.PREFERENCES
            ProfilePage.SOURCES, ProfilePage.LICENCES -> ProfilePage.ABOUT
            else -> ProfilePage.HOME
        }
    }
    LaunchedEffect(openRefreshRequest) {
        if (openRefreshRequest > 0 && page == ProfilePage.HOME) {
            listState.scrollToItem(5)
            onRefreshEntryOpened()
        }
    }
    BackHandler(page != ProfilePage.HOME && selectedArticle == null, onBack = back)

    clearCacheConfirmation?.let { clearing ->
        AlertDialog(
            onDismissRequest = { clearCacheConfirmation = null },
            title = { Text(if (clearing) "Clear reading cache?" else "Reset personalization?") },
            text = { Text(if (clearing) "Downloaded feed articles and images will be cleared. Saved articles and settings are kept."
                else "Clear preferred categories and learned reading interests.") },
            confirmButton = {
                TextButton({
                    clearCacheConfirmation = null
                    if (clearing) onClearCache() else onResetPersonalization()
                }) { Text(if (clearing) "Clear cache" else "Reset") }
            },
            dismissButton = { TextButton({ clearCacheConfirmation = null }) { Text("Cancel") } }
        )
    }

    if (selectedArticle != null) {
        BackHandler { selectedArticle = null }
        val article = selectedArticle!!
        Column(
            modifier = modifier
                .fillMaxSize()
                .background(QuickiesChromeBlack)
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(QuickiesChromeBlack)
                    .padding(horizontal = 8.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(onClick = { selectedArticle = null }) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "Back to saved articles",
                        tint = QuickiesChromeOnPrimary
                    )
                }
                Text(
                    text = "Saved Story",
                    style = MaterialTheme.typography.titleMedium.copy(color = QuickiesChromeOnPrimary)
                )
            }
            StoryReadingCard(
                cluster = StoryCluster(
                    clusterId = article.id.ifBlank { article.canonicalHash },
                    leadArticle = article
                ),
                darkCard = darkCardTheme,
                isSaved = true,
                onToggleSave = {
                    onRemoveSaved(article)
                    selectedArticle = null
                },
                onOpenDetails = { onOpenDetails(article) },
                modifier = Modifier.weight(1f)
            )
        }
        return
    }

    val bookmarkCardPalette = if (darkCardTheme) DarkReadingCardPalette else LightReadingCardPalette
    val heading: @Composable () -> Unit = {
        Row(
            modifier = Modifier.fillMaxWidth().background(QuickiesChromeBlack),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (page != ProfilePage.HOME) IconButton(onClick = back) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to profile", tint = QuickiesChromeOnPrimary)
            }
            Text(page.title, color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.headlineSmall.copy(fontFamily = FontFamily.SansSerif, fontWeight = FontWeight.SemiBold))
        }
    }
    LazyColumn(
        state = listState,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = modifier.fillMaxSize().background(Color.Black).testTag("profile_screen_list")
    ) {
        if (page == ProfilePage.HOME) {
            item(key = "header") { heading() }
        } else {
            stickyHeader(key = "header") { heading() }
        }
        when (page) {
            ProfilePage.HOME -> {
                item {
                    Row(
                        Modifier.fillMaxWidth().background(QuickiesChromeSurface, RoundedCornerShape(16.dp)).padding(12.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(Icons.Outlined.Person, null, tint = QuickiesChromeMuted)
                        Text("Guest reader", color = QuickiesChromeOnPrimary)
                    }
                }
                item { ProfileEntry("Saved Articles", Icons.Outlined.Bookmarks, "${savedArticles.size} saved") { page = ProfilePage.SAVED } }
                item {
                    Row(
                        Modifier.fillMaxWidth().background(QuickiesChromeSurface, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(Icons.Outlined.DarkMode, null, tint = QuickiesChromeOnPrimary)
                        Text("Theme", Modifier.weight(1f), color = QuickiesChromeOnPrimary)
                        Switch(darkCardTheme, { onToggleCardTheme() }, modifier = Modifier.testTag("profile_theme_toggle"))
                    }
                }
                item { ProfileEntry("Preferences", Icons.Outlined.Settings) { page = ProfilePage.PREFERENCES } }
                item { RefreshFeedEntry(feedRefresh, onRefreshFeed) }
                item { ProfileEntry("About Quickies", Icons.Outlined.Info) { page = ProfilePage.ABOUT } }
            }
            ProfilePage.PREFERENCES -> {
                item {
                    SettingsGroup("News & feed") {
                        ProfileEntry("Local news region", Icons.Outlined.LocationOn, regionLabel ?: "Choose a region", radius = 0, onClick = onChooseRegion)
                        SettingsDivider()
                        ProfileEntry("Manage feed categories", Icons.Outlined.FilterList, radius = 0) { page = ProfilePage.CATEGORIES }
                    }
                }
                item {
                    SettingsGroup("Quickies Daily") {
                        ProfileEntry("Show or hide sections", Icons.Outlined.Tune, radius = 0) { showDailyPreferences = true }
                        if (onWeatherLocation != null) {
                            SettingsDivider()
                            ProfileEntry("Weather location", Icons.Outlined.LocationOn, radius = 0, onClick = onWeatherLocation)
                        }
                    }
                    SettingsGroup("AI research") {
                        ProfileEntry("Research instructions", Icons.Outlined.AutoAwesome, "ChatGPT, Perplexity & Grok", radius = 0) { page = ProfilePage.PROMPTS }
                    }
                }
                item {
                    SettingsGroup("Data & storage") {
                        ProfileEntry("Clear reading cache", Icons.Outlined.Storage, radius = 0) { clearCacheConfirmation = true }
                        SettingsDivider()
                        ProfileEntry("Reset personalization", Icons.Outlined.RestartAlt, radius = 0) { clearCacheConfirmation = false }
                    }
                }
                if (BuildConfig.DEBUG) item {
                    ProfileEntry("Developer diagnostics", Icons.Outlined.Tune) { page = ProfilePage.DIAGNOSTICS }
                }
                item {
                    val activity = context as? android.app.Activity
                    if (activity != null &&
                        com.google.android.ump.UserMessagingPlatform.getConsentInformation(activity).privacyOptionsRequirementStatus ==
                        com.google.android.ump.ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
                        TextButton({ com.example.ui.components.showAdPrivacyOptions(activity) }) { Text("Advertising privacy choices") }
                    }
                }
            }
            ProfilePage.DIAGNOSTICS -> item { if (BuildConfig.DEBUG) DeveloperDiagnostics(showHeading = false) }
            ProfilePage.CATEGORIES -> item {
                TextButton(onAddNewsRegion) { Text("Add Local News Region") }
                FeedCategoryEditor(categoryOrder, hiddenCategories, onToggleCategoryVisibility, onMoveCategory, onRemoveNewsRegion)
            }
            ProfilePage.PROMPTS -> {
                item {
                    val defaults = remember(masterPrompt, context) { defaultResearchInstructions(context, masterPrompt) }
                    var expanded by rememberSaveable { mutableStateOf(false) }
                    SettingsGroup("Default instructions") {
                        ProfileEntry("Managed by Quickies", Icons.Outlined.Lock, radius = 0) { expanded = !expanded }
                        if (expanded) androidx.compose.foundation.text.selection.SelectionContainer {
                            Text(defaults, Modifier.padding(14.dp), color = QuickiesChromeOnPrimary,
                                style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Your additional instructions", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.titleMedium)
                        Text("Quickies adds these to its default instructions and the story you select.", color = QuickiesChromeMuted,
                            style = MaterialTheme.typography.bodySmall)
                        OutlinedTextField(promptDraft, { promptDraft = it.take(1500) }, Modifier.fillMaxWidth(),
                            minLines = 4, label = { Text("Additional instructions") })
                        Button({ onSavePrompt(promptDraft.trim()) }, enabled = promptDraft.trim() != customPrompt) {
                            Text("Save instructions")
                        }
                    }
                }
            }
            ProfilePage.ABOUT -> {
                item {
                    Column(Modifier.fillMaxWidth().padding(vertical = 14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        val installed = remember(context) { context.packageManager.getPackageInfo(context.packageName, 0) }
                        Text("Quickies", color = MapleCrimson, style = MaterialTheme.typography.headlineMedium,
                            fontFamily = FontFamily.SansSerif, fontWeight = FontWeight.Bold)
                        Text("Version ${installed.versionName} (${BuildConfig.VERSION_CODE})", color = QuickiesChromeMuted)
                    }
                }
                item {
                    SettingsGroup {
                        ProfileEntry("News sources", Icons.Outlined.Info, radius = 0) { page = ProfilePage.SOURCES }
                        SettingsDivider()
                        ProfileEntry("Radio providers", Icons.Outlined.Info, "Radio data provided by Online Radios", radius = 0) {
                            openExternalUrl(context, ONLINE_RADIOS_ATTRIBUTION_URL)
                        }
                        SettingsDivider()
                        ProfileEntry("Open-source licences", Icons.Outlined.Info, radius = 0) { page = ProfilePage.LICENCES }
                    }
                }
            }
            ProfilePage.SOURCES -> {
                item { Text("Quickies aggregates news from third-party publishers. Each story links to its original article.",
                    color = QuickiesChromeMuted) }
                items(newsPublishers()) { publisher ->
                    Text(publisher, Modifier.fillMaxWidth().padding(vertical = 7.dp), color = QuickiesChromeOnPrimary)
                    SettingsDivider()
                }
            }
            ProfilePage.LICENCES -> item { PackagedLicences() }
            ProfilePage.SAVED -> Unit
        }
        if (page == ProfilePage.SAVED) {
            if (savedArticles.isEmpty()) {
                item(key = "bookmarks_empty") {
                    Surface(
                        color = QuickiesChromeBlack,
                        shape = RoundedCornerShape(16.dp),
                        border = BorderStroke(1.dp, QuickiesChromeBorder),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(24.dp),
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            Icon(
                                imageVector = Icons.Outlined.Bookmarks,
                                contentDescription = null,
                                tint = QuickiesChromeMuted,
                                modifier = Modifier.size(34.dp)
                            )
                            Spacer(modifier = Modifier.height(10.dp))
                            Text(
                                text = "No saved bookmarks yet",
                                style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary)
                            )
                            Spacer(modifier = Modifier.height(4.dp))
                            Text(
                                text = "Tap the bookmark icon on any story card to keep it here for offline reading.",
                                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                            )
                        }
                    }
                }
            } else {
                items(savedArticles, key = { it.articleId }) { item ->
                    val article = item.toArticle()
                    Surface(
                        color = bookmarkCardPalette.surface,
                        shape = RoundedCornerShape(14.dp),
                        border = if (darkCardTheme) BorderStroke(1.dp, QuickiesChromeBorder) else null,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { selectedArticle = article }
                            .testTag("saved_bookmark_card_${item.articleId}")
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 13.dp),
                            verticalAlignment = Alignment.Top
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = "${item.category.uppercase()}  ·  ${RelativeTimeFormatter.formatRelative(item.publishedAtMs)}",
                                    style = MaterialTheme.typography.labelSmall.copy(
                                        color = MapleCrimson,
                                        fontWeight = FontWeight.Bold
                                    )
                                )
                                Spacer(modifier = Modifier.height(4.dp))
                                Text(
                                    text = item.headline,
                                    style = MaterialTheme.typography.titleMedium.copy(
                                        color = bookmarkCardPalette.headline,
                                        fontWeight = FontWeight.Bold
                                    ),
                                    maxLines = 3,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Spacer(modifier = Modifier.height(4.dp))
                                Text(
                                    text = item.publisher,
                                    style = MaterialTheme.typography.bodySmall.copy(color = bookmarkCardPalette.meta),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            Spacer(modifier = Modifier.width(6.dp))
                            IconButton(
                                onClick = { onRemoveSaved(article) },
                                modifier = Modifier.testTag("remove_saved_${item.articleId}")
                            ) {
                                Icon(
                                    imageVector = Icons.Outlined.BookmarkRemove,
                                    contentDescription = "Remove saved bookmark",
                                    tint = bookmarkCardPalette.meta
                                )
                            }
                        }
                    }
                }
            }

        }

    }
}

@Composable
private fun ProfileEntry(
    title: String,
    icon: ImageVector,
    subtitle: String? = null,
    modifier: Modifier = Modifier,
    radius: Int = 14,
    onClick: () -> Unit
) {
    Row(
        modifier.fillMaxWidth().heightIn(min = 54.dp).clip(RoundedCornerShape(radius.dp))
            .background(QuickiesChromeSurface).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(icon, null, tint = QuickiesChromeOnPrimary)
        Column(Modifier.weight(1f)) {
            Text(title, color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.titleSmall)
            subtitle?.let { Text(it, color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall) }
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = QuickiesChromeMuted)
    }
}


@Composable
private fun SettingsGroup(title: String? = null, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        title?.let {
            Text(it.uppercase(Locale.ROOT), color = QuickiesChromeMuted, style = MaterialTheme.typography.labelMedium)
        }
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(QuickiesChromeSurface)) {
            content()
        }
    }
}

@Composable
private fun SettingsDivider() {
    HorizontalDivider(Modifier.padding(horizontal = 14.dp), color = QuickiesChromeBorder)
}

@Composable
private fun RefreshFeedEntry(progress: FeedRefreshProgress?, onRefresh: () -> Unit) {
    val running = progress?.running == true
    val succeeded = progress != null && !running && progress.total > progress.failed
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(QuickiesChromeSurface)
            .clickable(enabled = !running, role = Role.Button, onClick = onRefresh)
            .testTag("profile_refresh_feed").animateContentSize().padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(if (succeeded) Icons.Outlined.Check else Icons.Outlined.Refresh, null,
                tint = if (succeeded) StatusLiveGreen else MapleCrimson)
            Column(Modifier.weight(1f)) {
                Text(if (running) "Refreshing feed…" else "Refresh feed", color = QuickiesChromeOnPrimary,
                    style = MaterialTheme.typography.titleSmall)
                val status = when {
                    progress == null -> "Check for new stories"
                    running && progress.total == 0 -> "Preparing feeds"
                    running -> "${progress.newArticles} new articles found"
                    progress.failed > 0 && !succeeded -> "Refresh unavailable · cached stories kept"
                    progress.total == 0 -> "No feeds available"
                    progress.newArticles == 0 -> "You’re up to date"
                    else -> "${progress.newArticles} new articles found"
                }
                Text(status, color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall)
            }
            if (progress != null && (running || succeeded)) {
                Text("${if (progress.total == 0) 0 else progress.completed * 100 / progress.total}%",
                    color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.labelLarge)
            }
        }
        if (running || succeeded) {
            LinearProgressIndicator(progress = { progress.fraction }, modifier = Modifier.fillMaxWidth(),
                color = MapleCrimson, trackColor = QuickiesChromeBorder)
        }
        if (succeeded && progress.failed > 0) {
            Text("${progress.failed} feeds unavailable", color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun PackagedLicences() {
    val apk = LocalContext.current.applicationInfo.sourceDir
    var notices by remember(apk) { mutableStateOf<List<Pair<String, String>>?>(null) }
    var expanded by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(apk) {
        notices = withContext(Dispatchers.IO) {
            runCatching {
                ZipFile(apk).use { archive ->
                    archive.entries().asSequence().filter { entry ->
                        !entry.isDirectory && entry.size in 1L..128_000L &&
                            (entry.name.startsWith("META-INF/") || entry.name.startsWith("okhttp3/")) &&
                            entry.name.substringAfterLast('/').let {
                                it.startsWith("LICENSE", ignoreCase = true) || it.startsWith("NOTICE", ignoreCase = true)
                            }
                    }.map { entry ->
                        entry.name.removePrefix("META-INF/") to archive.getInputStream(entry).bufferedReader().use { it.readText() }
                    }.sortedBy { it.first }.toList()
                }
            }.getOrDefault(emptyList())
        }
    }
    val context = LocalContext.current
    SettingsGroup("Quickies Daily sources") {
        ProfileEntry("Weather · Environment and Climate Change Canada", Icons.Outlined.Info, radius = 0) {
            com.example.ui.components.openExternalUrl(context, "https://eccc-msc.github.io/open-data/licence/readme_en/")
        }
        SettingsDivider()
        ProfileEntry("U.S. weather · National Weather Service", Icons.Outlined.Info, radius = 0) {
            com.example.ui.components.openExternalUrl(context, "https://www.weather.gov/documentation/services-web-api")
        }
        SettingsDivider()
        ProfileEntry("U.S. sunrise and sunset · U.S. Naval Observatory", Icons.Outlined.Info, radius = 0) {
            com.example.ui.components.openExternalUrl(context, "https://aa.usno.navy.mil/data/api")
        }
    }
    val entries = notices
    when {
        entries == null -> LinearProgressIndicator(Modifier.fillMaxWidth())
        entries.isEmpty() -> Text("No third-party notices were packaged with this build.", color = QuickiesChromeMuted)
        else -> SettingsGroup {
            entries.forEach { (name, text) ->
                ProfileEntry(name, Icons.Outlined.Info, radius = 0) { expanded = if (expanded == name) null else name }
                if (expanded == name) androidx.compose.foundation.text.selection.SelectionContainer {
                    Text(text, Modifier.padding(14.dp), color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.bodySmall)
                }
                SettingsDivider()
            }
        }
    }
}
