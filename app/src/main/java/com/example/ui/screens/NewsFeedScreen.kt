package com.example.ui.screens

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.ExperimentalFoundationApi
import com.example.model.NewsRegion
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerDefaults
import androidx.compose.foundation.pager.PagerSnapDistance
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CloudOff
import androidx.compose.material.icons.outlined.Newspaper
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import com.example.ui.components.NewsFeedItem
import com.example.ui.components.NativeAdvertisementCard
import com.example.ui.components.adInsertionAnchors
import com.example.ui.components.loadNativeFeedAd
import com.google.android.gms.ads.nativead.NativeAd
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import coil.imageLoader
import coil.request.SuccessResult
import coil.request.ErrorResult
import com.example.ui.components.storyPhotoRequest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.data.rss.StoryCluster
import com.example.model.Article
import com.example.model.StoryDetailOption
import com.example.model.UiState
import com.example.ui.components.StoryReadingCard
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import kotlin.math.abs

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun NewsFeedScreen(
    clustersByCategoryState: UiState<Map<String, List<StoryCluster>>>,
    topics: List<String>,
    selectedCategory: String,
    localRegionName: String?,
    onChooseRegion: () -> Unit,
    darkCardTheme: Boolean,
    savedArticleIds: Set<String>,
    offlineMode: Boolean,
    adEnabled: Boolean,
    adFrequency: Int,
    sponsoredCards: List<Article> = emptyList(),
    customPrompt: String,
    masterPrompt: String,
    providers: List<String>,
    hiddenArticles: Set<String>,
    onSignal: (Article, String) -> Unit,
    onSelectCategory: (String) -> Unit,
    onRefreshFeed: () -> Unit,
    onOpenRefreshEntry: () -> Unit,
    onNearEnd: () -> Unit,
    onToggleSave: (Article) -> Unit,
    onOpenDetails: (StoryCluster, StoryDetailOption?) -> Unit,
    modifier: Modifier = Modifier,
    dailyPage: (@Composable (Boolean, (() -> Unit)?, (StoryCluster) -> Unit) -> Unit)? = null
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val photos = remember { mutableStateMapOf<String, Boolean>() }
    val initialTopicIndex = topics.indexOf(selectedCategory).coerceAtLeast(0)
    val horizontalPagerState = key(topics) {
        rememberPagerState(initialPage = initialTopicIndex, pageCount = { topics.size })
    }
    val categoryListState = rememberLazyListState()
    var localArticleTarget by remember { mutableStateOf<StoryCluster?>(null) }

    // Sync HorizontalPager swipes -> selectedCategory & auto-scroll top category tab bar
    LaunchedEffect(horizontalPagerState, horizontalPagerState.settledPage) {
        val currentTopic = topics[horizontalPagerState.settledPage]
        if (currentTopic != selectedCategory) {
            onSelectCategory(currentTopic)
        }
    }
    LaunchedEffect(horizontalPagerState, horizontalPagerState.currentPage) {
        categoryListState.animateScrollToItem(
            index = horizontalPagerState.currentPage,
            scrollOffset = -120
        )
    }

    // Sync external selectedCategory changes (e.g. "Show My Feed" button) -> HorizontalPager
    LaunchedEffect(horizontalPagerState, selectedCategory) {
        val targetIndex = topics.indexOf(selectedCategory)
        if (targetIndex >= 0 && targetIndex != horizontalPagerState.currentPage) {
            horizontalPagerState.animateScrollToPage(targetIndex)
        }
    }

    // Fast, responsive fling behavior for horizontal category swiping
    val horizontalFling = PagerDefaults.flingBehavior(
        state = horizontalPagerState,
        pagerSnapDistance = PagerSnapDistance.atMost(1),
        snapPositionalThreshold = 0.20f,
        snapAnimationSpec = spring(
            dampingRatio = Spring.DampingRatioNoBouncy,
            stiffness = Spring.StiffnessMedium
        )
    )

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(QuickiesChromeBlack)
    ) {
        // CLEAN TRUE AMOLED (#000000) TOP BAR: ONLY horizontally scrollable category tabs
        LazyRow(
            state = categoryListState,
            contentPadding = PaddingValues(horizontal = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .background(QuickiesChromeBlack)
                .padding(vertical = 2.dp)
                .testTag("category_tabs_bar")
        ) {
            itemsIndexed(topics, key = { _, topic -> topic }) { index, topic ->
                val distance = abs(index - horizontalPagerState.currentPage - horizontalPagerState.currentPageOffsetFraction)
                val emphasis = 1f - distance.coerceIn(0f, 1f)
                Row(
                    modifier = Modifier
                        .minimumInteractiveComponentSize()
                        .combinedClickable(
                            onLongClickLabel = if (topic == "Local") "Change local news region" else null,
                            onLongClick = if (topic == "Local") onChooseRegion else null,
                            onClick = {
                                onSelectCategory(topic)
                                if (topic == "Local" && localRegionName == null) onChooseRegion()
                            }
                        )
                        .testTag("topic_filter_${topic.lowercase().replace(" ", "_")}")
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = if (topic == "Local") localRegionName ?: topic else NewsRegion.fromTopic(topic)?.tabLabel ?: topic,
                        style = MaterialTheme.typography.titleSmall.copy(
                            fontSize = 14.5.sp,
                            color = lerp(Color(0xFF9EA6B2), Color(0xFFFF4D57), emphasis),
                            fontWeight = FontWeight.Medium
                        )
                    )
                }
            }
        }

        if (offlineMode) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(QuickiesChromeSurface)
                    .padding(horizontal = 14.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.Outlined.CloudOff,
                    contentDescription = "Offline cache indicator",
                    tint = MapleCrimson,
                    modifier = Modifier.size(15.dp)
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "Offline mode — reading cached Quickies feed",
                    style = MaterialTheme.typography.labelSmall.copy(color = QuickiesChromeMuted)
                )
            }
        }

        // HorizontalPager synced with top category tabs: swipe left/right anywhere to switch categories
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .background(QuickiesChromeBlack)
        ) {
            when (clustersByCategoryState) {
                is UiState.Loading -> {
                    if (selectedCategory == "My Feed" && dailyPage != null) dailyPage(true, null) {} else Column(
                        modifier = Modifier.fillMaxSize(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        CircularProgressIndicator(color = MapleCrimson)
                        Spacer(modifier = Modifier.height(14.dp))
                        Text(
                            text = "Fetching & grouping live RSS news…",
                            style = MaterialTheme.typography.bodySmall.copy(color = QuickiesChromeMuted)
                        )
                    }
                }
                is UiState.Error -> {
                    if (selectedCategory == "My Feed" && dailyPage != null) dailyPage(true, null) {} else Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(28.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Newspaper,
                            contentDescription = null,
                            tint = QuickiesChromeMuted,
                            modifier = Modifier.size(44.dp)
                        )
                        Spacer(modifier = Modifier.height(12.dp))
                        Text(
                            text = clustersByCategoryState.message,
                            style = MaterialTheme.typography.bodyMedium.copy(color = QuickiesChromeMuted)
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        TextButton(onClick = { photos.clear(); onRefreshFeed() }) {
                            Text("Retry Live Feeds", color = MapleCrimson)
                        }
                    }
                }
                is UiState.Success -> {
                    val map = clustersByCategoryState.data
                    HorizontalPager(
                        state = horizontalPagerState,
                        beyondViewportPageCount = 1,
                        flingBehavior = horizontalFling,
                        key = { idx -> topics[idx] },
                        modifier = Modifier
                            .fillMaxSize()
                            .testTag("news_category_horizontal_pager")
                    ) { topicPage ->
                        val topic = topics[topicPage]
                        val daily = dailyPage?.takeIf { topic == "My Feed" }
                        val clusters = map[topic].orEmpty().filter { cluster ->
                            cluster.leadArticle.id !in hiddenArticles
                        }.mapNotNull { cluster ->
                            val lead = cluster.leadArticle
                            val valid = cluster.allArticles.filter { article ->
                                article.id !in hiddenArticles && photos[article.imageUrl] != false
                            }
                            when {
                                lead in valid -> cluster.copy(relatedSources = valid.filterNot { it.id == lead.id })
                                valid.isNotEmpty() -> cluster.copy(leadArticle = valid.first(), relatedSources = valid.drop(1))
                                else -> null
                            }
                        }


                        Column(Modifier.fillMaxSize()) {
                        Box(Modifier.weight(1f)) {
                        if (clusters.isEmpty() && daily == null) {
                            Column(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .padding(28.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Outlined.Newspaper,
                                    contentDescription = null,
                                    tint = QuickiesChromeMuted,
                                    modifier = Modifier.size(44.dp)
                                )
                                Spacer(modifier = Modifier.height(12.dp))
                                Text(
                                    text = if (topic == "Local" && localRegionName == null) "Local news" else if (topic == "Local" || NewsRegion.fromTopic(topic) != null) "No local stories available" else "No stories in " + topic + " yet",
                                    style = MaterialTheme.typography.headlineSmall.copy(color = QuickiesChromeOnPrimary)
                                )
                                Spacer(modifier = Modifier.height(6.dp))
                                Text(
                                    text = if (topic == "Local") if (localRegionName == null) "Find stories near you in Canada and the U.S." else "Check back for more stories from this region." else "Swipe left or right for another topic, or refresh feeds.",
                                    style = MaterialTheme.typography.bodyMedium.copy(color = QuickiesChromeMuted)
                                )
                                Spacer(modifier = Modifier.height(12.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    TextButton(onClick = { onSelectCategory("My Feed") }) {
                                        Text("Show My Feed", color = MapleCrimson)
                                    }
                                    if (topic == "Local" && localRegionName == null) {
                                        androidx.compose.material3.Button(onClick = onChooseRegion) { Text("Choose a region") }
                                    } else TextButton(onClick = onRefreshFeed) {
                                        Text("Refresh", color = QuickiesChromeOnPrimary)
                                    }
                                }
                            }
                        } else {
                            // Snappy, ultra-responsive VerticalPager: short flick immediately snaps next/previous card
                            val ads = remember(topic, adEnabled) { mutableStateMapOf<String, NativeAd>() }
                            val attempted = remember(topic, adEnabled) { mutableStateMapOf<String, Boolean>() }
                            DisposableEffect(ads) { onDispose { ads.values.forEach(NativeAd::destroy) } }
                            val anchors = adInsertionAnchors(clusters.map { it.clusterId }, adFrequency)
                            val sponsoredSlots = anchors.zip(sponsoredCards).toMap()
                            val items = buildList {
                                if (daily != null) add(NewsFeedItem.Daily)
                                for (cluster in clusters) {
                                    add(NewsFeedItem.Editorial(cluster))
                                    val sponsor = sponsoredSlots[cluster.clusterId]?.takeUnless { adEnabled && cluster.clusterId in ads }
                                    if (sponsor != null) add(NewsFeedItem.Sponsored(cluster.clusterId, sponsor))
                                    else if (adEnabled) {
                                        ads[cluster.clusterId]?.let { add(NewsFeedItem.Advertisement(cluster.clusterId, it)) }
                                    }
                                }
                            }
                            val verticalPagerState = rememberPagerState(pageCount = { items.size })
                            val target = if (topic == "Local") localArticleTarget else null
                            val targetPage = if (target == null) -1 else items.indexOfFirst { item ->
                                item is NewsFeedItem.Editorial && (item.story.clusterId == target.clusterId ||
                                    item.story.allArticles.any { it.id == target.leadArticle.id })
                            }
                            LaunchedEffect(target, targetPage, horizontalPagerState.settledPage) {
                                if (target != null && horizontalPagerState.settledPage == topicPage) {
                                    if (targetPage >= 0) verticalPagerState.scrollToPage(targetPage)
                                    localArticleTarget = null
                                }
                            }
                            val pageKey = when (val item = items.getOrNull(verticalPagerState.settledPage)) {
                                is NewsFeedItem.Editorial -> item.story.clusterId
                                is NewsFeedItem.Advertisement -> item.afterStory
                                is NewsFeedItem.Sponsored -> item.afterStory
                                NewsFeedItem.Daily, null -> ""
                            }
                            val storyIndex = clusters.indexOfFirst { it.clusterId == pageKey }
                            LaunchedEffect(storyIndex, clusters.size, topicPage == horizontalPagerState.settledPage) {
                                if (topicPage == horizontalPagerState.settledPage &&
                                    storyIndex >= (clusters.size - 3).coerceAtLeast(0)) onNearEnd()
                            }
                            val positions = remember(clusters) {
                                clusters.mapIndexed { index, story -> story.clusterId to index }.toMap()
                            }
                            val active = topicPage == horizontalPagerState.settledPage
                            val latestItems by rememberUpdatedState(items)
                            val latestPositions by rememberUpdatedState(positions)
                            val progress = if (storyIndex < 0) 0 else storyIndex
                            val candidates = anchors.filter { key ->
                                val distance = positions.getValue(key) - progress
                                distance in 1..maxOf(6, adFrequency) && key !in sponsoredSlots
                            }
                            val latestCandidates by rememberUpdatedState(candidates)
                            LaunchedEffect(topic, ads, active) {
                                if (!active || !adEnabled) return@LaunchedEffect
                                while (true) {
                                    val slot = snapshotFlow {
                                        latestCandidates.firstOrNull { it !in attempted && it !in ads }
                                    }.first { it != null } ?: continue
                                    // Keep one request in flight as the user swipes. Publish only into an upcoming slot
                                    // after the pager settles, so an ad can never replace the current page.
                                    val ad = withTimeoutOrNull(15_000L) { loadNativeFeedAd(context) }
                                        ?: run {
                                            delay(1_200)
                                            withTimeoutOrNull(12_000L) { loadNativeFeedAd(context) }
                                        }
                                    attempted[slot] = true
                                    if (ad == null) continue
                                    try {
                                        snapshotFlow { verticalPagerState.isScrollInProgress }.first { !it }
                                        val settled = latestItems.getOrNull(verticalPagerState.settledPage)
                                        val current = when (settled) {
                                            is NewsFeedItem.Editorial -> latestPositions[settled.story.clusterId] ?: -1
                                            is NewsFeedItem.Advertisement -> latestPositions[settled.afterStory] ?: -1
                                            is NewsFeedItem.Sponsored -> latestPositions[settled.afterStory] ?: -1
                                            else -> -1
                                        }
                                        if (slot in latestCandidates && (latestPositions[slot] ?: -1) > current) {
                                            if (ads.size >= 3) {
                                                val distant = ads.keys.firstOrNull {
                                                    val distance = (latestPositions[it] ?: -100) - current
                                                    distance < -3 || distance > 7
                                                }
                                                if (distant != null) {
                                                    ads.remove(distant)?.destroy()
                                                    attempted.remove(distant)
                                                }
                                            }
                                            if (ads.size < 3) ads[slot] = ad
                                        }
                                    } finally {
                                        if (ads[slot] !== ad) ad.destroy()
                                    }
                                }
                            }
                            val pagerScope = rememberCoroutineScope()
                            val snappyVerticalFling = PagerDefaults.flingBehavior(
                                state = verticalPagerState,
                                pagerSnapDistance = PagerSnapDistance.atMost(1),
                                snapPositionalThreshold = 0.12f,
                                snapAnimationSpec = spring(
                                    dampingRatio = Spring.DampingRatioNoBouncy,
                                    stiffness = Spring.StiffnessMedium
                                )
                            )

                            FeedEdgeEffect(verticalPagerState, items.lastOrNull()?.key, onOpenRefreshEntry) {
                                VerticalPager(
                                    state = verticalPagerState,
                                    beyondViewportPageCount = 1,
                                    flingBehavior = snappyVerticalFling,
                                    key = { idx -> items[idx].key },
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .testTag("news_vertical_pager")
                                ) { page ->
                                    val item = items.getOrNull(page) ?: return@VerticalPager
                                    if (item == NewsFeedItem.Daily) {
                                        val navigate: (() -> Unit)? = if (items.size > 1) {
                                            { pagerScope.launch { verticalPagerState.animateScrollToPage(1) } }
                                        } else null
                                        daily?.invoke(
                                            topicPage == horizontalPagerState.settledPage && page == verticalPagerState.settledPage,
                                            navigate,
                                            { story ->
                                                localArticleTarget = story
                                                horizontalPagerState.requestScrollToPage(topics.indexOf("Local"))
                                                onSelectCategory("Local")
                                            }
                                        )
                                        return@VerticalPager
                                    }
                                    if (item is NewsFeedItem.Advertisement) {
                                        NativeAdvertisementCard(item.ad, darkCardTheme, Modifier.testTag("news_native_ad"))
                                        return@VerticalPager
                                    }
                                    if (item is NewsFeedItem.Sponsored) {
                                        StoryReadingCard(StoryCluster(item.key, item.article), darkCardTheme, false,
                                            onToggleSave = {}, onOpenDetails = {}, enabledProviders = emptyList(), sponsoredCard = true)
                                        return@VerticalPager
                                    }
                                    val cluster = (item as NewsFeedItem.Editorial).story
                                    val lead = cluster.leadArticle
                                    val isSaved = lead.id in savedArticleIds || lead.originalUrl in savedArticleIds
                                    val image = lead.imageUrl
                                    LaunchedEffect(image) {
                                        if (image != null && photos[image] == null) {
                                            val first = context.imageLoader.execute(storyPhotoRequest(context, image, 0))
                                            val loaded = if (first is ErrorResult) {
                                                delay(250)
                                                context.imageLoader.execute(storyPhotoRequest(context, image, 1))
                                            } else first
                                            val drawable = (loaded as? SuccessResult)?.drawable
                                            photos[image] = drawable != null && drawable.intrinsicWidth >= 160 &&
                                                drawable.intrinsicHeight >= 100
                                        }
                                    }
                                    if (image != null && photos[image] == true) {
                                        val signal by rememberUpdatedState(onSignal)
                                        val visible = topicPage == horizontalPagerState.settledPage &&
                                            page == verticalPagerState.settledPage && !verticalPagerState.isScrollInProgress
                                        LaunchedEffect(lead.id, visible, lifecycle) {
                                            if (!visible) return@LaunchedEffect
                                            var started = 0L
                                            var activeMs = 0L
                                            try {
                                                lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                                                    started = android.os.SystemClock.elapsedRealtime()
                                                    try {
                                                        delay((10_000 - activeMs).coerceAtLeast(0))
                                                        signal(lead, "view")
                                                        delay((20_000 - activeMs - (android.os.SystemClock.elapsedRealtime() - started)).coerceAtLeast(0))
                                                        signal(lead, "read20")
                                                    } finally {
                                                        activeMs += android.os.SystemClock.elapsedRealtime() - started
                                                    }
                                                }
                                            } finally {
                                                if (activeMs in 1..1_999) signal(lead, "skip")
                                            }
                                        }
                                        StoryReadingCard(
                                            cluster = cluster,
                                            animateAi = visible && !horizontalPagerState.isScrollInProgress,
                                            darkCard = darkCardTheme,
                                            isSaved = isSaved,
                                            customPrompt = customPrompt,
                                            masterPrompt = masterPrompt,
                                            enabledProviders = providers,
                                            onReadOriginal = { onSignal(lead, "original") },
                                            onShare = { onSignal(lead, "share") },
                                            onNotInterested = { onSignal(lead, "hide") },
                                            onToggleSave = { onToggleSave(lead) },
                                            onOpenDetails = { onOpenDetails(cluster, null) },
                                            onOpenAllSources = { onOpenDetails(cluster, StoryDetailOption.ALL_SOURCES) }
                                        )
                                    } else {
                                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                            CircularProgressIndicator(color = MapleCrimson)
                                        }
                                    }
                                }
                            }
                        }
                        }
                        }
                    }
                }
            }
        }
    }
}
