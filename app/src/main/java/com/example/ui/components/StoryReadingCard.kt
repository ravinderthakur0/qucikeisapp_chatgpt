package com.example.ui.components

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.ThumbDown
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.ThumbDown
import androidx.compose.material.icons.outlined.ThumbUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import com.example.R
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.example.data.ai.buildStoryPrompt
import com.example.data.rss.StoryCluster
import com.example.model.AiExplainState
import com.example.model.Article
import com.example.ui.theme.DarkReadingCardPalette
import com.example.ui.theme.LightReadingCardPalette
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesIntelligenceAccent
import com.example.util.RelativeTimeFormatter

@Composable
fun StoryReadingCard(
    cluster: StoryCluster,
    darkCard: Boolean,
    isSaved: Boolean,
    onToggleSave: () -> Unit,
    onOpenDetails: () -> Unit,
    onOpenAllSources: () -> Unit = onOpenDetails,
    modifier: Modifier = Modifier,
    aiState: AiExplainState = AiExplainState.Idle,
    customPrompt: String = "",
    masterPrompt: String = "",
    enabledProviders: List<String> = listOf("ChatGPT", "Perplexity", "Grok"),
    reaction: Int = 0,
    onReaction: (Int) -> Unit = {},
    onReadOriginal: () -> Unit = {},
    onShare: () -> Unit = {},
    onNotInterested: (() -> Unit)? = null,
    onRunAnalysis: (() -> Unit)? = null,
    animateAi: Boolean = true
) {
    val article = cluster.leadArticle
    val palette = if (darkCard) DarkReadingCardPalette else LightReadingCardPalette
    val context = LocalContext.current
    var analysis by rememberSaveable(article.id) { mutableStateOf(false) }
    var providers by remember { mutableStateOf(false) }
    var reporting by rememberSaveable(article.id) { mutableStateOf(false) }
    if (reporting) ReportArticleDialog(article) { reporting = false }
    Surface(modifier.fillMaxSize(), color = palette.surface, contentColor = palette.headline) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val heroHeight = maxHeight * if (analysis) .23f else .41f
            Column(Modifier.fillMaxSize()) {
                StoryHeroWithSeamNotches(article, Modifier.fillMaxWidth().height(heroHeight), onOpenDetails,
                    onOpenAllSources.takeIf { cluster.totalSources > 1 }, onNotInterested, { reporting = true },
                    palette.surface, palette.headline, isSaved, onToggleSave, { onShare(); shareArticle(context, article) })
                val scroll = rememberScrollState()
                val analysisScroll = rememberScrollState()
                val activeScroll = if (analysis) analysisScroll else scroll
                val scrollBoundary = remember(article.id, analysis) {
                    object : NestedScrollConnection {
                        private var movedInside = false

                        override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                            if (source == NestedScrollSource.UserInput && consumed.y != 0f) movedInside = true
                            return if (movedInside) Offset(0f, available.y) else Offset.Zero
                        }

                        override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity {
                            val blocked = movedInside
                            movedInside = false
                            return if (blocked) Velocity(0f, available.y) else Velocity.Zero
                        }
                    }
                }
                Column(Modifier.weight(1f).fillMaxWidth().nestedScroll(scrollBoundary)
                    .verticalScroll(activeScroll).padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (!analysis) {
                        Text(article.headline, style = MaterialTheme.typography.headlineSmall.copy(fontFamily = FontFamily.SansSerif, fontSize = 22.sp, lineHeight = 27.sp), fontWeight = FontWeight.SemiBold)
                        if (article.summary.isNotBlank()) Text(article.summary, color = palette.body, style = MaterialTheme.typography.bodyLarge.copy(fontSize = 17.sp, lineHeight = 24.sp, fontFamily = FontFamily.SansSerif))
                    } else {
                        Text("Quickies Intelligence", color = QuickiesIntelligenceAccent, style = MaterialTheme.typography.titleLarge)
                        when (aiState) {
                            AiExplainState.Idle, AiExplainState.Loading -> LinearProgressIndicator(Modifier.fillMaxWidth(), color = QuickiesIntelligenceAccent)
                            is AiExplainState.Error -> {
                                Text(aiState.message)
                                TextButton(onClick = { onRunAnalysis?.invoke() }) { Text("Retry analysis") }
                            }
                            is AiExplainState.Streaming -> AnalysisText(aiState.text)
                            is AiExplainState.Success -> AnalysisText(aiState.text, aiState.searchEntry)
                        }
                    }
                }
                HorizontalDivider(color = palette.divider)
                Text(
                    listOfNotNull(RelativeTimeFormatter.formatRelative(article.publishedAtMs),
                        article.author?.takeIf(String::isNotBlank), article.publisher).joinToString(" · "),
                    maxLines = 2, overflow = TextOverflow.Ellipsis, color = palette.meta,
                    style = MaterialTheme.typography.labelMedium,
                    modifier = Modifier.padding(start = 12.dp, end = 12.dp, top = 8.dp)
                )
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = {
                        onReadOriginal()
                        openExternalUrl(context, article.originalUrl)
                    }, contentPadding = PaddingValues(horizontal = 6.dp)) {
                        Text("Read original", color = MapleCrimson, fontSize = 12.sp)
                        Spacer(Modifier.width(3.dp))
                        Icon(Icons.AutoMirrored.Outlined.OpenInNew, null, Modifier.size(14.dp), tint = MapleCrimson)
                    }
                    Row(Modifier.border(1.dp, palette.divider, RoundedCornerShape(24.dp)),
                        verticalAlignment = Alignment.CenterVertically) {
                        FooterAction(if (reaction == 1) Icons.Filled.ThumbUp else Icons.Outlined.ThumbUp,
                            "Like", if (reaction == 1) MapleCrimson else palette.meta, selected = reaction == 1) { onReaction(if (reaction == 1) 0 else 1) }
                        Box(Modifier.height(20.dp).width(1.dp).background(palette.divider))
                        FooterAction(if (reaction == -1) Icons.Filled.ThumbDown else Icons.Outlined.ThumbDown,
                            "Dislike", if (reaction == -1) MapleCrimson else palette.meta, selected = reaction == -1) { onReaction(if (reaction == -1) 0 else -1) }
                    }
                    Spacer(Modifier.width(4.dp))
                    if (enabledProviders.isNotEmpty()) Box {
                        AnimatedAiBorder(Modifier.size(48.dp).align(Alignment.Center), intelligence = false, visible = animateAi) {
                            IconButton(onClick = { providers = !providers }) {
                                Icon(Icons.Filled.Bolt, "External AI providers", tint = MapleCrimson)
                            }
                        }
                        DropdownMenu(
                            expanded = providers,
                            onDismissRequest = { providers = false },
                            offset = androidx.compose.ui.unit.DpOffset(0.dp, (-52).dp)
                        ) { ExternalAiProviders(article, customPrompt, masterPrompt, enabledProviders) { providers = false } }
                    }
                    if (onRunAnalysis != null) {
                        AnimatedAiBorder(Modifier.size(48.dp), visible = animateAi) {
                            IconButton(onClick = {
                                analysis = !analysis
                                if (analysis) onRunAnalysis()
                            }) {
                                Icon(Icons.Outlined.AutoAwesome,
                                    if (analysis) "Return to original news" else "Quickies Intelligence",
                                    tint = QuickiesIntelligenceAccent)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun FooterAction(icon: ImageVector, label: String, tint: Color, selected: Boolean? = null, onClick: () -> Unit) {
    val state = if (selected == null) Modifier else Modifier.semantics { this.selected = selected }
    IconButton(onClick = onClick, modifier = state.size(48.dp)) { Icon(icon, label, tint = tint) }
}

@Composable
private fun StoryHeroWithSeamNotches(
    article: Article,
    modifier: Modifier,
    onOpenMore: () -> Unit,
    onOpenSources: (() -> Unit)?,
    onNotInterested: (() -> Unit)?,
    onReport: () -> Unit,
    surface: Color,
    foreground: Color,
    isSaved: Boolean,
    onToggleSave: () -> Unit,
    onShare: () -> Unit
) {
    val context = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    Box(modifier) {
        AsyncImage(
            model = remember(article.imageUrl, context) { storyPhotoRequest(context, article.imageUrl, 0) },
            contentDescription = "Article photograph",
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize().padding(bottom = 20.dp).clip(RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp))
        )
        Surface(color = surface, shape = RoundedCornerShape(20.dp), shadowElevation = 3.dp,
            modifier = Modifier.align(Alignment.BottomStart).padding(start = 10.dp, end = 112.dp)) {
            Text(article.publisher, color = foreground, fontWeight = FontWeight.SemiBold,
                maxLines = 1, overflow = TextOverflow.Ellipsis, fontSize = 12.sp,
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp))
        }
        Surface(color = surface, shape = RoundedCornerShape(24.dp), shadowElevation = 3.dp,
            modifier = Modifier.align(Alignment.BottomEnd).padding(end = 10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                FooterAction(if (isSaved) Icons.Filled.Bookmark else Icons.Outlined.BookmarkBorder,
                    if (isSaved) "Remove bookmark" else "Bookmark", if (isSaved) MapleCrimson else foreground, isSaved, onToggleSave)
                FooterAction(Icons.Outlined.Share, "Share", foreground, onClick = onShare)
            }
        }
        Box(Modifier.align(Alignment.TopEnd).padding(4.dp)) {
            IconButton(onClick = { menu = true }, modifier = Modifier.size(48.dp)) {
                Box(Modifier.size(30.dp).background(Color.Black.copy(alpha = .45f), RoundedCornerShape(15.dp)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.MoreHoriz, "Story menu", tint = Color.White, modifier = Modifier.size(20.dp))
                }
            }
            DropdownMenu(menu, onDismissRequest = { menu = false }) {
                DropdownMenuItem(text = { Text("Story details") }, onClick = { menu = false; onOpenMore() })
                onOpenSources?.let {
                    DropdownMenuItem(text = { Text("Related stories") }, onClick = { menu = false; it() })
                }
                DropdownMenuItem(text = { Text("Report article") }, onClick = { menu = false; onReport() })
                onNotInterested?.let {
                    DropdownMenuItem(text = { Text("Not interested") }, onClick = { menu = false; it() })
                }
            }
        }
    }
}

fun storyPhotoRequest(context: Context, url: String?, retry: Int): ImageRequest =
    ImageRequest.Builder(context).data(url).size(960, 720)
        .apply {
            if (retry > 0) networkCachePolicy(coil.request.CachePolicy.WRITE_ONLY)
        }.build()

@Composable
fun ExternalAiProviders(article: Article, customPrompt: String, master: String, enabled: List<String>, onSelected: () -> Unit) {
    val context = LocalContext.current
    Column {
        listOf(
            "ChatGPT" to "https://chatgpt.com/?q=",
            "Perplexity" to "https://www.perplexity.ai/search?q=",
            "Grok" to "https://grok.com/?q="
        ).filter { it.first in enabled }.forEach { (name, url) ->
            val logo = when (name) {
                "ChatGPT" -> R.drawable.provider_chatgpt
                "Perplexity" -> R.drawable.provider_perplexity
                else -> R.drawable.provider_grok
            }
            DropdownMenuItem(text = { Text(name) }, leadingIcon = {
                Icon(painterResource(logo), contentDescription = null, modifier = Modifier.size(22.dp))
            }, onClick = {
                onSelected()
                openExternalUrl(context, url + Uri.encode(buildStoryPrompt(context, article, customPrompt, master)))
            })
        }
    }
}

@Composable
fun AnalysisText(text: String, searchEntry: String? = null) {
    val context = LocalContext.current
    val linkPattern = remember { Regex("""\[([^]]+)]\((https?://[^\s)]+)\)|(https?://[^\s<>]+)""") }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (!searchEntry.isNullOrBlank()) SearchSuggestions(searchEntry)
        text.lineSequence().map { it.trim() }.filter(String::isNotBlank).forEach { line ->
            when {
                line.startsWith("```") -> Unit
                line.startsWith('#') -> Text(line.trimStart('#').trim(), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                line.startsWith('|') -> {
                    val parts = line.trim('|').split('|').map(String::trim)
                    if (parts.any { part -> part.any(Char::isLetterOrDigit) }) {
                        Row(Modifier.fillMaxWidth().background(QuickiesIntelligenceAccent.copy(alpha = .10f))) {
                            parts.forEach { part ->
                                Text(emphasis(part), Modifier.weight(1f).padding(6.dp), style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                    }
                }
                linkPattern.containsMatchIn(line) -> {
                    val matches = linkPattern.findAll(line).toList()
                    val remainder = linkPattern.replace(line, "").trim().trimStart('-', '*', '•').trim()
                    if (remainder.isNotBlank()) Text(emphasis(remainder))
                    matches.forEach { match ->
                        val url = match.groupValues[2].ifBlank { match.groupValues[3].trimEnd('.', ',', ')') }
                        val title = match.groupValues[1].ifBlank { Uri.parse(url).host ?: url }
                        Text(title, Modifier.clickable { openExternalUrl(context, url) }.heightIn(min = 48.dp).padding(vertical = 12.dp),
                            color = QuickiesIntelligenceAccent, fontWeight = FontWeight.SemiBold)
                    }
                }
                else -> Text(emphasis(line.removePrefix("> ").let { if (it.startsWith("- ")) "• " + it.drop(2) else it }))
            }
        }
    }
}

@Composable
private fun SearchSuggestions(html: String) {
    val context = LocalContext.current
    androidx.compose.ui.viewinterop.AndroidView(
        modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp, max = 110.dp),
        factory = {
            android.webkit.WebView(context).apply {
                settings.javaScriptEnabled = false
                settings.allowFileAccess = false
                settings.allowContentAccess = false
                settings.blockNetworkLoads = true
                isVerticalScrollBarEnabled = false
                webViewClient = object : android.webkit.WebViewClient() {
                    override fun shouldOverrideUrlLoading(
                        view: android.webkit.WebView,
                        request: android.webkit.WebResourceRequest
                    ): Boolean {
                        val uri = request.url
                        val host = uri.host.orEmpty()
                        if (request.isForMainFrame && request.hasGesture() && uri.scheme == "https" &&
                            (host == "google.com" || host.endsWith(".google.com"))) {
                            openExternalUrl(context, uri.toString())
                        }
                        return true
                    }
                }
                loadDataWithBaseURL("https://www.google.com", html, "text/html", "UTF-8", null)
            }
        },
        onRelease = { it.destroy() },
        update = {}
    )
}

private fun emphasis(line: String) = buildAnnotatedString {
    line.split("**").forEachIndexed { index, segment ->
        if (index % 2 == 0) append(segment)
        else withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(segment) }
    }
}

fun shareArticle(context: Context, article: Article) {
    val shareText = buildString {
        append(article.headline)
        append("\n")
        append(article.publisher)
        append(" — ")
        append(article.originalUrl)
    }
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_SUBJECT, article.headline)
        putExtra(Intent.EXTRA_TEXT, shareText)
    }
    context.startActivity(Intent.createChooser(intent, "Share story"))
}

fun openExternalUrl(context: Context, url: String) {
    val safeUrl = url.trim()
    if (!safeUrl.startsWith("http://") && !safeUrl.startsWith("https://")) return
    try {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(safeUrl))
        context.startActivity(intent)
    } catch (_: Exception) {
        // No browser installed
    }
}
