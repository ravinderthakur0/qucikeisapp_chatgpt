package com.example.data.rss

import com.example.model.Article
import java.util.Locale
import kotlin.math.abs
import kotlin.math.min

/**
 * Represents a deduplicated news event.
 * If multiple RSS publishers (e.g., BBC, CBC, Global News, Reuters) report the same story,
 * they are grouped into ONE swipeable card (`leadArticle`) plus all alternate coverages (`relatedSources`).
 */
data class StoryCluster(
    val clusterId: String,
    val leadArticle: Article,
    val relatedSources: List<Article> = emptyList()
) {
    val totalSources: Int get() = 1 + relatedSources.size
    val allArticles: List<Article> get() = listOf(leadArticle) + relatedSources
    val distinctPublishers: List<String>
        get() = allArticles.map { it.publisher }.distinct()
}

object StoryClusterEngine {

    private const val CLUSTER_WINDOW_MS = 48L * 60L * 60L * 1000L // 48 hours

    private val distinctDevelopments = setOf(
        "dinner", "menu", "trade", "agreement", "deal", "protest", "arrest", "sign", "cancel",
        "resign", "charg", "court", "vote", "result", "meet", "death", "kill"
    )

    private val stopWords = setOf(
        "a", "an", "and", "are", "as", "at", "be", "been", "being", "but", "by", "can",
        "could", "did", "do", "does", "for", "from", "had", "has", "have", "he", "her",
        "his", "how", "in", "into", "is", "it", "its", "may", "more", "most", "new",
        "news", "no", "not", "now", "of", "on", "one", "or", "out", "over", "report",
        "reports", "reported", "said", "say", "says", "she", "should", "so", "some",
        "than", "that", "the", "their", "them", "they", "this", "to", "top", "two",
        "up", "us", "was", "we", "were", "what", "when", "where", "which", "who",
        "why", "will", "with", "would", "after", "before", "amid", "during", "update",
        "latest", "breaking", "live", "watch", "video", "analysis", "opinion"
    )

    private data class ArticleSignature(
        val article: Article,
        val tokens: Set<String>,
        val entities: Set<String>
    )

    fun clusterArticles(
        articles: List<Article>,
        detectDuplicates: Boolean = true,
        clusterStories: Boolean = true,
        priorities: Map<String, Int> = emptyMap()
    ): List<StoryCluster> {
        if (articles.isEmpty()) return emptyList()

        // Step 1: Exact canonical URL / hash deduplication
        val unique = articles
            .sortedByDescending { it.publishedAtMs }
            .distinctBy { canonicalArticleUrl(it.originalUrl).ifEmpty { it.canonicalHash.ifEmpty { it.id } } }

        if (!detectDuplicates) return unique.map { StoryCluster(it.id, it) }

        val signatures = unique.map { article ->
            ArticleSignature(
                article = article,
                tokens = extractTokens(article.headline, ""),
                entities = extractHighSignalEntities(article.headline)
            )
        }

        val groups = mutableListOf<MutableList<ArticleSignature>>()
        val index = mutableMapOf<String, ArrayDeque<Int>>()
        for (sig in signatures) {
            val headline = normalizeHeadline(sig.article.headline)
            val keys = (sig.tokens + sig.entities).filter { it.length >= 4 }.take(24) + "headline:$headline"
            val candidates = linkedSetOf<Int>()
            index["headline:$headline"]?.let(candidates::addAll)
            if (clusterStories) {
                for (key in keys) index[key]?.let(candidates::addAll)
            }
            val found = candidates.asSequence().take(80).firstOrNull { candidate ->
                val anchor = groups[candidate].first()
                areSameStory(anchor, sig, clusterStories)
            }
            if (found != null) {
                groups[found].add(sig)
            } else {
                val id = groups.size
                groups.add(mutableListOf(sig))
                for (key in keys) {
                    val queue = index.getOrPut(key) { ArrayDeque() }
                    queue.addFirst(id)
                    if (queue.size > 18) queue.removeLast()
                }
            }
        }

        val latest = unique.firstOrNull()?.publishedAtMs ?: 0L
        return groups.map { members ->
            val sortedMembers = members.map { it.article }.sortedByDescending { article ->
                val publisher = (priorities[article.feedId] ?: 50).coerceIn(0, 100) / 100.0
                val completeness = (article.summary.length / 600.0).coerceAtMost(.9) + if (article.author.isNullOrBlank()) 0.0 else .1
                val freshness = (1.0 - (latest - article.publishedAtMs).toDouble() / CLUSTER_WINDOW_MS).coerceIn(0.0, 1.0)
                val original = if (article.creditText.orEmpty().contains("Reuters", true) ||
                    article.creditText.orEmpty().contains("Associated Press", true)) .25 else .5
                val image = if (validPhotoUrl(article.imageUrl) != null) 1.0 else 0.0
                val canadian = if (article.category in setOf("Canada", "Politics")) 1.0 else .5
                publisher * .25 + completeness * .25 + freshness * .20 + original * .15 + image * .10 + canadian * .05
            }
            val lead = sortedMembers.first()
            val others = sortedMembers.drop(1)
            StoryCluster(
                clusterId = members.first().article.id.ifBlank { lead.canonicalHash },
                leadArticle = lead,
                relatedSources = others
            )
        }.sortedByDescending { it.leadArticle.publishedAtMs }
    }

