package com.example.sharing

import android.net.Uri
import com.example.data.rss.canonicalArticleUrl
import com.example.data.rss.stableArticleId
import com.example.model.Article
import quickies.core.ArticleLink
import java.net.URI

internal fun publicPublisherUrl(value: String): String? = runCatching {
    val url = URI(value)
    val labels = url.host?.lowercase()?.split('.').orEmpty()
    require(url.scheme in setOf("http", "https") && url.userInfo == null && url.port == -1)
    require(labels.size >= 2 && labels.last().length >= 2 && labels.last().all(Char::isLetter))
    require(labels.last() !in setOf("local", "internal", "localhost"))
    val privateParameters = setOf("token", "access_token", "auth", "authorization", "signature", "key", "api_key", "api-key", "password", "session", "sessionid")
    require(Uri.parse(value).queryParameterNames.none { name ->
        val key = name.lowercase(java.util.Locale.ROOT)
        key in privateParameters || key.startsWith("x-amz-") || key.startsWith("x-goog-")
    })
    canonicalArticleUrl(value).takeIf { it.length in 1..1600 }
}.getOrNull()

internal fun quickiesArticleLink(article: Article): String? {
    val original = publicPublisherUrl(article.originalUrl) ?: return null
    return Uri.Builder().scheme("https").authority(ArticleLink.host)
        .path(ArticleLink.path(stableArticleId(original)))
        .appendQueryParameter("url", original)
        .appendQueryParameter("title", article.headline.take(180))
        .appendQueryParameter("publisher", article.publisher.take(95))
        .build().toString()
}

internal fun readSharedArticle(link: Uri): Article? = runCatching {
    require(link.scheme == "https" && link.authority == ArticleLink.host && link.toString().length <= 6000)
    val parts = link.pathSegments
    require(parts.size == 2 && parts[0] == "article" && ArticleLink.acceptsIdentity(parts[1]))
    val original = publicPublisherUrl(link.getQueryParameter("url").orEmpty()) ?: return null
    require(stableArticleId(original) == parts[1])
    Article(id = parts[1], canonicalHash = parts[1], originalUrl = original,
        headline = link.getQueryParameter("title").orEmpty().take(180).ifBlank { Uri.parse(original).host.orEmpty() },
        publisher = link.getQueryParameter("publisher").orEmpty().take(95))
}.getOrNull()
