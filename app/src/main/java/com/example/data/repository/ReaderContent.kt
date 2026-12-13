package com.example.data.repository

import com.example.data.rss.articleIdentity
import com.example.data.rss.validPhotoUrl
import com.example.model.Article
import com.example.model.RadioStation
import com.google.firebase.firestore.DocumentSnapshot
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

internal data class ReaderContent(
    val id: String,
    val kind: String,
    val region: String,
    val starts: Long,
    val expires: Long,
    val article: Article
) {
    fun active(now: Long) = starts <= now && (expires == 0L || now < expires)
}

internal fun DocumentSnapshot.toReaderContent(region: String): ReaderContent? {
    val kind = getString("kind")?.takeIf { it in setOf("article", "sponsor", "announcement") } ?: return null
    val title = getString("headline")?.takeIf(String::isNotBlank) ?: return null
    val start = getLong("publishedAtMs") ?: return null
    val end = getLong("expiresAtMs") ?: return null
    val url = getString("originalUrl").orEmpty()
    val image = validPhotoUrl(getString("imageUrl"))
    if (kind != "announcement" && (image == null || validPhotoUrl(url) == null)) return null
    val stableId = if (kind == "announcement") "$region/$id" else articleIdentity(url, id)
    return ReaderContent(
        "$region/$id", kind, region, start, end,
        Article(
            id = stableId,
            headline = title,
            summary = getString("summary").orEmpty(),
            publisher = getString("publisher").orEmpty(),
            originalUrl = url,
            imageUrl = image,
            canonicalHash = stableId,
            category = getString("category") ?: "Canada",
            showImage = image != null,
            sponsored = kind == "sponsor",
            status = "published",
            publishedAtMs = start,
            publishedAtIso = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.ROOT).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }.format(Date(start))
        )
    )
}

internal fun DocumentSnapshot.toRadioStations(): List<RadioStation> =
    (get("stations") as? List<*>).orEmpty().take(32).mapNotNull { item ->
        val station = item as? Map<*, *> ?: return@mapNotNull null
        val id = (station["id"] as? String)?.takeIf { it.matches(Regex("[a-zA-Z0-9_-]{1,80}")) } ?: return@mapNotNull null
        val name = (station["name"] as? String)?.take(150)?.takeIf(String::isNotBlank) ?: return@mapNotNull null
        val url = validPhotoUrl(station["url"] as? String) ?: return@mapNotNull null
        RadioStation("admin_$id", name, url, (station["country"] as? String).orEmpty().take(100),
            language = (station["language"] as? String).orEmpty().take(80))
    }.distinctBy { it.stationUuid }
