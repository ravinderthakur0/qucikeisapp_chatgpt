package com.example.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Login
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Layers
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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
import com.example.data.rss.StoryCluster
import com.example.model.AiExplainState
import com.example.model.AppConfig
import com.example.model.Article
import com.example.model.QuickiesConstants
import com.example.model.StoryDetailOption
import com.example.model.UserProfile
import com.example.ui.components.openExternalUrl
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeBorder
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import com.example.ui.theme.StatusError
import com.example.ui.theme.StatusLiveGreen
import com.example.ui.viewmodel.ArchiveSearchFilter
import com.example.util.RelativeTimeFormatter

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StoryDetailsSheet(
    cluster: StoryCluster,
    initialTab: StoryDetailOption,
    customPrompt: String,
    masterPrompt: String,
    providers: List<String>,
    archiveFilter: ArchiveSearchFilter,
    archiveMatches: List<Article>,
    aiState: AiExplainState,
    onDismiss: () -> Unit,
    onUpdateArchiveFilter: (ArchiveSearchFilter) -> Unit,
    onRunAiPlus: () -> Unit
) {
    val article = cluster.leadArticle
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var selectedOption by remember(cluster.clusterId, initialTab) { mutableStateOf(initialTab) }
    val context = LocalContext.current

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = QuickiesChromeBlack,
        contentColor = QuickiesChromeOnPrimary
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 640.dp)
                .padding(horizontal = 16.dp)
                .padding(bottom = 24.dp)
        ) {
            Text(
                text = "Story Coverage & Details",
                style = MaterialTheme.typography.headlineSmall.copy(color = QuickiesChromeOnPrimary)
            )
            Spacer(modifier = Modifier.height(4.dp))
            Text(
                text = article.headline,
                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )

            Spacer(modifier = Modifier.height(14.dp))

            // Option Switcher (All Sources | Archive | AI Plus | ChatGPT)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                DetailOptionPill(
                    title = if (cluster.totalSources > 1) "Sources (${cluster.totalSources})" else "Source",
                    selected = selectedOption == StoryDetailOption.ALL_SOURCES,
                    onClick = { selectedOption = StoryDetailOption.ALL_SOURCES },
                    testTag = "details_tab_sources"
                )
                DetailOptionPill(
                    title = "Free Archive",
                    selected = selectedOption == StoryDetailOption.FREE_ARCHIVE,
                    onClick = { selectedOption = StoryDetailOption.FREE_ARCHIVE },
                    testTag = "details_tab_free"
                )
                DetailOptionPill(
                    title = "Intelligence",
                    selected = selectedOption == StoryDetailOption.AI_PLUS,
                    onClick = { selectedOption = StoryDetailOption.AI_PLUS },
                    testTag = "details_tab_ai_plus"
                )
                DetailOptionPill(
                    title = "External AI",
                    selected = selectedOption == StoryDetailOption.CHATGPT,
                    onClick = { selectedOption = StoryDetailOption.CHATGPT },
                    testTag = "details_tab_chatgpt"
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
            ) {
                when (selectedOption) {
                    StoryDetailOption.ALL_SOURCES -> {
                        AllSourcesSection(
                            cluster = cluster,
                            onOpenLink = { url -> openExternalUrl(context, url) }
                        )
                    }
                    StoryDetailOption.FREE_ARCHIVE -> {
                        FreeArchiveSection(
                            filter = archiveFilter,
                            matches = archiveMatches,
                            onFilterChange = onUpdateArchiveFilter,
                            onOpenLink = { url -> openExternalUrl(context, url) }
                        )
                    }
                    StoryDetailOption.AI_PLUS -> {
                        when (aiState) {
                            AiExplainState.Idle -> TextButton(onRunAiPlus) { Text("Analyze story · Free beta") }
                            AiExplainState.Loading -> CircularProgressIndicator()
                            is AiExplainState.Error -> {
                                Text(aiState.message)
                                TextButton(onRunAiPlus) { Text("Retry analysis") }
                            }
                            is AiExplainState.Streaming -> com.example.ui.components.AnalysisText(aiState.text)
                            is AiExplainState.Success -> com.example.ui.components.AnalysisText(aiState.text, aiState.searchEntry)
                        }
                    }
                    StoryDetailOption.CHATGPT -> com.example.ui.components.ExternalAiProviders(article, customPrompt, masterPrompt, providers, onDismiss)
                }
            }
        }
    }
}

