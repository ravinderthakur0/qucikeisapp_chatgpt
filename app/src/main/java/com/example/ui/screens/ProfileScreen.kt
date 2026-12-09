package com.example.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Login
import androidx.compose.material.icons.automirrored.outlined.Logout
import androidx.compose.material.icons.outlined.AdminPanelSettings
import androidx.compose.material.icons.outlined.BookmarkRemove
import androidx.compose.material.icons.outlined.Bookmarks
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.DarkMode
import androidx.compose.material.icons.outlined.LightMode
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Refresh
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
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.BuildConfig
import com.example.data.rss.StoryCluster
import com.example.model.Article
import com.example.model.RadioStation
import com.example.model.SavedArticle
import com.example.model.toArticle
import com.example.ui.components.StoryReadingCard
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

@Composable
fun ProfileScreen(
    isAuthenticated: Boolean,
    isAdmin: Boolean,
    darkCardTheme: Boolean,
    isRefreshingFeed: Boolean,
    savedArticles: List<SavedArticle>,
    radioFavorites: List<RadioStation>,
    onOpenRadioFavorites: () -> Unit,
    customPrompt: String,
    onSavePrompt: (String) -> Unit,
    onClearCache: () -> Unit,
    onResetPersonalization: () -> Unit,
    onFavoriteCategory: (String) -> Unit,
    onToggleCardTheme: () -> Unit,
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
    val firebaseUser = remember(isAuthenticated) { if (isAuthenticated) Firebase.auth.currentUser else null }

    var selectedArticle by remember { mutableStateOf<Article?>(null) }
    var versionTapCount by rememberSaveable { mutableIntStateOf(0) }
    var apkPushUnlocked by rememberSaveable { mutableStateOf(false) }
    var isUploadingApk by remember { mutableStateOf(false) }
    var apkUploadedBytes by remember { mutableLongStateOf(0L) }
    var apkTotalBytes by remember { mutableLongStateOf(0L) }
    var apkStatusText by remember { mutableStateOf("") }
    var apkStatusCopied by remember { mutableStateOf(false) }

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
                        contentDescription = "Back to Profile and Bookmarks",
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

    LazyColumn(
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = modifier
            .fillMaxSize()
            .background(QuickiesChromeBlack)
            .testTag("profile_screen_list")
    ) {
        // Screen title
        item(key = "header") {
            Text(
                text = "Profile & Bookmarks",
                style = MaterialTheme.typography.headlineMedium.copy(color = QuickiesChromeOnPrimary)
            )
        }

        // 1. Google Sign-In / Sign-Out Account Card
        item(key = "account_card") {
            Surface(
                color = QuickiesChromeBlack,
                shape = RoundedCornerShape(16.dp),
                border = BorderStroke(1.dp, QuickiesChromeBorder),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            modifier = Modifier
                                .size(46.dp)
                                .clip(CircleShape)
                                .background(if (isAuthenticated) MapleCrimson else QuickiesChromeSurface)
                                .border(1.dp, QuickiesChromeBorder, CircleShape),
                            contentAlignment = Alignment.Center
                        ) {
                            if (isAuthenticated) {
                                val initials = (firebaseUser?.displayName ?: firebaseUser?.email ?: "Q")
                                    .trim()
                                    .take(1)
                                    .uppercase()
                                Text(
                                    text = initials,
                                    style = MaterialTheme.typography.titleMedium.copy(
                                        color = Color.White,
                                        fontWeight = FontWeight.Bold
                                    )
                                )
                            } else {
                                Icon(
                                    imageVector = Icons.Outlined.Person,
                                    contentDescription = "Guest reader",
                                    tint = QuickiesChromeMuted,
                                    modifier = Modifier.size(24.dp)
                                )
                            }
                        }

                        Spacer(modifier = Modifier.width(12.dp))

                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = if (isAuthenticated) {
                                    firebaseUser?.displayName?.takeIf { it.isNotBlank() } ?: "Quickies Reader"
                                } else {
                                    "Guest Reader"
                                },
                                style = MaterialTheme.typography.titleMedium.copy(
                                    color = QuickiesChromeOnPrimary,
                                    fontWeight = FontWeight.Bold
                                ),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Spacer(modifier = Modifier.height(2.dp))
                            Text(
                                text = if (isAuthenticated) {
                                    firebaseUser?.email ?: "Signed in with Google"
                                } else {
                                    "Optional Google account · Bookmarks stay on this device"
                                },
                                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }

                    Spacer(modifier = Modifier.height(14.dp))

                    if (isAuthenticated) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            if (isAdmin) {
                                Button(
                                    onClick = onOpenAdmin,
                                    colors = ButtonDefaults.buttonColors(containerColor = MapleCrimson),
                                    shape = RoundedCornerShape(12.dp),
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(46.dp)
                                        .testTag("open_admin_button")
                                ) {
                                    Icon(
                                        imageVector = Icons.Outlined.AdminPanelSettings,
                                        contentDescription = null,
                                        tint = Color.White,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Spacer(modifier = Modifier.width(6.dp))
                                    Text("Admin", color = Color.White, fontWeight = FontWeight.Bold)
                                }
                            }
                            OutlinedButton(
                                onClick = onSignOut,
                                border = BorderStroke(1.dp, QuickiesChromeBorder),
                                shape = RoundedCornerShape(12.dp),
                                modifier = Modifier
                                    .weight(1f)
                                    .height(46.dp)
                                    .testTag("profile_sign_out_button")
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Outlined.Logout,
                                    contentDescription = null,
                                    tint = QuickiesChromeOnPrimary,
                                    modifier = Modifier.size(18.dp)
                                )
                                Spacer(modifier = Modifier.width(6.dp))
                                Text("Sign Out", color = QuickiesChromeOnPrimary, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    } else {
                        Button(
                            onClick = onSignIn,
                            colors = ButtonDefaults.buttonColors(containerColor = MapleCrimson),
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .testTag("profile_sign_in_button")
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Outlined.Login,
                                contentDescription = null,
                                tint = Color.White,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Text("Sign in with Google", color = Color.White, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
        }

        // 2. Appearance (Light / True Jet-Black #000000) & Live Feed Refresh Card
        item(key = "theme_card") {
            Surface(
                color = QuickiesChromeBlack,
                shape = RoundedCornerShape(16.dp),
                border = BorderStroke(1.dp, QuickiesChromeBorder),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(onClick = onToggleCardTheme)
                            .padding(horizontal = 16.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = if (darkCardTheme) Icons.Outlined.DarkMode else Icons.Outlined.LightMode,
                            contentDescription = "Reading theme mode",
                            tint = if (darkCardTheme) MapleCrimson else QuickiesChromeOnPrimary,
                            modifier = Modifier.size(22.dp)
                        )
                        Spacer(modifier = Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "Reading Theme",
                                style = MaterialTheme.typography.titleSmall.copy(
                                    color = QuickiesChromeOnPrimary,
                                    fontWeight = FontWeight.SemiBold
                                )
                            )
                            Text(
                                text = if (darkCardTheme) "True AMOLED Jet-Black (#000000)" else "Light Paper Cards (#FFFFFF)",
                                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                            )
                        }
                        Switch(
                            checked = darkCardTheme,
                            onCheckedChange = { onToggleCardTheme() },
                            colors = SwitchDefaults.colors(
                                checkedThumbColor = Color.White,
                                checkedTrackColor = MapleCrimson,
                                uncheckedThumbColor = QuickiesChromeOnPrimary,
                                uncheckedTrackColor = QuickiesChromeSurface,
                                uncheckedBorderColor = QuickiesChromeBorder
                            ),
                            modifier = Modifier.testTag("profile_theme_toggle")
                        )
                    }

                    HorizontalDivider(color = QuickiesChromeBorder)

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .minimumInteractiveComponentSize()
                            .clickable(enabled = !isRefreshingFeed, onClick = onRefreshFeed)
                            .testTag("profile_refresh_feeds_button")
                            .padding(horizontal = 16.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        if (isRefreshingFeed) {
                            CircularProgressIndicator(
                                color = MapleCrimson,
                                strokeWidth = 2.dp,
                                modifier = Modifier.size(20.dp)
                            )
                        } else {
                            Icon(
                                imageVector = Icons.Outlined.Refresh,
                                contentDescription = "Refresh live RSS feeds",
                                tint = QuickiesChromeMuted,
                                modifier = Modifier.size(22.dp)
                            )
                        }
                        Spacer(modifier = Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "Refresh Live RSS Feeds",
                                style = MaterialTheme.typography.titleSmall.copy(
                                    color = QuickiesChromeOnPrimary,
                                    fontWeight = FontWeight.SemiBold
                                )
                            )
                            Text(
                                text = "Fetch the latest stories from Canadian publishers",
                                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                            )
                        }
                    }
                }
            }
        }

        // 3. Saved / Bookmarked Articles Section Header
        item(key = "beta_settings") {
            var editing by rememberSaveable { mutableStateOf(false) }
            var draft by rememberSaveable(customPrompt) { mutableStateOf(customPrompt) }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Quickies Intelligence · Free beta", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.titleMedium)
                if (editing) {
                    OutlinedTextField(draft, { draft = it.take(1_500) }, label = { Text("Custom AI instructions") },
                        modifier = Modifier.fillMaxWidth(), minLines = 3, maxLines = 6)
                    TextButton({ onSavePrompt(draft); editing = false }) { Text("Save") }
                } else {
                    TextButton({ editing = true }) { Text("Edit custom prompt") }
                }
                TextButton({ onSavePrompt(""); draft = ""; editing = false }) { Text("Reset to Default") }
                var categories by rememberSaveable { mutableStateOf(false) }
                Box {
                    TextButton({ categories = true }) { Text("Add a favourite category") }
                    androidx.compose.material3.DropdownMenu(categories, { categories = false }) {
                        com.example.model.QuickiesConstants.ARTICLE_CATEGORIES.forEach { category ->
                            androidx.compose.material3.DropdownMenuItem(text = { Text(category) }, onClick = {
                                onFavoriteCategory(category)
                                categories = false
                            })
                        }
                    }
                }
                TextButton(onResetPersonalization) { Text("Reset personalization") }
                TextButton(onClearCache) { Text("Clear Cache") }
                val activity = context as? android.app.Activity
                if (activity != null && BuildConfig.DEBUG &&
                    com.google.android.ump.UserMessagingPlatform.getConsentInformation(activity).privacyOptionsRequirementStatus ==
                    com.google.android.ump.ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
                    TextButton({ com.example.ui.components.showAdPrivacyOptions(activity) }) { Text("Advertising privacy choices") }
                }
            }
        }
        item(key = "radio_favourites") {
            TextButton(onOpenRadioFavorites) {
                val count = radioFavorites.size
                Text(if (count == 0) "Radio favourites" else "Radio favourites ($count)")
            }
        }
        item(key = "bookmarks_header") {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = "Saved Bookmarks",
                    style = MaterialTheme.typography.titleMedium.copy(
                        color = QuickiesChromeOnPrimary,
                        fontWeight = FontWeight.Bold
                    )
                )
                Text(
                    text = "${savedArticles.size}",
                    style = MaterialTheme.typography.labelLarge.copy(
                        color = MapleCrimson,
                        fontWeight = FontWeight.Bold
                    )
                )
            }
        }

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
