package com.example.data.rss

import com.example.model.Article
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

data class FeedRefreshProgress(
    val completed: Int = 0,
    val total: Int = 0,
    val newArticles: Int = 0,
    val failed: Int = 0,
    val running: Boolean = true
) {
    val fraction: Float get() = if (total == 0) 0f else completed.toFloat() / total
}

data class PublicRssSource(
    val id: String,
    val publisher: String,
    val url: String,
    val defaultCategory: String,
    val creditText: String,
    val region: String = "Canada",
    val priority: Int = 50,
    val enabled: Boolean = true,
    val city: String? = null
)

class PublicRssFeedService(
    private val parser: RssFeedParser = RssFeedParser(),
    private val bundledCatalogue: Map<String, List<PublicRssSource>> = emptyMap()
) {
    val defaultSources = listOf(
        PublicRssSource(
            id = "cbc_canada",
            publisher = "CBC Canada",
            url = "https://www.cbc.ca/webfeed/rss/rss-canada",
            defaultCategory = "Canada",
            creditText = "Source: CBC News Canada"
        ),
        PublicRssSource(
            id = "cbc_politics",
            publisher = "CBC Politics",
            url = "https://www.cbc.ca/webfeed/rss/rss-politics",
            defaultCategory = "Politics",
            creditText = "Source: CBC Politics"
        ),
        PublicRssSource(
            id = "cbc_business",
            publisher = "CBC Business",
            url = "https://www.cbc.ca/webfeed/rss/rss-business",
            defaultCategory = "Finance",
            creditText = "Source: CBC Business"
        ),
        PublicRssSource(
            id = "cbc_sports",
            publisher = "CBC Sports",
            url = "https://www.cbc.ca/webfeed/rss/rss-sports",
            defaultCategory = "Sports",
            creditText = "Source: CBC Sports"
        ),
        PublicRssSource(
            id = "cbc_tech",
            publisher = "CBC Tech",
            url = "https://www.cbc.ca/webfeed/rss/rss-technology",
            defaultCategory = "Tech",
            creditText = "Source: CBC Technology"
        ),
        PublicRssSource(
            id = "global_news",
            publisher = "Global News",
            url = "https://globalnews.ca/canada/feed/",
            defaultCategory = "Canada",
            creditText = "Source: Global News Canada"
        )
    )

    fun bundledSources(region: com.example.model.NewsRegion?): List<PublicRssSource> =
        if (region == null) defaultSources + bundledCatalogue[""].orEmpty() else bundledCatalogue[region.key].orEmpty()

    suspend fun fetchLiveMultiSourceFeed(
        sources: List<PublicRssSource>,
        knownImages: Set<String> = emptySet(),
        validators: (PublicRssSource) -> Pair<String?, String?>,
        onSourceComplete: (PublicRssSource, Boolean, List<Article>) -> Unit,
        storeResponse: suspend (PublicRssSource, RssFetchResult, List<Article>) -> Unit
    ): Boolean = coroutineScope {
        val permits = Semaphore(4)
        val publishing = Mutex()
        sources.map { source ->
            async {
                val op = com.example.diagnostics.Diagnostics.id()
                val start = android.os.SystemClock.elapsedRealtime()
                com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "PublicRssFeedService.fetch",
                    "fetch source=${source.id} origin=${com.example.diagnostics.Diagnostics.url(source.url)}", op)
                try {
                    permits.withPermit {
                        val (etag, modified) = validators(source)
                        val result = parser.fetchAndParse(source.url, etag, modified, op, knownImages)
                        val articles = result.items.take(150).map { item ->
                            val autoCategory = RssCategorizer.classify(
                            headline = item.headline,
                            summary = item.summary,
                            rawCategories = item.categories,
                            feedDefaultCategory = source.defaultCategory
                        )
                        Article(
                            id = if (source.id.startsWith("local-")) source.id + "-" + item.canonicalHash else item.canonicalHash,
                            headline = item.headline,
                            summary = item.summary,
                            category = autoCategory,
                            publisher = source.publisher,
                            author = item.author,
                            creditText = source.creditText,
                            originalUrl = item.originalUrl,
                            canonicalHash = item.canonicalHash,
                            imageUrl = item.imageUrl,
                            showImage = !item.imageUrl.isNullOrBlank(),
                            feedId = source.id,
                            status = "published",
                            sponsored = false,
                            publishedAtIso = item.publishedAtIso,
                            publishedAtMs = item.publishedAtMs,
                            localPreview = false
                        )
                    }
                        storeResponse(source, result, articles)
                        com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "PublicRssFeedService.storeResponse",
                            "source=${source.id} unchanged=${result.unchanged} parsed=${result.items.size} queued=${articles.size} missingSummary=${articles.count { it.summary.isBlank() }} missingImage=${articles.count { it.imageUrl.isNullOrBlank() }} durationMs=${android.os.SystemClock.elapsedRealtime() - start}", op)
                        publishing.withLock { onSourceComplete(source, !result.retryPending, articles) }
                        true
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (failure: Exception) {
                    com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "PublicRssFeedService.fetch",
                        "failed source=${source.id} reason=${failure.message}", op, failure)
                    publishing.withLock { onSourceComplete(source, false, emptyList()) }
                    false
                }
            }
        }.awaitAll().any { it }
    }
}
