package com.example.data.repository

import android.content.SharedPreferences
import com.example.data.rss.StoryCluster
import com.example.model.Article
import com.example.model.QuickiesConstants
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.exp

internal data class Interest(val score: Double, val at: Long) {
    fun decayed(now: Long): Double = score * exp(-(now - at).coerceAtLeast(0) / 604_800_000.0)
}

internal data class RankingWeights(
    val freshness: Double = .35,
    val interest: Double = .30,
    val importance: Double = .20,
    val unread: Double = .10,
    val discovery: Double = .05
)

internal fun recommendationScore(
    article: Article, now: Long, interest: Double, unread: Boolean, popularity: Double,
    weights: RankingWeights = RankingWeights()
): Double {
    val freshness = exp(-(now - article.publishedAtMs).coerceAtLeast(0) / 64_800_000.0)
    val importance = if (article.category in setOf("Canada", "Politics", "Finance")) .75 else .35
    val pri = (importance + popularity.coerceIn(0.0, 1.0) * .25).coerceAtMost(1.0)
    val interestScore = (interest / 30.0 + .5).coerceIn(0.0, 1.0)
    val discovery = (1.0 - interestScore).coerceIn(0.0, 1.0)
    return freshness * weights.freshness + interestScore * weights.interest + pri * weights.importance +
        (if (unread) weights.unread else 0.0) + discovery * weights.discovery
}

internal class ReaderPreferences(private val prefs: SharedPreferences?) {
    private fun json(key: String) = runCatching { JSONObject(prefs?.getString(key, "{}").orEmpty()) }.getOrElse { JSONObject() }

    fun reactions(): Map<String, Int> = json("reactions").let { data -> data.keys().asSequence().associateWith(data::optInt) }
    fun hidden(): Set<String> = json("reading_history").let { data ->
        data.keys().asSequence().filter { data.optJSONObject(it)?.has("hide") == true }.toSet()
    }

    @Synchronized
    fun record(article: Article, signal: String, reaction: Int? = null) {
        val storage = prefs ?: return
        val history = json("reading_history")
        val entry = history.optJSONObject(article.id) ?: JSONObject()
        val now = System.currentTimeMillis()
        val scores = mapOf("skip" to -2, "view" to 2, "read20" to 3, "original" to 5,
            "ai" to 5, "share" to 7, "bookmark" to 8, "favorite" to 10, "hide" to -15)
        val interests = json("reader_interests")
        val reactions = json("reactions")
        val pending = json("pending_engagement")
        if (reaction != null) {
            if (reactions.optInt(article.id) == reaction) return
            reactions.put(article.id, reaction)
        } else {
            if (entry.has(signal) && signal != "share") return
            val first = !entry.has(signal)
            val category = article.category
            val existing = interests.optJSONObject(category)
            val previous = Interest(existing?.optDouble("score") ?: 0.0, existing?.optLong("at") ?: now)
            interests.put(category, JSONObject().put("score", (previous.decayed(now) + (if (first) scores[signal] ?: 0 else 0)).coerceIn(-60.0, 60.0)).put("at", now))
            entry.put(signal, true).put("at", now)
            history.put(article.id, entry)
        }
        if (signal in setOf("view", "share", "reaction")) {
            val sequence = storage.getLong("engagement_sequence", 0) + 1
            val eventKey = "${article.id}_$signal" + if (signal == "share") "_$sequence" else ""
            pending.put(eventKey, JSONObject().put("id", article.id).put("kind", signal)
                .put("sequence", sequence).put("value", reaction ?: 1))
            bound(pending, 300) { pending.optJSONObject(it)?.optLong("sequence") ?: 0L }
            storage.edit().putLong("engagement_sequence", sequence).putString("pending_engagement", pending.toString()).apply()
        }
        bound(history, 3000) { history.optJSONObject(it)?.optLong("at") ?: 0L }
        storage.edit().putString("reading_history", history.toString())
            .putString("reader_interests", interests.toString()).putString("reactions", reactions.toString()).apply()
    }

    private fun bound(data: JSONObject, max: Int, age: (String) -> Long) {
        if (data.length() > max) {
            data.keys().asSequence().toList().sortedBy(age).take(data.length() - max).forEach(data::remove)
        }
    }

    fun preferredCategories(): Set<String> = prefs?.getStringSet("preferred_categories", emptySet()).orEmpty().toSet()

    fun setPreferredCategories(categories: Set<String>) {
        prefs?.edit()?.putStringSet("preferred_categories", categories.toSet())?.apply()
    }

