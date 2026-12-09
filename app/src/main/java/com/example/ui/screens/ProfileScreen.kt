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
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.AdminPanelSettings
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
import androidx.compose.runtime.rememberCoroutineScope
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
import com.example.util.ApkPushHelper
import com.example.util.RelativeTimeFormatter
import com.google.firebase.Firebase
import com.google.firebase.auth.auth
import kotlinx.coroutines.launch
import java.util.Locale

import androidx.compose.foundation.layout.heightIn
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material3.AlertDialog
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import com.example.ui.components.AnimatedAiBorder

@Composable
private fun FeedCategoryEditor(
    order: List<String>,
    hidden: Set<String>,
    onToggle: (String) -> Unit,
    onMove: (String, Int) -> Unit
) {
    val move by rememberUpdatedState(onMove)
    Column {
        Text("Feed categories", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.titleMedium)
        Text("Drag to reorder. Tap the eye to show or hide a category.", color = QuickiesChromeMuted,
            style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(bottom = 8.dp))
        Column(Modifier.fillMaxWidth().background(QuickiesChromeSurface, RoundedCornerShape(14.dp))) {
            order.forEachIndexed { index, category ->
                key(category) {
                    val visible = category !in hidden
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
                        Text(category, Modifier.weight(1f), color = if (visible) QuickiesChromeOnPrimary else QuickiesChromeMuted)
                        IconButton(onClick = { onToggle(category) }) {
                            Icon(
                                if (visible) Icons.Outlined.Visibility else Icons.Outlined.VisibilityOff,
                                if (visible) "Hide $category" else "Show $category",
                                tint = if (visible) QuickiesChromeOnPrimary else QuickiesChromeMuted
                            )
                        }
                    }
                }
            }
        }
    }
}

