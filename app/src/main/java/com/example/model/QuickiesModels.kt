package com.example.model

import androidx.annotation.Keep
import com.google.firebase.Timestamp
import com.google.firebase.firestore.DocumentId
import com.google.firebase.firestore.IgnoreExtraProperties

object QuickiesConstants {
    val TOPIC_FILTERS = listOf(
        "My Feed",
        "Canada",
        "Politics",
        "Finance",
        "Sports",
        "Tech",
        "Climate",
        "Culture",
        "World"
    )

    val ARTICLE_CATEGORIES = listOf(
        "Canada",
        "Politics",
        "Finance",
        "Sports",
        "Tech",
        "Climate",
        "Culture",
        "World"
    )

    const val SKU_PLUS_MONTHLY = "ca.quickiesnews.plus.monthly"
    const val SKU_PLUS_ANNUAL = "ca.quickiesnews.plus.annual"
    const val BOOTSTRAPPED_ADMIN_EMAIL = "preetythakur1992@gmail.com"
    const val DEFAULT_CBC_CANADA_RSS = "https://www.cbc.ca/webfeed/rss/rss-canada"
}

enum class BottomTab {
    RADIO,
    NEWS,
    PROFILE
}

enum class StoryDetailOption {
    ALL_SOURCES,
    FREE_ARCHIVE,
    AI_PLUS,
    CHATGPT
}

sealed interface UiState<out T> {
    data object Loading : UiState<Nothing>
    data class Success<T>(val data: T) : UiState<T>
    data class Error(val message: String) : UiState<Nothing>
}

sealed interface AiExplainState {
    data object Idle : AiExplainState
    data object Loading : AiExplainState
    data class Streaming(val text: String) : AiExplainState
    data class Success(val text: String, val searchEntry: String? = null) : AiExplainState
    data class Error(val message: String) : AiExplainState
}

@Keep
@IgnoreExtraProperties
data class Article(
    @DocumentId val id: String = "",
    val headline: String = "",
    val summary: String = "",
    val category: String = "Canada",
    val publisher: String = "",
    val author: String? = null,
    val creditText: String? = null,
    val originalUrl: String = "",
    val canonicalHash: String = "",
    val imageUrl: String? = null,
    val showImage: Boolean = true,
    val feedId: String? = null,
    val status: String = "review",
    val sponsored: Boolean = false,
    val publishedAtIso: String = "",
    val publishedAtMs: Long = 0L,
    val createdAt: Timestamp? = null,
    val updatedAt: Timestamp? = null,
    val localPreview: Boolean = false,
    val sponsorPriority: Long = 0
)

@Keep
@IgnoreExtraProperties
data class RssFeed(
    @DocumentId val id: String = "",
    val name: String = "",
    val url: String = "",
    val category: String = "Canada",
    val publishMode: String = "review",
    val enabled: Boolean = true,
    val showImages: Boolean = true,
    val creditText: String? = null,
    val importedCount: Long = 0L,
    val lastRefreshAtMs: Long? = null,
    val lastSuccessAtMs: Long? = null,
    val lastError: String? = null,
    val createdAt: Timestamp? = null,
    val updatedAt: Timestamp? = null
)

@Keep
@IgnoreExtraProperties
data class AppConfig(
    @DocumentId val id: String = "editorial",
    val aiPlusEnabled: Boolean = true,
    val masterPrompt: String = "",
    val masterPromptVersion: Long = 1,
    val adsEnabled: Boolean = true,
    val adFrequency: Long = 6,
    val researchMaxArticles: Long = 40,
    val engagementEnabled: Boolean = false,
    val activeRefreshMinutes: Long = 15,
    val backgroundRefreshMinutes: Long = 60,
    val articleLimit: Long = 2000,
    val myFeedLimit: Long = 500,
    val retentionHours: Long = 72,
    val imageCacheMb: Long = 150,
    val clusterStories: Boolean = true,
    val detectDuplicates: Boolean = true,
    val freshnessWeight: Double = .35,
    val interestWeight: Double = .30,
    val importanceWeight: Double = .20,
    val unreadWeight: Double = .10,
    val discoveryWeight: Double = .05,
    val externalAiProviders: List<String> = listOf("ChatGPT", "Perplexity", "Grok"),
    val cloudBookmarksFuture: Boolean = false,
    val dailyAiLimit: Long = 10L,
    val sponsorshipsEnabled: Boolean = false,
    val sponsorLabel: String? = "Sponsored",
    val updatedAt: Timestamp? = null
)

@Keep
@IgnoreExtraProperties
data class UserProfile(
    @DocumentId val id: String = "",
    val userId: String = "",
    val displayName: String? = null,
    val darkCardTheme: Boolean = false,
    val plusPlan: String = "free",
    val dailyAiDate: String = "",
    val dailyAiUsed: Long = 0L,
    val createdAt: Timestamp? = null,
    val updatedAt: Timestamp? = null
)