    private fun areSameStory(a: ArticleSignature, b: ArticleSignature, allowNearMatch: Boolean): Boolean {
        // Must be published within 48 hours of each other
        if (a.article.publishedAtMs > 0L && b.article.publishedAtMs > 0L) {
            if (abs(a.article.publishedAtMs - b.article.publishedAtMs) > CLUSTER_WINDOW_MS) {
                return false
            }
        }

        // Exact normalized headline match
        val normA = normalizeHeadline(a.article.headline)
        val normB = normalizeHeadline(b.article.headline)
        if (normA.isNotBlank() && normA == normB) return true

        if (!allowNearMatch || a.tokens.size < 4 || b.tokens.size < 4) return false

        val intersectionSize = a.tokens.count { it in b.tokens }
        if (intersectionSize < 2) return false

        val unionSize = a.tokens.size + b.tokens.size - intersectionSize
        val jaccard = intersectionSize.toDouble() / unionSize.toDouble()
        val overlapCoeff = intersectionSize.toDouble() / min(a.tokens.size, b.tokens.size).toDouble()
        val sharedEntities = a.entities.count { it in b.entities }

        val aOnly = a.tokens - b.tokens
        val bOnly = b.tokens - a.tokens
        if (aOnly.any { it in distinctDevelopments } || bOnly.any { it in distinctDevelopments }) return false
        val summaryA = extractTokens("", a.article.summary)
        val summaryB = extractTokens("", b.article.summary)
        val supportingOverlap = summaryA.count { it in summaryB }
        return intersectionSize >= 5 && jaccard >= .70 && overlapCoeff >= .76 &&
            (sharedEntities > 0 || supportingOverlap >= 4)

    }

    private fun normalizeHeadline(headline: String): String =
        headline.lowercase(Locale.ROOT)
            .replace(Regex("[^a-z0-9\\s]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()

    private fun extractTokens(headline: String, summary: String): Set<String> {
        // Headline tokens + first 18 words of summary for strong topic fingerprint
        val summaryLead = summary.split(Regex("\\s+")).take(18).joinToString(" ")
        val combined = "$headline $summaryLead".lowercase(Locale.ROOT)
        return combined
            .replace(Regex("[^a-z0-9\\s]"), " ")
            .split(Regex("\\s+"))
            .asSequence()
            .filter { it.length >= 3 && it !in stopWords }
            .map { stemLight(it) }
            .toSet()
    }

    private fun extractHighSignalEntities(headline: String): Set<String> {
        val rawWords = headline.replace(Regex("[^A-Za-z0-9\\s]"), " ").split(Regex("\\s+"))
        return rawWords.mapIndexedNotNull { index, word ->
            val clean = word.trim()
            val isNumber = clean.any { it.isDigit() } && clean.length >= 2
            val isProperNoun = index > 0 && clean.length >= 3 && clean[0].isUpperCase()
            val isAcronym = clean.length in 2..5 && clean.all { it.isUpperCase() }
            if (isNumber || isProperNoun || isAcronym) {
                val lower = clean.lowercase(Locale.ROOT)
                if (lower !in stopWords) lower else null
            } else {
                null
            }
        }.toSet()
    }

    private fun stemLight(word: String): String {
        return when {
            word.length > 5 && word.endsWith("ing") -> word.dropLast(3)
            word.length > 4 && word.endsWith("ed") -> word.dropLast(2)
            word.length > 4 && word.endsWith("es") -> word.dropLast(2)
            word.length > 4 && word.endsWith("s") && !word.endsWith("ss") -> word.dropLast(1)
            else -> word
        }
    }
}