private enum class ProfilePage(val title: String) {
    HOME("Profile"), INTELLIGENCE("Quickies Intelligence"), SAVED("Saved Articles"),
    PREFERENCES("Preferences"), ABOUT("About Quickies")
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ProfileScreen(
    isAuthenticated: Boolean,
    isAdmin: Boolean,
    darkCardTheme: Boolean,
    savedArticles: List<SavedArticle>,
    customPrompt: String,
    confirmedAiAnalyses: Int,
    onRefreshAiUsage: () -> Unit,
    categoryOrder: List<String>,
    hiddenCategories: Set<String>,
    personalizationEnabled: Boolean,
    onSetPersonalization: (Boolean) -> Unit,
    onSavePrompt: (String) -> Unit,
    onClearCache: () -> Unit,
    onResetPersonalization: () -> Unit,
    onToggleCategoryVisibility: (String) -> Unit,
    onMoveCategory: (String, Int) -> Unit,
    onToggleCardTheme: () -> Unit,
    isRefreshingFeed: Boolean,
    onRefreshFeed: () -> Unit,
    onSignIn: () -> Unit,
    onSignOut: () -> Unit,
    onOpenAdmin: () -> Unit,
    onRemoveSaved: (Article) -> Unit,
    onOpenDetails: (Article) -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val firebaseUser = remember(isAuthenticated) { if (isAuthenticated) runCatching { Firebase.auth.currentUser }.getOrNull() else null }

    var selectedArticle by remember { mutableStateOf<Article?>(null) }
    var versionTapCount by rememberSaveable { mutableIntStateOf(0) }
    var apkPushUnlocked by rememberSaveable { mutableStateOf(false) }
    var isUploadingApk by remember { mutableStateOf(false) }
    var apkUploadedBytes by remember { mutableLongStateOf(0L) }
    var apkTotalBytes by remember { mutableLongStateOf(0L) }
    var apkStatusText by remember { mutableStateOf("") }
    var apkStatusCopied by remember { mutableStateOf(false) }

    var page by rememberSaveable(key = "profile_page_v2") { mutableStateOf(ProfilePage.HOME) }
    val listState = key(page) { rememberLazyListState() }
    var clearCacheConfirmation by rememberSaveable { mutableStateOf<Boolean?>(null) }
    val back = { page = ProfilePage.HOME }
    BackHandler(page != ProfilePage.HOME && selectedArticle == null, onBack = back)

    clearCacheConfirmation?.let { clearing ->
        AlertDialog(
            onDismissRequest = { clearCacheConfirmation = null },
            title = { Text(if (clearing) "Clear reading cache?" else "Reset personalization?") },
            text = { Text(if (clearing) "Downloaded feed articles, images and cached analysis will be cleared. Saved articles and settings are kept."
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
            Text(page.title, color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.headlineSmall)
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
                        Column(Modifier.weight(1f)) {
                            Text(if (isAuthenticated) firebaseUser?.displayName ?: "Quickies reader" else "Guest reader",
                                color = QuickiesChromeOnPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            firebaseUser?.email?.let {
                                Text(it, color = QuickiesChromeMuted, style = MaterialTheme.typography.labelSmall,
                                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                        TextButton(if (isAuthenticated) onSignOut else onSignIn,
                            modifier = Modifier.testTag(if (isAuthenticated) "profile_sign_out_button" else "profile_sign_in_button")) {
                            Text(if (isAuthenticated) "Sign out" else "Sign in with Google", color = QuickiesChromeOnPrimary)
                        }
                    }
                }
                item {
                    AnimatedAiBorder(Modifier.fillMaxWidth().height(80.dp), radius = 18.dp) {
                        ProfileEntry("Quickies Intelligence", Icons.Outlined.AutoAwesome, "Free during beta",
                            Modifier.fillMaxSize(), 18) { page = ProfilePage.INTELLIGENCE }
                    }
                }
                item { ProfileEntry("Saved Articles", Icons.Outlined.Bookmarks, "${savedArticles.size} saved") { page = ProfilePage.SAVED } }
                item {
                    Row(
                        Modifier.fillMaxWidth().background(QuickiesChromeSurface, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(Icons.Outlined.DarkMode, null, tint = QuickiesChromeOnPrimary)
                        Text("Dark reading cards", Modifier.weight(1f), color = QuickiesChromeOnPrimary)
                        Switch(darkCardTheme, { onToggleCardTheme() }, modifier = Modifier.testTag("profile_theme_toggle"))
                    }
                }
                item { ProfileEntry("Preferences", Icons.Outlined.Settings) { page = ProfilePage.PREFERENCES } }
                item {
                    TextButton(onClick = onRefreshFeed, enabled = !isRefreshingFeed,
                        modifier = Modifier.fillMaxWidth()) {
                        Icon(Icons.Outlined.Refresh, null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(if (isRefreshingFeed) "Refreshing live feeds…" else "Refresh live feeds")
                    }
                }
                item { ProfileEntry("About Quickies", Icons.Outlined.Info) { page = ProfilePage.ABOUT } }
                if (isAuthenticated && isAdmin) item {
                    ProfileEntry("Admin", Icons.Outlined.AdminPanelSettings,
                        modifier = Modifier.testTag("open_admin_button"), onClick = onOpenAdmin)
                }
            }
            ProfilePage.INTELLIGENCE -> item {
                LaunchedEffect(Unit) { onRefreshAiUsage() }
                var draft by rememberSaveable(customPrompt) { mutableStateOf(customPrompt) }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("Free during beta", color = QuickiesChromeOnPrimary)
                    Text("$confirmedAiAnalyses new analyses confirmed on this device today (UTC)",
                        color = QuickiesChromeOnPrimary)
                    Text("Account-wide remaining quota is unavailable on this screen. The server enforces beta limits.",
                        color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall)
                    OutlinedTextField(draft, { draft = it.take(1500) }, label = { Text("Custom AI instructions") },
                        modifier = Modifier.fillMaxWidth(), minLines = 3, maxLines = 8, supportingText = { Text("${draft.length}/1500") })
                    Row {
                        Button({ onSavePrompt(draft) }, enabled = draft.trim() != customPrompt) { Text("Save") }
                        TextButton({ draft = ""; onSavePrompt("") }) { Text("Reset to Default") }
                    }
                }
            }
            ProfilePage.PREFERENCES -> {
                item {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("Personalize My Feed", Modifier.weight(1f), color = QuickiesChromeOnPrimary)
                        Switch(personalizationEnabled, onSetPersonalization)
                    }
                }
                item {
                    FeedCategoryEditor(categoryOrder, hiddenCategories, onToggleCategoryVisibility, onMoveCategory)
                }
                item { ProfileEntry("Clear reading cache", Icons.Outlined.Storage) { clearCacheConfirmation = true } }
                item { TextButton({ clearCacheConfirmation = false }) { Text("Reset personalization") } }
                item {
                    val activity = context as? android.app.Activity
                    if (activity != null && BuildConfig.DEBUG &&
                        com.google.android.ump.UserMessagingPlatform.getConsentInformation(activity).privacyOptionsRequirementStatus ==
                        com.google.android.ump.ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
                        TextButton({ com.example.ui.components.showAdPrivacyOptions(activity) }) { Text("Advertising privacy choices") }
                    }
                }
            }
            ProfilePage.SAVED -> Unit
            ProfilePage.ABOUT -> Unit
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

        if (page == ProfilePage.ABOUT) {
            item(key = "radio_attribution") {
                TextButton({ openExternalUrl(context, ONLINE_RADIOS_ATTRIBUTION_URL) }) {
                    Text("Radio data by Online Radios", color = QuickiesChromeOnPrimary)
                }
            }
            // 4. App Version Footer + Hidden APK Push to Phone (revealed after 5 taps)
            item(key = "version_footer") {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 12.dp, bottom = 18.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    AnimatedVisibility(visible = apkPushUnlocked) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 12.dp)
                        ) {
                            Button(
                                onClick = {
                                    if (!isUploadingApk) {
                                        scope.launch {
                                            isUploadingApk = true
                                            apkUploadedBytes = 0L
                                            apkTotalBytes = 0L
                                            apkStatusCopied = false
                                            apkStatusText = "Starting APK push..."
                                            try {
                                                ApkPushHelper.pushInstalledApkToTelegram(
                                                    context = context,
                                                    onProgress = { uploaded, total ->
                                                        scope.launch {
                                                            apkUploadedBytes = uploaded
                                                            apkTotalBytes = total
                                                        }
                                                    },
                                                    onStatus = { status ->
                                                        apkStatusText = status
                                                    }
                                                )
                                            } finally {
                                                isUploadingApk = false
                                            }
                                        }
                                    }
                                },
                                enabled = !isUploadingApk,
                                colors = ButtonDefaults.buttonColors(containerColor = MapleCrimson),
                                shape = RoundedCornerShape(12.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(48.dp)
                                    .testTag("send_apk_button")
                            ) {
                                if (isUploadingApk) {
                                    CircularProgressIndicator(
                                        color = Color.White,
                                        strokeWidth = 2.dp,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Spacer(modifier = Modifier.width(8.dp))
                                    Text("Uploading APK…", color = Color.White, fontWeight = FontWeight.Bold)
                                } else {
                                    Icon(
                                        imageVector = Icons.Outlined.SendToMobile,
                                        contentDescription = "Send APK to Phone",
                                        tint = Color.White,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Spacer(modifier = Modifier.width(8.dp))
                                    Text("Send APK to Phone", color = Color.White, fontWeight = FontWeight.Bold)
                                }
                            }

                            if (isUploadingApk || apkStatusText.isNotBlank()) {
                                val isSuccess = apkStatusText.startsWith("SUCCESS:", ignoreCase = true)
                                val isError = apkStatusText.startsWith("ERROR:", ignoreCase = true)
                                val progressFraction = if (apkTotalBytes > 0L) {
                                    (apkUploadedBytes.toFloat() / apkTotalBytes.toFloat()).coerceIn(0f, 1f)
                                } else {
                                    0f
                                }
                                val progressPercent = (progressFraction * 100f).toInt()
                                val uploadedMb = apkUploadedBytes / (1024.0 * 1024.0)
                                val totalMb = apkTotalBytes / (1024.0 * 1024.0)
                                val statusColor = when {
                                    isSuccess -> StatusLiveGreen
                                    isError -> StatusError
                                    else -> QuickiesChromeOnPrimary
                                }
                                val borderColor = when {
                                    isSuccess -> StatusLiveGreen.copy(alpha = 0.6f)
                                    isError -> StatusError.copy(alpha = 0.6f)
                                    else -> QuickiesChromeBorder
                                }

                                Spacer(modifier = Modifier.height(10.dp))

                                Surface(
                                    color = QuickiesChromeSurface,
                                    shape = RoundedCornerShape(12.dp),
                                    border = BorderStroke(1.dp, borderColor),
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .testTag("apk_upload_status_box")
                                ) {
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(12.dp)
                                    ) {
                                        if (isUploadingApk || apkTotalBytes > 0L) {
                                            Row(
                                                modifier = Modifier.fillMaxWidth(),
                                                horizontalArrangement = Arrangement.SpaceBetween,
                                                verticalAlignment = Alignment.CenterVertically
                                            ) {
                                                Text(
                                                    text = if (apkTotalBytes > 0L) {
                                                        String.format(
                                                            Locale.US,
                                                            "%.1f / %.1f MB",
                                                            uploadedMb,
                                                            totalMb
                                                        )
                                                    } else {
                                                        "Preparing..."
                                                    },
                                                    style = MaterialTheme.typography.labelSmall.copy(
                                                        color = QuickiesChromeMuted,
                                                        fontWeight = FontWeight.Medium
                                                    )
                                                )
                                                Text(
                                                    text = "$progressPercent%",
                                                    style = MaterialTheme.typography.labelSmall.copy(
                                                        color = QuickiesChromeOnPrimary,
                                                        fontWeight = FontWeight.Bold
                                                    )
                                                )
                                            }
                                            Spacer(modifier = Modifier.height(6.dp))
                                            if (isUploadingApk && apkTotalBytes <= 0L) {
                                                LinearProgressIndicator(
                                                    color = MapleCrimson,
                                                    trackColor = QuickiesChromeBorder,
                                                    modifier = Modifier
                                                        .fillMaxWidth()
                                                        .height(6.dp)
                                                        .clip(RoundedCornerShape(4.dp))
                                                )
                                            } else {
                                                LinearProgressIndicator(
                                                    progress = { progressFraction },
                                                    color = if (isSuccess) StatusLiveGreen else MapleCrimson,
                                                    trackColor = QuickiesChromeBorder,
                                                    modifier = Modifier
                                                        .fillMaxWidth()
                                                        .height(6.dp)
                                                        .clip(RoundedCornerShape(4.dp))
                                                )
                                            }
                                            Spacer(modifier = Modifier.height(8.dp))
                                        }

                                        Text(
                                            text = apkStatusText,
                                            style = MaterialTheme.typography.bodySmall.copy(
                                                color = statusColor,
                                                fontWeight = if (isSuccess || isError) FontWeight.SemiBold else FontWeight.Normal
                                            ),
                                            modifier = Modifier.testTag("apk_upload_status_text")
                                        )

                                        Spacer(modifier = Modifier.height(6.dp))

                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.End
                                        ) {
                                            TextButton(
                                                onClick = {
                                                    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                                    val payload = buildString {
                                                        if (apkTotalBytes > 0L) {
                                                            append(
                                                                String.format(
                                                                    Locale.US,
                                                                    "Progress: %d%% (%.1f / %.1f MB)\n",
                                                                    progressPercent,
                                                                    uploadedMb,
                                                                    totalMb
                                                                )
                                                            )
                                                        }
                                                        append(apkStatusText)
                                                    }
                                                    clipboard.setPrimaryClip(
                                                        ClipData.newPlainText("Quickies APK Upload Status", payload)
                                                    )
                                                    apkStatusCopied = true
                                                },
                                                modifier = Modifier.testTag("copy_apk_status_button")
                                            ) {
                                                Icon(
                                                    imageVector = Icons.Outlined.ContentCopy,
                                                    contentDescription = "Copy status",
                                                    tint = QuickiesChromeOnPrimary,
                                                    modifier = Modifier.size(16.dp)
                                                )
                                                Spacer(modifier = Modifier.width(6.dp))
                                                Text(
                                                    text = if (apkStatusCopied) "Copied" else "Copy Status",
                                                    style = MaterialTheme.typography.labelMedium.copy(
                                                        color = QuickiesChromeOnPrimary,
                                                        fontWeight = FontWeight.SemiBold
                                                    )
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Box(
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .clip(RoundedCornerShape(10.dp))
                            .clickable {
                                if (!apkPushUnlocked) {
                                    versionTapCount += 1
                                    if (versionTapCount >= 5) {
                                        apkPushUnlocked = true
                                    }
                                }
                            }
                            .testTag("app_version_footer")
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "Quickies v${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                            style = MaterialTheme.typography.labelMedium.copy(
                                color = QuickiesChromeMuted
                            )
                        )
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