@Composable
private fun AllSourcesSection(
    cluster: StoryCluster,
    onOpenLink: (String) -> Unit
) {
    Surface(
        color = QuickiesChromeSurface,
        shape = RoundedCornerShape(12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.padding(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Outlined.Layers,
                contentDescription = null,
                tint = MapleCrimson,
                modifier = Modifier.size(18.dp)
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text(
                text = if (cluster.totalSources > 1) {
                    "Quickies grouped ${cluster.totalSources} RSS reports covering this same event so you don't see duplicates while swiping."
                } else {
                    "Single RSS source currently reporting this story. Open the original publisher report below."
                },
                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
            )
        }
    }

    Spacer(modifier = Modifier.height(12.dp))

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        cluster.allArticles.forEachIndexed { index, sourceArticle ->
            Surface(
                color = QuickiesChromeSurface,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .border(
                        width = 1.dp,
                        color = if (index == 0) MapleCrimson.copy(alpha = 0.6f) else QuickiesChromeBorder,
                        shape = RoundedCornerShape(12.dp)
                    )
                    .clickable { onOpenLink(sourceArticle.originalUrl) }
                    .testTag("cluster_source_card_$index")
            ) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(
                            text = buildString {
                                append(sourceArticle.publisher)
                                if (index == 0) append("  ·  LEAD CARD")
                            },
                            style = MaterialTheme.typography.labelMedium.copy(
                                color = if (index == 0) MapleCrimson else QuickiesChromeOnPrimary,
                                fontWeight = FontWeight.Bold
                            ),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        Text(
                            text = RelativeTimeFormatter.formatRelative(sourceArticle.publishedAtMs),
                            style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeMuted)
                        )
                    }

                    Spacer(modifier = Modifier.height(6.dp))

                    Text(
                        text = sourceArticle.headline,
                        style = MaterialTheme.typography.titleSmall.copy(
                            color = QuickiesChromeOnPrimary,
                            fontWeight = FontWeight.SemiBold
                        ),
                        maxLines = 3,
                        overflow = TextOverflow.Ellipsis
                    )

                    if (sourceArticle.summary.isNotBlank()) {
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = sourceArticle.summary,
                            style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis
                        )
                    }

                    Spacer(modifier = Modifier.height(8.dp))

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Text(
                            text = "Open article at ${sourceArticle.publisher}",
                            style = MaterialTheme.typography.labelSmall.copy(
                                color = MapleCrimson,
                                fontWeight = FontWeight.SemiBold
                            )
                        )
                        Icon(
                            imageVector = Icons.AutoMirrored.Outlined.OpenInNew,
                            contentDescription = "Open source article",
                            tint = MapleCrimson,
                            modifier = Modifier.size(14.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun DetailOptionPill(
    title: String,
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
            .padding(vertical = 10.dp, horizontal = 14.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = title,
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
private fun FreeArchiveSection(
    filter: ArchiveSearchFilter,
    matches: List<Article>,
    onFilterChange: (ArchiveSearchFilter) -> Unit,
    onOpenLink: (String) -> Unit
) {
    Text(
        text = "Search all loaded Quickies RSS stories & offline archive with zero AI calls.",
        style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
    )
    Spacer(modifier = Modifier.height(10.dp))

    OutlinedTextField(
        value = filter.query,
        onValueChange = { onFilterChange(filter.copy(query = it)) },
        singleLine = true,
        label = { Text("Keywords", color = QuickiesChromeMuted) },
        leadingIcon = { Icon(Icons.Outlined.Search, contentDescription = null, tint = QuickiesChromeMuted) },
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
            .testTag("archive_search_input")
    )

    Spacer(modifier = Modifier.height(10.dp))

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        QuickiesConstants.TOPIC_FILTERS.forEach { cat ->
            val active = filter.category == cat
            Surface(
                color = if (active) MapleCrimson else QuickiesChromeSurface,
                shape = RoundedCornerShape(8.dp),
                modifier = Modifier
                    .clickable { onFilterChange(filter.copy(category = cat)) }
            ) {
                Text(
                    text = cat,
                    style = MaterialTheme.typography.labelSmall.copy(
                        color = if (active) Color.White else QuickiesChromeMuted
                    ),
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp)
                )
            }
        }
    }

    Spacer(modifier = Modifier.height(8.dp))

    val ageOptions = listOf(0 to "Any Date", 1 to "Last 24h", 7 to "Last 7d", 30 to "Last 30d")
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        ageOptions.forEach { (days, label) ->
            val active = filter.maxAgeDays == days
            Surface(
                color = if (active) QuickiesChromeOnPrimary else QuickiesChromeSurface,
                shape = RoundedCornerShape(8.dp),
                modifier = Modifier
                    .weight(1f)
                    .clickable { onFilterChange(filter.copy(maxAgeDays = days)) }
            ) {
                Box(contentAlignment = Alignment.Center, modifier = Modifier.padding(vertical = 7.dp)) {
                    Text(
                        text = label,
                        style = MaterialTheme.typography.labelSmall.copy(
                            color = if (active) QuickiesChromeBlack else QuickiesChromeMuted,
                            fontWeight = FontWeight.SemiBold
                        ),
                        maxLines = 1
                    )
                }
            }
        }
    }

    Spacer(modifier = Modifier.height(14.dp))

    if (matches.isEmpty()) {
        Surface(
            color = QuickiesChromeSurface,
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                modifier = Modifier.padding(18.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    text = "No matching stories in archive",
                    style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary)
                )
                Spacer(modifier = Modifier.height(4.dp))
                Text(
                    text = "Try broader keywords or switch category to My Feed.",
                    style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                )
            }
        }
    } else {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            matches.take(12).forEach { match ->
                Surface(
                    color = QuickiesChromeSurface,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { onOpenLink(match.originalUrl) }
                ) {
                    Column(modifier = Modifier.padding(12.dp)) {
                        Text(
                            text = "${match.category.uppercase()}  ·  ${RelativeTimeFormatter.formatRelative(match.publishedAtMs)}",
                            style = MaterialTheme.typography.labelSmall.copy(color = MapleCrimson)
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = match.headline,
                            style = MaterialTheme.typography.titleSmall.copy(color = QuickiesChromeOnPrimary),
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text(
                                text = match.publisher,
                                style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            Icon(
                                imageVector = Icons.AutoMirrored.Outlined.OpenInNew,
                                contentDescription = "Open source link",
                                tint = QuickiesChromeMuted,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}
