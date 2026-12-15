package com.example.data.rss

import android.content.Context
import com.example.model.NewsRegion
import org.json.JSONArray

private var loadedNewsCatalogue: Map<String, List<PublicRssSource>>? = null

@Synchronized
internal fun loadNewsCatalogue(context: Context): Map<String, List<PublicRssSource>> {
    loadedNewsCatalogue?.let { return it }
    val catalogue = runCatching {
        val rows = context.assets.open("news/default-feeds.json").bufferedReader().use { JSONArray(it.readText()) }
        (0 until minOf(rows.length(), 1500)).mapNotNull { index ->
            val row = rows.optJSONArray(index) ?: return@mapNotNull null
            val id = row.optString(0).takeIf(String::isNotBlank) ?: return@mapNotNull null
            val publisher = row.optString(1).takeIf(String::isNotBlank) ?: return@mapNotNull null
            val url = validPhotoUrl(row.optString(2)) ?: return@mapNotNull null
            val scope = row.optString(4)
            val region = if (scope == "US") NewsRegion.US_NATIONAL else NewsRegion.fromSaved(scope)
            if (scope.isNotEmpty() && region == null) return@mapNotNull null
            scope to PublicRssSource((region?.feedPrefix.orEmpty()) + id, publisher, url,
                RssCategorizer.normalizeCategory(row.optString(3)), "Source: $publisher")
        }.groupBy({ it.first }, { it.second })
    }.getOrDefault(emptyMap())
    loadedNewsCatalogue = catalogue
    return catalogue
}
