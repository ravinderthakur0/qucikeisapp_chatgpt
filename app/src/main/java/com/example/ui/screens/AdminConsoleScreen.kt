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
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.DarkMode
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.LightMode
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.RssFeed
import androidx.compose.material.icons.outlined.Unpublished
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.rss.StoryCluster
import com.example.model.AppConfig
import com.example.model.BetaSettings
import com.example.model.publicEditorial
import com.example.model.readPublicEditorial
import com.example.data.rss.PublicRssSource
import java.util.UUID
import com.example.model.Article
import com.example.model.QuickiesConstants
import com.example.model.RssFeed
import com.example.ui.components.StoryReadingCard
import com.example.data.research.researchModels
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeBorder
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import com.example.ui.theme.StatusAmber
import com.example.ui.theme.StatusError
import com.example.ui.theme.StatusLiveGreen
import com.example.util.RelativeTimeFormatter

private enum class AdminSection {
    FEEDS,
    QUEUE,
    SETTINGS
}

@Composable
internal fun AdminConsoleScreen(
    feeds: List<RssFeed>,
    articles: List<Article>,
    appConfig: AppConfig,
    busy: Boolean,
    onClose: () -> Unit,
    onAddFeed: (name: String, url: String, category: String, publishMode: String, showImages: Boolean, creditText: String?) -> Unit,
    onUpdateFeed: (feedId: String, name: String, url: String, category: String, publishMode: String, enabled: Boolean, showImages: Boolean, creditText: String?) -> Unit,
    onTestFeedUrl: (url: String, onResult: (String) -> Unit) -> Unit,
    onToggleFeedEnabled: (RssFeed) -> Unit,
    onDeleteFeed: (RssFeed) -> Unit,
    onRefreshFeed: (RssFeed) -> Unit,
    onRefreshAllFeeds: () -> Unit,
    onApproveArticle: (Article) -> Unit,
    onUnpublishArticle: (Article) -> Unit,
    onDeleteArticle: (Article) -> Unit,
    onCreateManualStory: (
        headline: String,
        summary: String,
        category: String,
        publisher: String,
        author: String?,
        creditText: String?,
        originalUrl: String,
        imageUrl: String?,
        showImage: Boolean,
        publishImmediately: Boolean,
        sponsored: Boolean
    ) -> Unit,
    betaSettings: BetaSettings?,
    onSaveSettings: (BetaSettings) -> Unit
) {
    BackHandler { onClose() }

    var section by remember { mutableStateOf(AdminSection.FEEDS) }
    var showFeedDialog by remember { mutableStateOf(false) }
    var editingFeed by remember { mutableStateOf<RssFeed?>(null) }
    var showManualStoryDialog by remember { mutableStateOf(false) }
    var previewArticle by remember { mutableStateOf<Article?>(null) }
    var previewDarkCard by remember { mutableStateOf(false) }

    val reviewQueue = remember(articles) { articles.filter { it.status == "review" } }
    val publishedList = remember(articles) { articles.filter { it.status == "published" } }

    if (previewArticle != null) {
        BackHandler { previewArticle = null }
        val card = previewArticle!!
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(QuickiesChromeBlack)
                .safeDrawingPadding()
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = { previewArticle = null }) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Close preview", tint = QuickiesChromeOnPrimary)
                    }
                    Text(
                        text = "Card Preview (${card.status.uppercase()})",
                        style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary)
                    )
                }
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(18.dp))
                        .background(QuickiesChromeSurface)
                        .clickable { previewDarkCard = !previewDarkCard }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = if (previewDarkCard) Icons.Outlined.DarkMode else Icons.Outlined.LightMode,
                        contentDescription = "Toggle White or Black card preview",
                        tint = MapleCrimson,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = if (previewDarkCard) "Black Card" else "White Card",
                        style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeOnPrimary)
                    )
                }
            }
            StoryReadingCard(
                cluster = StoryCluster(
                    clusterId = card.id.ifBlank { card.canonicalHash },
                    leadArticle = card
                ),
                darkCard = previewDarkCard,
                isSaved = false,
                onToggleSave = {},
                onOpenDetails = {},
                modifier = Modifier.weight(1f)
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(12.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (card.status != "published") {
                    Button(
                        onClick = {
                            onApproveArticle(card)
                            previewArticle = null
                        },
                        colors = ButtonDefaults.buttonColors(containerColor = StatusLiveGreen),
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("Approve & Publish", color = Color.Black, fontWeight = FontWeight.Bold)
                    }
                } else {
                    OutlinedButton(
                        onClick = {
                            onUnpublishArticle(card)
                            previewArticle = null
                        },
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("Unpublish", color = StatusAmber)
                    }
                }
                OutlinedButton(
                    onClick = {
                        onDeleteArticle(card)
                        previewArticle = null
                    },
                    modifier = Modifier.weight(1f)
                ) {
                    Text("Delete", color = StatusError)
                }
            }
        }
        return
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(QuickiesChromeBlack)
            .safeDrawingPadding()
    ) {
        // Header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onClose, modifier = Modifier.testTag("admin_back_button")) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "Back to Quickies",
                        tint = QuickiesChromeOnPrimary
                    )
                }
                Column {
                    Text(
                        text = "Editorial Admin",
                        style = MaterialTheme.typography.titleMedium.copy(color = QuickiesChromeOnPrimary)
                    )
                    Text(
                        text = "quickiesnewsapp · Verified Admin",
                        style = MaterialTheme.typography.labelSmall.copy(color = StatusLiveGreen)
                    )
                }
            }
            IconButton(
                onClick = onRefreshAllFeeds,
                enabled = !busy,
                modifier = Modifier.testTag("admin_refresh_all_button")
            ) {
                Icon(
                    imageVector = Icons.Outlined.Refresh,
                    contentDescription = "Refresh all enabled feeds",
                    tint = MapleCrimson
                )
            }
        }

        if (busy) {
            LinearProgressIndicator(
                color = MapleCrimson,
                trackColor = QuickiesChromeSurface,
                modifier = Modifier.fillMaxWidth()
            )
        }

        // Section tabs: Feeds | Queue & Live | Settings
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            AdminTabChip(
                label = "Feeds (${feeds.size})",
                selected = section == AdminSection.FEEDS,
                onClick = { section = AdminSection.FEEDS },
                modifier = Modifier.weight(1f)
            )
            AdminTabChip(
                label = "Queue (${reviewQueue.size})",
                selected = section == AdminSection.QUEUE,
                onClick = { section = AdminSection.QUEUE },
                modifier = Modifier.weight(1f)
            )
            AdminTabChip(
                label = "Settings",
                selected = section == AdminSection.SETTINGS,
                onClick = { section = AdminSection.SETTINGS },
                modifier = Modifier.weight(1f)
            )
        }

        HorizontalDivider(color = QuickiesChromeBorder)

        when (section) {
            AdminSection.FEEDS -> {
                AdminFeedsSection(
                    feeds = feeds,
                    busy = busy,
                    onOpenAddFeed = {
                        editingFeed = null
                        showFeedDialog = true
                    },
                    onQuickAddCbcCanada = {
                        onAddFeed(
                            "CBC Canada",
                            QuickiesConstants.DEFAULT_CBC_CANADA_RSS,
                            "Canada",
                            "review",
                            true,
                            "Source: CBC News Canada"
                        )
                    },
                    onEditFeed = {
                        editingFeed = it
                        showFeedDialog = true
                    },
                    onToggleEnabled = onToggleFeedEnabled,
                    onRefreshFeed = onRefreshFeed,
                    onDeleteFeed = onDeleteFeed
                )
            }
            AdminSection.QUEUE -> {
                AdminQueueSection(
                    reviewQueue = reviewQueue,
                    publishedList = publishedList,
                    onOpenManualStory = { showManualStoryDialog = true },
                    onPreview = { previewArticle = it },
                    onApprove = onApproveArticle,
                    onUnpublish = onUnpublishArticle,
                    onDelete = onDeleteArticle
                )
            }
            AdminSection.SETTINGS -> {
                AdminSettingsSection(
                    settings = betaSettings,
                    busy = busy,
                    onSaveSettings = onSaveSettings
                )
            }
        }
    }

    if (showFeedDialog) {
        FeedEditorDialog(
            initial = editingFeed,
            onDismiss = { showFeedDialog = false },
            onTestUrl = onTestFeedUrl,
            onSave = { name, url, category, publishMode, showImages, creditText ->
                val existing = editingFeed
                if (existing == null) {
                    onAddFeed(name, url, category, publishMode, showImages, creditText)
                } else {
                    onUpdateFeed(existing.id, name, url, category, publishMode, existing.enabled, showImages, creditText)
                }
                showFeedDialog = false
            }
        )
    }

    if (showManualStoryDialog) {
        ManualStoryDialog(
            sponsorshipsEnabled = appConfig.sponsorshipsEnabled,
            onDismiss = { showManualStoryDialog = false },
            onCreate = { h, s, c, p, a, cr, u, img, showImg, pubNow, spon ->
                onCreateManualStory(h, s, c, p, a, cr, u, img, showImg, pubNow, spon)
                showManualStoryDialog = false
            }
        )
    }
}

