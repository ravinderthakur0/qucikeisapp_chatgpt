package com.example.model

import com.example.data.rss.PublicRssSource
import com.example.data.rss.validPhotoUrl

internal data class BetaSettings(
    val editorial: AppConfig,
    val sources: List<PublicRssSource>,
    val ai: Map<String, Any>
)

internal fun publicEditorial(config: AppConfig): Map<String, Any> = mapOf(
    "adsEnabled" to config.adsEnabled, "adFrequency" to config.adFrequency, "engagementEnabled" to config.engagementEnabled,
    "researchMaxArticles" to config.researchMaxArticles, "sponsorshipsEnabled" to config.sponsorshipsEnabled,
    "activeRefreshMinutes" to config.activeRefreshMinutes, "backgroundRefreshMinutes" to config.backgroundRefreshMinutes,
    "articleLimit" to config.articleLimit, "myFeedLimit" to config.myFeedLimit, "retentionHours" to config.retentionHours,
    "imageCacheMb" to config.imageCacheMb, "clusterStories" to config.clusterStories, "detectDuplicates" to config.detectDuplicates,
    "freshnessWeight" to config.freshnessWeight, "interestWeight" to config.interestWeight,
    "importanceWeight" to config.importanceWeight, "unreadWeight" to config.unreadWeight,
    "discoveryWeight" to config.discoveryWeight, "externalAiProviders" to config.externalAiProviders,
    "cloudBookmarksFuture" to config.cloudBookmarksFuture, "aiPlusEnabled" to config.aiPlusEnabled,
    "masterPrompt" to config.masterPrompt, "masterPromptVersion" to config.masterPromptVersion
)

internal fun readPublicEditorial(read: (String) -> Any?): AppConfig {
    fun number(key: String, fallback: Long, min: Long, max: Long) =
        (read(key) as? Number)?.toLong()?.coerceIn(min, max) ?: fallback
    fun flag(key: String, fallback: Boolean) = read(key) as? Boolean ?: fallback
    fun weight(key: String, default: Double) = (read(key) as? Number)?.toDouble()
        ?.takeIf(Double::isFinite)?.coerceIn(0.0, 1.0) ?: default
    return AppConfig(
        adsEnabled = flag("adsEnabled", true), adFrequency = number("adFrequency", 6, 3, 30),
        engagementEnabled = flag("engagementEnabled", false),
        sponsorshipsEnabled = flag("sponsorshipsEnabled", false),
        researchMaxArticles = number("researchMaxArticles", 40, 5, 50),
        activeRefreshMinutes = number("activeRefreshMinutes", 15, 5, 120),
        backgroundRefreshMinutes = number("backgroundRefreshMinutes", 60, 15, 1440),
        articleLimit = number("articleLimit", 2000, 100, 5000), myFeedLimit = number("myFeedLimit", 500, 20, 1000),
        retentionHours = number("retentionHours", 72, 24, 336), imageCacheMb = number("imageCacheMb", 150, 50, 300),
        clusterStories = flag("clusterStories", true), detectDuplicates = flag("detectDuplicates", true),
        freshnessWeight = weight("freshnessWeight", .35), interestWeight = weight("interestWeight", .30),
        importanceWeight = weight("importanceWeight", .20), unreadWeight = weight("unreadWeight", .10),
        discoveryWeight = weight("discoveryWeight", .05),
        externalAiProviders = (read("externalAiProviders") as? List<*>)?.filterIsInstance<String>()
            ?.filter { it in setOf("ChatGPT", "Perplexity", "Grok") }?.distinct() ?: AppConfig().externalAiProviders,
        cloudBookmarksFuture = flag("cloudBookmarksFuture", false), aiPlusEnabled = flag("aiPlusEnabled", true),
        masterPrompt = (read("masterPrompt") as? String)?.take(6_000).orEmpty(),
        masterPromptVersion = number("masterPromptVersion", 1, 1, 10_000)
    )
}

internal val defaultBackendAi: Map<String, Any> = linkedMapOf(
    "enabled" to false, "billingMode" to "FREE_BETA", "grounding" to true, "primaryProvider" to "gemini",
    "primaryModel" to "gemini-3.5-flash-lite", "fallbackProvider" to "gemini",
    "fallbackModel" to "gemini-3.6-flash", "maxOutputTokens" to 2600L, "timeoutMs" to 18000L,
    "retryLimit" to 1L, "dailyUserQuota" to 5L, "globalDailySpendMicros" to 0L, "masterPromptVersion" to 1L,
    "masterPrompt" to ""
)

internal fun sanitizeRssSource(source: PublicRssSource): PublicRssSource? {
    val url = validPhotoUrl(source.url)?.takeIf { it.length <= 1000 } ?: return null
    val publisher = source.publisher.trim().take(120).ifEmpty { return null }
    return source.copy(url = url, publisher = publisher, region = source.region.trim().ifEmpty { "Canada" }.take(80),
        creditText = "Source: $publisher", priority = source.priority.coerceIn(0, 100))
}