@Keep
@IgnoreExtraProperties
data class SavedArticle(
    @DocumentId val id: String = "",
    val userId: String = "",
    val articleId: String = "",
    val headline: String = "",
    val summary: String = "",
    val category: String = "Canada",
    val publisher: String = "",
    val author: String? = null,
    val creditText: String? = null,
    val originalUrl: String = "",
    val imageUrl: String? = null,
    val showImage: Boolean = true,
    val publishedAtIso: String = "",
    val publishedAtMs: Long = 0L,
    val createdAt: Timestamp? = null
)

@Keep
@IgnoreExtraProperties
data class FavoriteStation(
    @DocumentId val id: String = "",
    val userId: String = "",
    val stationUuid: String = "",
    val name: String = "",
    val streamUrl: String = "",
    val country: String = "Canada",
    val state: String? = null,
    val tags: String? = null,
    val favicon: String? = null,
    val codec: String? = null,
    val bitrate: Long = 0L,
    val createdAt: Timestamp? = null
)

data class RadioStation(
    val stationUuid: String,
    val name: String,
    val streamUrl: String,
    val country: String,
    val state: String = "",
    val tags: String = "",
    val favicon: String = "",
    val codec: String = "",
    val bitrate: Int = 0,
    val language: String = "",
    val reliability: Int = 0,
    val sourceWebsite: String = ""
)

fun SavedArticle.toArticle(): Article = Article(
    id = articleId,
    headline = headline,
    summary = summary,
    category = category,
    publisher = publisher,
    author = author,
    creditText = creditText,
    originalUrl = originalUrl,
    canonicalHash = articleId,
    imageUrl = imageUrl,
    showImage = showImage,
    status = "published",
    sponsored = false,
    publishedAtIso = publishedAtIso,
    publishedAtMs = publishedAtMs,
    createdAt = createdAt
)

fun FavoriteStation.toRadioStation(): RadioStation = RadioStation(
    stationUuid = stationUuid,
    name = name,
    streamUrl = streamUrl,
    country = country,
    state = state.orEmpty(),
    tags = tags.orEmpty(),
    favicon = favicon.orEmpty(),
    codec = codec.orEmpty(),
    bitrate = bitrate.toInt()
)

object LocalCanadianPreviewSamples {
    fun sampleStories(): List<Article> {
        val now = System.currentTimeMillis()
        return listOf(
            Article(
                id = "preview_ca_1",
                headline = "Provincial energy ministers agree on interprovincial clean power corridor study",
                summary = "Energy leaders from Ontario, Quebec, and Atlantic Canada signed a joint mandate to map new high-voltage transmission links aimed at lowering winter peak costs and stabilizing regional hydro and wind supply.",
                category = "Canada",
                publisher = "Quickies Local Preview · CBC Style",
                author = "Ottawa Bureau",
                creditText = "Local preview card — connect & approve live RSS feeds in Editorial Admin",
                originalUrl = "https://www.cbc.ca/news/canada",
                canonicalHash = "preview_ca_1",
                imageUrl = null,
                showImage = false,
                status = "published",
                sponsored = false,
                publishedAtIso = "2026-12-02T21:35:00Z",
                publishedAtMs = now - 25 * 60_000L,
                localPreview = true
            ),
            Article(
                id = "preview_ca_2",
                headline = "Bank of Canada watchers weigh softer shelter inflation against resilient hiring",
                summary = "Economists in Toronto and Montreal say slowing rent growth and steady core retail demand point to a measured policy path heading into the first quarter of next year.",
                category = "Finance",
                publisher = "Quickies Local Preview · Financial Desk",
                author = "Claire Tremblay",
                creditText = "Local preview card — live Firestore starts empty until feeds are approved",
                originalUrl = "https://www.cbc.ca/news/business",
                canonicalHash = "preview_ca_2",
                imageUrl = null,
                showImage = false,
                status = "published",
                sponsored = false,
                publishedAtIso = "2026-12-02T20:45:00Z",
                publishedAtMs = now - 75 * 60_000L,
                localPreview = true
            ),
            Article(
                id = "preview_ca_3",
                headline = "Arctic research icebreaker completes autumn mapping run through Northwest Passage",
                summary = "Marine scientists aboard the Canadian Coast Guard vessel recorded updated sea-ice thickness profiles and coastal bathymetry to improve northern shipping safety and community resupply planning.",
                category = "Climate",
                publisher = "Quickies Local Preview · North Desk",
                author = "Nadia Ouellet",
                creditText = "Local preview card — approve live RSS stories to replace preview cards",
                originalUrl = "https://www.cbc.ca/news/canada/north",
                canonicalHash = "preview_ca_3",
                imageUrl = null,
                showImage = false,
                status = "published",
                sponsored = false,
                publishedAtIso = "2026-12-02T19:20:00Z",
                publishedAtMs = now - 160 * 60_000L,
                localPreview = true
            )
        )
    }
}