@Composable
private fun AdminTabChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(10.dp))
            .background(if (selected) MapleCrimson else QuickiesChromeSurface)
            .clickable(onClick = onClick)
            .padding(vertical = 10.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium.copy(
                color = if (selected) Color.White else QuickiesChromeMuted,
                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
            ),
            maxLines = 1
        )
    }
}

@Composable
private fun AdminFeedsSection(
    feeds: List<RssFeed>,
    busy: Boolean,
    onOpenAddFeed: () -> Unit,
    onQuickAddCbcCanada: () -> Unit,
    onEditFeed: (RssFeed) -> Unit,
    onToggleEnabled: (RssFeed) -> Unit,
    onRefreshFeed: (RssFeed) -> Unit,
    onDeleteFeed: (RssFeed) -> Unit
) {
    LazyColumn(
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxSize()
    ) {
        item {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Button(
                    onClick = onOpenAddFeed,
                    colors = ButtonDefaults.buttonColors(containerColor = MapleCrimson),
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier
                        .weight(1f)
                        .testTag("admin_add_feed_button")
                ) {
                    Icon(Icons.Outlined.Add, contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
                    Spacer(modifier = Modifier.width(6.dp))
                    Text("Add RSS Feed", color = Color.White, fontWeight = FontWeight.Bold)
                }
                if (feeds.none { it.url == QuickiesConstants.DEFAULT_CBC_CANADA_RSS }) {
                    OutlinedButton(
                        onClick = onQuickAddCbcCanada,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier
                            .weight(1f)
                            .testTag("admin_add_cbc_preset")
                    ) {
                        Icon(Icons.Outlined.RssFeed, contentDescription = null, tint = MapleCrimson, modifier = Modifier.size(16.dp))
                        Spacer(modifier = Modifier.width(6.dp))
                        Text("+ CBC Canada", color = QuickiesChromeOnPrimary, maxLines = 1)
                    }
                }
            }
        }

        if (feeds.isEmpty()) {
            item {
                Surface(
                    color = QuickiesChromeSurface,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(modifier = Modifier.padding(16.dp)) {
                        Text(
                            text = "No RSS feeds connected yet",
                            style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary)
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = "Tap \"+ CBC Canada\" or \"Add RSS Feed\" to connect a live Canadian feed. New feeds default to Review mode so stories land in the Review Queue before going live.",
                            style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                        )
                    }
                }
            }
        } else {
            items(feeds, key = { it.id }) { feed ->
                Surface(
                    color = QuickiesChromeSurface,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(1.dp, QuickiesChromeBorder, RoundedCornerShape(14.dp))
                ) {
                    Column(modifier = Modifier.padding(14.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = feed.name,
                                    style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary)
                                )
                                Text(
                                    text = "${feed.category}  ·  Mode: ${feed.publishMode.uppercase()}  ·  Images: ${if (feed.showImages) "ON" else "OFF"}",
                                    style = MaterialTheme.typography.labelSmall.copy(color = MapleCrimson)
                                )
                            }
                            Switch(
                                checked = feed.enabled,
                                onCheckedChange = { onToggleEnabled(feed) },
                                colors = SwitchDefaults.colors(checkedTrackColor = MapleCrimson)
                            )
                        }

                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = feed.url,
                            style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = buildString {
                                append("Imported: ${feed.importedCount}")
                                feed.lastRefreshAtMs?.let {
                                    append("  ·  Last refresh: ${RelativeTimeFormatter.formatRelative(it)}")
                                }
                            },
                            style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeMuted)
                        )
                        if (!feed.lastError.isNullOrBlank()) {
                            Spacer(modifier = Modifier.height(4.dp))
                            Text(
                                text = "Last error: ${feed.lastError}",
                                style = MaterialTheme.typography.labelSmall.copy(color = StatusError)
                            )
                        }

                        Spacer(modifier = Modifier.height(10.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Button(
                                onClick = { onRefreshFeed(feed) },
                                enabled = !busy,
                                colors = ButtonDefaults.buttonColors(containerColor = QuickiesChromeBlack),
                                shape = RoundedCornerShape(8.dp),
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Outlined.Refresh, contentDescription = null, tint = QuickiesChromeOnPrimary, modifier = Modifier.size(16.dp))
                                Spacer(modifier = Modifier.width(4.dp))
                                Text("Refresh Now", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.labelMedium)
                            }
                            IconButton(onClick = { onEditFeed(feed) }) {
                                Icon(Icons.Outlined.Edit, contentDescription = "Edit feed", tint = QuickiesChromeMuted)
                            }
                            IconButton(onClick = { onDeleteFeed(feed) }) {
                                Icon(Icons.Outlined.DeleteOutline, contentDescription = "Delete feed", tint = StatusError)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun AdminQueueSection(
    reviewQueue: List<Article>,
    publishedList: List<Article>,
    onOpenManualStory: () -> Unit,
    onPreview: (Article) -> Unit,
    onApprove: (Article) -> Unit,
    onUnpublish: (Article) -> Unit,
    onDelete: (Article) -> Unit
) {
    var showPublished by remember { mutableStateOf(false) }
    val itemsToShow = if (showPublished) publishedList else reviewQueue

    LazyColumn(
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxSize()
    ) {
        item {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                AdminTabChip(
                    label = "Review Queue (${reviewQueue.size})",
                    selected = !showPublished,
                    onClick = { showPublished = false },
                    modifier = Modifier.weight(1f)
                )
                AdminTabChip(
                    label = "Published (${publishedList.size})",
                    selected = showPublished,
                    onClick = { showPublished = true },
                    modifier = Modifier.weight(1f)
                )
            }
            Spacer(modifier = Modifier.height(8.dp))
            OutlinedButton(
                onClick = onOpenManualStory,
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("admin_add_manual_story_button")
            ) {
                Icon(Icons.Outlined.Add, contentDescription = null, tint = MapleCrimson, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(6.dp))
                Text("Add Manual Story", color = QuickiesChromeOnPrimary)
            }
        }

        if (itemsToShow.isEmpty()) {
            item {
                Surface(
                    color = QuickiesChromeSurface,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        text = if (showPublished) {
                            "No published stories in Firestore yet. Approve stories from the Review Queue to make them live for readers."
                        } else {
                            "Review Queue is clear. Refresh an RSS feed or add a manual story."
                        },
                        style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                        modifier = Modifier.padding(16.dp)
                    )
                }
            }
        } else {
            items(itemsToShow, key = { it.id }) { article ->
                Surface(
                    color = QuickiesChromeSurface,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .border(1.dp, QuickiesChromeBorder, RoundedCornerShape(14.dp))
                ) {
                    Column(modifier = Modifier.padding(14.dp)) {
                        Text(
                            text = "${article.category.uppercase()}  ·  ${article.publisher}  ·  ${RelativeTimeFormatter.formatRelative(article.publishedAtMs)}",
                            style = MaterialTheme.typography.labelSmall.copy(color = MapleCrimson)
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = article.headline,
                            style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary),
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            OutlinedButton(
                                onClick = { onPreview(article) },
                                shape = RoundedCornerShape(8.dp),
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Outlined.Visibility, contentDescription = null, tint = QuickiesChromeOnPrimary, modifier = Modifier.size(16.dp))
                                Spacer(modifier = Modifier.width(4.dp))
                                Text("Preview", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.labelSmall)
                            }
                            if (!showPublished) {
                                Button(
                                    onClick = { onApprove(article) },
                                    colors = ButtonDefaults.buttonColors(containerColor = StatusLiveGreen),
                                    shape = RoundedCornerShape(8.dp),
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Icon(Icons.Outlined.CheckCircle, contentDescription = null, tint = Color.Black, modifier = Modifier.size(16.dp))
                                    Spacer(modifier = Modifier.width(4.dp))
                                    Text("Approve", color = Color.Black, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold)
                                }
                            } else {
                                OutlinedButton(
                                    onClick = { onUnpublish(article) },
                                    shape = RoundedCornerShape(8.dp),
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Icon(Icons.Outlined.Unpublished, contentDescription = null, tint = StatusAmber, modifier = Modifier.size(16.dp))
                                    Spacer(modifier = Modifier.width(4.dp))
                                    Text("Unpublish", color = StatusAmber, style = MaterialTheme.typography.labelSmall)
                                }
                            }
                            IconButton(onClick = { onDelete(article) }) {
                                Icon(Icons.Outlined.DeleteOutline, contentDescription = "Delete story", tint = StatusError)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun AdminSettingsSection(
    settings: BetaSettings?,
    busy: Boolean,
    onSaveSettings: (BetaSettings) -> Unit
) {
    if (settings == null) {
        Text("Beta settings are unavailable", Modifier.padding(16.dp))
        return
    }
    val public = remember(settings) { androidx.compose.runtime.mutableStateMapOf<String, Any>().apply { putAll(publicEditorial(settings.editorial)) } }
    val ai = remember(settings) { androidx.compose.runtime.mutableStateMapOf<String, Any>().apply { putAll(settings.ai) } }
    val sources = remember(settings) { androidx.compose.runtime.mutableStateListOf<PublicRssSource>().apply { addAll(settings.sources) } }
    val labels = mapOf(
        "adsEnabled" to "Native test advertisements", "adFrequency" to "News cards between ads",
        "engagementEnabled" to "Global engagement", "activeRefreshMinutes" to "Foreground refresh minutes",
        "backgroundRefreshMinutes" to "Background refresh minutes", "articleLimit" to "Local article limit",
        "myFeedLimit" to "My Feed article limit", "retentionHours" to "Article retention hours",
        "imageCacheMb" to "Photograph cache MiB", "clusterStories" to "Cluster similar reports",
        "detectDuplicates" to "Detect duplicate headlines", "freshnessWeight" to "Freshness weight",
        "interestWeight" to "Interest weight", "importanceWeight" to "Importance weight",
        "unreadWeight" to "Unread weight", "discoveryWeight" to "Discovery weight",
        "cloudBookmarksFuture" to "Future bookmark sync flag", "aiPlusEnabled" to "Show built-in AI",
        "enabled" to "Enable backend AI", "billingMode" to "Billing mode", "grounding" to "Google Search grounding",
        "primaryProvider" to "Primary provider", "primaryModel" to "Primary model", "fallbackProvider" to "Fallback provider",
        "fallbackModel" to "Fallback model", "maxOutputTokens" to "Maximum output tokens", "timeoutMs" to "Timeout in milliseconds",
        "retryLimit" to "Fallback retries", "dailyUserQuota" to "Daily requests per reader",
        "globalDailySpendMicros" to "Daily budget in millionths of USD", "masterPromptVersion" to "Master prompt version",
        "masterPrompt" to "Master prompt override"
    )
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("News and advertisements", style = MaterialTheme.typography.titleLarge, color = QuickiesChromeOnPrimary)
        public.entries.filter { it.key !in setOf("externalAiProviders", "masterPrompt", "masterPromptVersion") }.forEach { (key, value) ->
            key(key) { SettingEditor(labels[key] ?: key, value) { public[key] = it } }
        }
        listOf("ChatGPT", "Perplexity", "Grok").forEach { provider ->
            val allowed = (public["externalAiProviders"] as? List<*>).orEmpty().filterIsInstance<String>()
            SettingEditor(provider, provider in allowed) { checked ->
                public["externalAiProviders"] = if (checked == true) allowed + provider else allowed - provider
            }
        }

        Text("Canadian RSS sources", style = MaterialTheme.typography.titleLarge, color = QuickiesChromeOnPrimary)
        sources.toList().forEachIndexed { index, source ->
            key(source.id) {
                SettingEditor("Publisher", source.publisher) { sources[index] = sources[index].copy(publisher = it.toString()) }
                SettingEditor("Feed URL", source.url) { sources[index] = sources[index].copy(url = it.toString()) }
                SettingEditor("Category", source.defaultCategory) { sources[index] = sources[index].copy(defaultCategory = it.toString()) }
                SettingEditor("Region", source.region) { sources[index] = sources[index].copy(region = it.toString()) }
                SettingEditor("Priority (0–100)", source.priority.toLong()) { sources[index] = sources[index].copy(priority = (it as Long).coerceIn(0, 100).toInt()) }
                SettingEditor("Enabled", source.enabled) { sources[index] = sources[index].copy(enabled = it == true) }
                TextButton({ sources.removeAt(index) }) { Text("Remove source") }
                HorizontalDivider(color = QuickiesChromeBorder)
            }
        }
        TextButton({ sources.add(PublicRssSource(UUID.randomUUID().toString(), "", "", "Canada", "")) }, enabled = sources.size < 32) {
            Text("Add Canadian source")
        }
        Text("Quickies Intelligence", style = MaterialTheme.typography.titleLarge, color = QuickiesChromeOnPrimary)
        var showCatalogue by remember { mutableStateOf(false) }
        TextButton({ showCatalogue = !showCatalogue }) { Text("Local model catalogue (${researchModels.size})") }
        if (showCatalogue) researchModels.forEachIndexed { index, model ->
            Column {
                Text("${index + 1}. ${model.name}", color = QuickiesChromeOnPrimary)
                Text("${model.developer} · ${model.sizeLabel} · ${model.quantization} · ${model.license}", color = QuickiesChromeMuted)
            }
        }
        ai.entries.forEach { (key, value) ->
            key(key) {
                if (key == "billingMode") {
                    SettingEditor("Free beta mode", value == "FREE_BETA") { ai[key] = if (it == true) "FREE_BETA" else "COINS" }
                } else SettingEditor(labels[key] ?: key, value) { ai[key] = it }
            }
        }
        Button(
            enabled = !busy,
            onClick = { onSaveSettings(BetaSettings(readPublicEditorial(public::get), sources.toList(), ai.toMap())) },
            modifier = Modifier.testTag("admin_save_settings_button")
        ) { Text("Save beta settings") }
    }
}

@Composable
private fun SettingEditor(label: String, value: Any, onValue: (Any) -> Unit) {
    if (value is Boolean) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.weight(1f), color = QuickiesChromeOnPrimary)
            Switch(value, { onValue(it) })
        }
    } else {
        var text by remember { mutableStateOf(value.toString()) }
        OutlinedTextField(
            value = text,
            onValueChange = {
                text = it.take(if (label == "Master prompt override") 6000 else 1000)
                when (value) {
                    is Long -> text.toLongOrNull()?.let(onValue)
                    is Double -> text.toDoubleOrNull()?.let(onValue)
                    else -> onValue(text)
                }
            },
            label = { Text(label) },
            modifier = Modifier.fillMaxWidth(),
            singleLine = label != "Master prompt override",
            maxLines = if (label == "Master prompt override") 8 else 1
        )
    }
}

@Composable
private fun FeedEditorDialog(
    initial: RssFeed?,
    onDismiss: () -> Unit,
    onTestUrl: (String, (String) -> Unit) -> Unit,
    onSave: (String, String, String, String, Boolean, String?) -> Unit
) {
    var name by remember { mutableStateOf(initial?.name ?: "") }
    var url by remember { mutableStateOf(initial?.url ?: QuickiesConstants.DEFAULT_CBC_CANADA_RSS) }
    var category by remember { mutableStateOf(initial?.category ?: "Canada") }
    var publishMode by remember { mutableStateOf(initial?.publishMode ?: "review") }
    var showImages by remember { mutableStateOf(initial?.showImages ?: true) }
    var creditText by remember { mutableStateOf(initial?.creditText ?: "") }
    var testMessage by remember { mutableStateOf<String?>(null) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = QuickiesChromeSurface,
        title = {
            Text(
                if (initial == null) "Add RSS Feed" else "Edit RSS Feed",
                color = QuickiesChromeOnPrimary
            )
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("Publisher Name") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = url,
                    onValueChange = { url = it },
                    label = { Text("HTTPS RSS Feed URL") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                TextButton(onClick = { onTestUrl(url) { testMessage = it } }) {
                    Text("Test RSS Feed URL", color = MapleCrimson)
                }
                if (!testMessage.isNullOrBlank()) {
                    Text(testMessage!!, style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeOnPrimary))
                }
                Text("Category", style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeMuted))
                Row(
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    QuickiesConstants.ARTICLE_CATEGORIES.forEach { cat ->
                        Surface(
                            color = if (category == cat) MapleCrimson else QuickiesChromeBlack,
                            shape = RoundedCornerShape(8.dp),
                            modifier = Modifier.clickable { category = cat }
                        ) {
                            Text(
                                cat,
                                style = MaterialTheme.typography.labelSmall.copy(color = Color.White),
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
                            )
                        }
                    }
                }
                Text("Publishing Mode (Defaults to Review)", style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeMuted))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("review" to "Review Queue", "auto" to "Auto Publish").forEach { (mode, label) ->
                        Surface(
                            color = if (publishMode == mode) MapleCrimson else QuickiesChromeBlack,
                            shape = RoundedCornerShape(8.dp),
                            modifier = Modifier
                                .weight(1f)
                                .clickable { publishMode = mode }
                        ) {
                            Box(contentAlignment = Alignment.Center, modifier = Modifier.padding(vertical = 8.dp)) {
                                Text(label, style = MaterialTheme.typography.labelSmall.copy(color = Color.White))
                            }
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = showImages, onCheckedChange = { showImages = it })
                    Text("Display RSS feed images", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.bodySmall)
                }
                OutlinedTextField(
                    value = creditText,
                    onValueChange = { creditText = it },
                    label = { Text("Required Credit Text (optional)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    if (name.isNotBlank() && url.isNotBlank()) {
                        onSave(name, url, category, publishMode, showImages, creditText.ifBlank { null })
                    }
                },
                colors = ButtonDefaults.buttonColors(containerColor = MapleCrimson)
            ) {
                Text("Save", color = Color.White)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("Cancel", color = QuickiesChromeMuted)
            }
        }
    )
}