    fun feedCategoryOrder(): List<String> {
        val defaults = QuickiesConstants.ARTICLE_CATEGORIES
        val saved = prefs?.getString("feed_category_order", null).orEmpty().split('|')
        return (saved.filter { it in defaults } + defaults).distinct()
    }

    fun setFeedCategoryOrder(categories: List<String>) {
        prefs?.edit()?.putString("feed_category_order", categories.joinToString("|"))?.apply()
    }

    fun hiddenFeedCategories(): Set<String> = prefs?.getStringSet("feed_category_hidden", emptySet()).orEmpty().toSet()

    fun setHiddenFeedCategories(categories: Set<String>) {
        prefs?.edit()?.putStringSet("feed_category_hidden", categories.toSet())?.apply()
    }

    fun personalizationEnabled(): Boolean = prefs?.getBoolean("personalization_enabled", true) ?: true

    fun setPersonalizationEnabled(enabled: Boolean) {
        prefs?.edit()?.putBoolean("personalization_enabled", enabled)?.apply()
    }

    @Synchronized
    fun clearPersonalization() {
        prefs?.edit()?.remove("reader_interests")?.remove("reading_history")?.remove("preferred_categories")?.apply()
    }

    @Synchronized
    fun pending(): List<Map<String, Any>> {
        val data = json("pending_engagement")
        return data.keys().asSequence().mapNotNull { data.optJSONObject(it) }
            .sortedBy { it.optLong("sequence") }.take(15).map {
                mapOf("id" to it.getString("id"), "kind" to it.getString("kind"),
                    "sequence" to it.getLong("sequence"), "value" to it.getInt("value"))
            }.toList()
    }

    @Synchronized
    fun acknowledge(events: List<Map<String, Any>>) {
        val pending = json("pending_engagement")
        events.forEach { event ->
            val key = "${event["id"]}_${event["kind"]}" + if (event["kind"] == "share") "_${event["sequence"]}" else ""
            if (pending.optJSONObject(key)?.optLong("sequence") == event["sequence"]) pending.remove(key)
        }
        prefs?.edit()?.putString("pending_engagement", pending.toString())?.apply()
    }

    fun rank(stories: List<StoryCluster>, weights: RankingWeights): List<StoryCluster> {
        val now = System.currentTimeMillis()
        val interests = json("reader_interests")
        val preferred = preferredCategories()
        val history = json("reading_history")
        if (!personalizationEnabled()) return stories.filterNot { it.leadArticle.id in hidden() }
            .sortedByDescending { it.leadArticle.publishedAtMs }
        val popularity = json("popularity")
        fun categoryScore(cluster: StoryCluster): Double {
            val category = cluster.leadArticle.category
            val entry = interests.optJSONObject(category)
            val learned = entry?.let { Interest(it.optDouble("score"), it.optLong("at")).decayed(now) } ?: 0.0
            return learned + if (category in preferred) 24.0 else 0.0
        }
        val available = stories.filterNot { history.optJSONObject(it.leadArticle.id)?.has("hide") == true }
        val ranked = available.sortedByDescending { cluster ->
            val lead = cluster.leadArticle
            recommendationScore(lead, now, categoryScore(cluster), history.optJSONObject(lead.id)?.has("view") != true,
                popularity.optDouble(lead.id, 0.0), weights)
        }
        val queues = listOf(ranked, ranked.filter { it.leadArticle.category in setOf("Canada", "Politics", "Finance") },
            available.sortedByDescending { it.leadArticle.publishedAtMs }, ranked.sortedBy(::categoryScore))
            .map { it.iterator() }
        val selected = linkedMapOf<String, StoryCluster>()
        val schedule = listOf(0, 1, 2, 0, 0, 1, 0, 2, 3, 0, 1, 0, 2, 0, 1, 3, 0, 2, 1, 0)
        fun take(queue: Iterator<StoryCluster>): StoryCluster? {
            while (queue.hasNext()) {
                val next = queue.next()
                if (next.clusterId !in selected) return next
            }
            return null
        }
        repeat(available.size.coerceAtMost(500)) { index ->
            val next = take(queues[schedule[index % schedule.size]]) ?: take(queues[0]) ?: return@repeat
            selected[next.clusterId] = next
        }
        return selected.values.toList()
    }

    fun cachePopularity(values: Map<*, *>) {
        val data = JSONObject()
        values.forEach { (key, value) -> if (key is String && value is Number) data.put(key, value.toDouble().coerceIn(0.0, 1.0)) }
        prefs?.edit()?.putString("popularity", data.toString())?.apply()
    }
}