@Composable
private fun ManualStoryDialog(
    sponsorshipsEnabled: Boolean,
    onDismiss: () -> Unit,
    onCreate: (String, String, String, String, String?, String?, String, String?, Boolean, Boolean, Boolean) -> Unit
) {
    var headline by remember { mutableStateOf("") }
    var summary by remember { mutableStateOf("") }
    var category by remember { mutableStateOf("Canada") }
    var publisher by remember { mutableStateOf("Quickies Editorial") }
    var author by remember { mutableStateOf("") }
    var creditText by remember { mutableStateOf("") }
    var originalUrl by remember { mutableStateOf("https://www.cbc.ca/news/canada") }
    var imageUrl by remember { mutableStateOf("") }
    var showImage by remember { mutableStateOf(false) }
    var publishImmediately by remember { mutableStateOf(false) }
    var sponsored by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = QuickiesChromeSurface,
        title = { Text("Add Manual Story", color = QuickiesChromeOnPrimary) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedTextField(value = headline, onValueChange = { headline = it }, label = { Text("Headline") }, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = summary, onValueChange = { summary = it }, label = { Text("Summary") }, minLines = 3, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = publisher, onValueChange = { publisher = it }, label = { Text("Publisher") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = author, onValueChange = { author = it }, label = { Text("Author (optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = originalUrl, onValueChange = { originalUrl = it }, label = { Text("Original URL") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = imageUrl, onValueChange = { imageUrl = it }, label = { Text("Image URL (optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(value = creditText, onValueChange = { creditText = it }, label = { Text("Credit Text (optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Row(
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    QuickiesConstants.ARTICLE_CATEGORIES.forEach { cat ->
                        Surface(
                            color = if (category == cat) MapleCrimson else QuickiesChromeBlack,
                            shape = RoundedCornerShape(8.dp),
                            modifier = Modifier.clickable { category = cat }
                        ) {
                            Text(cat, style = MaterialTheme.typography.labelSmall.copy(color = Color.White), modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp))
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = showImage, onCheckedChange = { showImage = it })
                    Text("Show image", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.bodySmall)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = publishImmediately, onCheckedChange = { publishImmediately = it })
                    Text("Publish immediately (otherwise Review Queue)", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.bodySmall)
                }
                if (sponsorshipsEnabled) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = sponsored, onCheckedChange = { sponsored = it })
                        Text("Mark as Sponsored card", color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    if (headline.isNotBlank()) {
                        onCreate(
                            headline, summary, category, publisher,
                            author.ifBlank { null }, creditText.ifBlank { null },
                            originalUrl, imageUrl.ifBlank { null },
                            showImage, publishImmediately, sponsored
                        )
                    }
                },
                colors = ButtonDefaults.buttonColors(containerColor = MapleCrimson)
            ) {
                Text("Create", color = Color.White)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Cancel", color = QuickiesChromeMuted) }
        }
    )
}
