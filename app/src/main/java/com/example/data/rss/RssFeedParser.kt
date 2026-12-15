package com.example.data.rss

import android.net.Uri
import android.graphics.BitmapFactory
import android.util.Xml
import androidx.core.text.HtmlCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.xmlpull.v1.XmlPullParser
import java.io.StringReader
import java.net.URI
import java.net.URLDecoder
import java.net.UnknownHostException
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit

data class ParsedRssItem(
    val canonicalHash: String,
    val headline: String,
    val summary: String,
    val author: String?,
    val originalUrl: String,
    val imageUrl: String?,
    val publishedAtIso: String,
    val publishedAtMs: Long,
    val categories: List<String> = emptyList()
)

data class RssFetchResult(
    val feedTitle: String?,
    val items: List<ParsedRssItem>,
    val etag: String? = null,
    val lastModified: String? = null,
    val unchanged: Boolean = false,
    val retryPending: Boolean = false
)

class RssFeedParser(
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(12, TimeUnit.SECONDS)
        .callTimeout(22, TimeUnit.SECONDS)
        .dns(object : okhttp3.Dns {
            override fun lookup(hostname: String) = okhttp3.Dns.SYSTEM.lookup(hostname).filterNot { address ->
                address.isLoopbackAddress || address.isSiteLocalAddress || address.isLinkLocalAddress ||
                    address.isAnyLocalAddress || address.isMulticastAddress ||
                    (address.address.size == 16 && (address.address[0].toInt() and 0xfe) == 0xfc)
            }.ifEmpty { throw UnknownHostException("Non-public feed host") }
        })
        .followRedirects(true)
        .build()
) {
    private val imageChecks = LinkedHashMap<String, Boolean>(64, 0.75f, true)
    private val imageClient = client.newBuilder().callTimeout(4, TimeUnit.SECONDS).build()

    suspend fun fetchAndParse(feedUrl: String, etag: String? = null, lastModified: String? = null, operationId: String = "-",
        knownImages: Set<String> = emptySet()): RssFetchResult = withContext(Dispatchers.IO) {
        val started = android.os.SystemClock.elapsedRealtime()
        val validatedUrl = validateSafeHttpUrl(feedUrl)
        val request = Request.Builder()
            .url(validatedUrl)
            .header("User-Agent", "QuickiesNews/1.0 (Android RSS Reader)")
            .header("Accept", "application/rss+xml, application/atom+xml, application/xml, text/xml")
            .apply {
                etag?.let { header("If-None-Match", it) }
                lastModified?.let { header("If-Modified-Since", it) }
            }
            .build()

        client.newCall(request).execute().use { response ->
            com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "RssFeedParser.fetchAndParse",
                "origin=${com.example.diagnostics.Diagnostics.url(feedUrl)} status=${response.code} headersMs=${android.os.SystemClock.elapsedRealtime() - started} validators=${etag != null || lastModified != null}", operationId)
            if (response.code == 304) return@withContext RssFetchResult(null, emptyList(), unchanged = true)
            if (!response.isSuccessful) {
                throw IllegalStateException("Feed returned HTTP ${response.code}")
            }
            val xmlBody = response.body?.source()?.let { source ->
                require(!source.request(4L * 1024 * 1024 + 1)) { "Feed exceeds 4 MiB" }
                source.readUtf8()
            }.orEmpty()
            if (xmlBody.isBlank()) {
                throw IllegalStateException("Feed returned an empty response body.")
            }
            val parsed = parseXml(xmlBody)
            var retryPending = false
            val imageDeadline = android.os.SystemClock.elapsedRealtime() + 8_000L
            val eligible = parsed.items.take(150).filter { item ->
                val image = item.imageUrl ?: return@filter false
                val checked = if (image in knownImages) true else checkImage(image, imageDeadline)
                if (checked == null) retryPending = true
                checked == true
            }
            val result = parsed.copy(items = eligible, etag = response.header("ETag"),
                lastModified = response.header("Last-Modified"), retryPending = retryPending)
            com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "RssFeedParser.parseXml",
                "responseChars=${xmlBody.length} accepted=${result.items.size} durationMs=${android.os.SystemClock.elapsedRealtime() - started}", operationId)
            result
        }
    }

    private fun checkImage(url: String, deadline: Long): Boolean? {
        synchronized(imageChecks) { imageChecks[url] }?.let { return it }
        if (android.os.SystemClock.elapsedRealtime() >= deadline) return null
        val result = runCatching {
            val request = Request.Builder().url(url).header("Range", "bytes=0-98303")
                .header("Accept", "image/*").build()
            imageClient.newCall(request).execute().use { response ->
                if (response.code == 429 || response.code >= 500 || response.code == 403) return@use null
                val source = response.body?.source()
                if (!response.isSuccessful || source == null ||
                    response.header("Content-Type")?.startsWith("image/", true) != true) return@use false
                val buffer = okio.Buffer()
                while (buffer.size < 98_304L) {
                    if (source.read(buffer, minOf(8192L, 98_304L - buffer.size)) < 0) break
                }
                val bytes = buffer.readByteArray()
                val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                runCatching { BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) }.isSuccess &&
                    options.outWidth >= 120 && options.outHeight >= 80
            }
        }.getOrNull()
        if (result != null) synchronized(imageChecks) {
            imageChecks[url] = result
            if (imageChecks.size > 2048) imageChecks.remove(imageChecks.keys.first())
        }
        return result
    }

    fun validateSafeHttpUrl(rawUrl: String): String {
        val trimmed = rawUrl.trim()
        val uri = Uri.parse(trimmed)
        val scheme = uri.scheme?.lowercase(Locale.ROOT)
        if (scheme != "https" && scheme != "http") {
            throw IllegalArgumentException("Feed URL must use https:// or http://")
        }
        val host = uri.host?.lowercase(Locale.ROOT)
            ?: throw IllegalArgumentException("Feed URL is missing a valid hostname.")
        if (host == "localhost" || host.endsWith(".local") || host.endsWith(".internal")) {
            throw IllegalArgumentException("Private or local network feed hosts are blocked.")
        }
        return trimmed
    }

    fun sanitizePlainText(raw: String?): String = cleanArticleText(raw)

    fun normalizeCanonicalUrl(rawUrl: String): String = canonicalArticleUrl(rawUrl)

    fun computeCanonicalHash(canonicalUrl: String): String = stableArticleId(canonicalUrl)

    internal fun parseXml(xml: String): RssFetchResult {
        val parser = Xml.newPullParser().apply {
            setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
            setInput(StringReader(escapeUnknownXmlEntities(xml)))
        }

        var feedTitle: String? = null
        val items = mutableListOf<ParsedRssItem>()
        val seenHashes = mutableSetOf<String>()

        var inItem = false
        var currentTitle = ""
        var currentDescription = ""
        var currentContent = ""
        var currentLink = ""
        var currentAuthor = ""
        var currentPubDate = ""
        var currentImage: String? = null
        var currentImageWidth = 0
        var currentCategories = mutableListOf<String>()

        var eventType = parser.eventType
        while (eventType != XmlPullParser.END_DOCUMENT) {
            when (eventType) {
                XmlPullParser.START_TAG -> {
                    val tag = parser.name.orEmpty().lowercase(Locale.ROOT)
                    when {
                        tag == "item" || tag == "entry" -> {
                            inItem = true
                            currentTitle = ""
                            currentDescription = ""
                            currentContent = ""
                            currentLink = ""
                            currentAuthor = ""
                            currentPubDate = ""
                            currentImage = null
                            currentImageWidth = 0
                            currentCategories = mutableListOf()
                        }
                        inItem -> {
                            when (tag) {
                                "title" -> currentTitle = safeNextText(parser)
                                "description", "summary" -> {
                                    val raw = safeNextText(parser)
                                    if (currentDescription.isBlank()) currentDescription = raw
                                    if (currentImage == null) currentImage = extractImageFromHtml(raw)
                                }
                                "content:encoded", "content" -> {
                                    val raw = safeNextText(parser)
                                    if (currentContent.isBlank()) currentContent = raw
                                    if (currentImage == null) currentImage = extractImageFromHtml(raw)
                                }
                                "link" -> {
                                    val href = parser.getAttributeValue(null, "href")
                                    val text = safeNextText(parser)
                                    if (currentLink.isBlank()) {
                                        currentLink = (href ?: text).trim()
                                    }
                                }
                                "author", "dc:creator", "creator" -> {
                                    val raw = safeNextText(parser)
                                    if (raw.isNotBlank() && currentAuthor.isBlank()) {
                                        currentAuthor = raw
                                    }
                                }
                                "pubdate", "published", "updated", "dc:date" -> {
                                    val raw = safeNextText(parser)
                                    if (raw.isNotBlank() && currentPubDate.isBlank()) {
                                        currentPubDate = raw
                                    }
                                }
                                "category", "dc:subject" -> {
                                    val termAttr = parser.getAttributeValue(null, "term")
                                    val labelAttr = parser.getAttributeValue(null, "label")
                                    val text = sanitizePlainText(safeNextText(parser))
                                    val candidate = listOfNotNull(termAttr, labelAttr, text)
                                        .firstOrNull { it.isNotBlank() }
                                        ?.trim()
                                    if (!candidate.isNullOrBlank()) {
                                        currentCategories.add(candidate)
                                    }
                                }
                                "media:content", "media:thumbnail", "enclosure" -> {
                                    val urlAttr = validPhotoUrl(parser.getAttributeValue(null, "url"))
                                    val typeAttr = parser.getAttributeValue(null, "type").orEmpty()
                                    val widthAttr = parser.getAttributeValue(null, "width")?.toIntOrNull() ?: 0
                                    if (!urlAttr.isNullOrBlank() &&
                                        (typeAttr.startsWith("image/") || isLikelyImageUrl(urlAttr) ||
                                            (typeAttr.isBlank() && tag.startsWith("media:") &&
                                                parser.getAttributeValue(null, "medium") != "video"))
                                    ) {
                                        val isHigherRes = widthAttr > currentImageWidth && widthAttr >= 400
                                        if (currentImage == null || isHigherRes) {
                                            currentImage = urlAttr.trim()
                                            if (widthAttr > 0) currentImageWidth = widthAttr
                                        }
                                    }
                                }
                            }
                        }
                        tag == "title" && feedTitle == null -> {
                            feedTitle = sanitizePlainText(safeNextText(parser))
                        }
                    }
                }
                XmlPullParser.END_TAG -> {
                    val tag = parser.name.orEmpty().lowercase(Locale.ROOT)
                    if ((tag == "item" || tag == "entry") && inItem) {
                        inItem = false
                        val cleanHeadline = sanitizePlainText(currentTitle).take(290)
                        val rawDesc = currentDescription.ifBlank { currentContent }
                        val cleanSummary = sanitizePlainText(rawDesc).take(2400)
                        val canonicalUrl = normalizeCanonicalUrl(currentLink)
                        if (cleanHeadline.isNotBlank() && canonicalUrl.isNotBlank() && currentImage != null) {
                            val hash = computeCanonicalHash(canonicalUrl)
                            if (seenHashes.add(hash)) {
                                val (iso, ms) = parseDateToIsoAndMs(currentPubDate)
                                val cleanAuthor = sanitizePlainText(currentAuthor)
                                    .takeIf { it.isNotBlank() }
                                    ?.take(115)
                                items.add(
                                    ParsedRssItem(
                                        canonicalHash = hash,
                                        headline = cleanHeadline,
                                        summary = cleanSummary,
                                        author = cleanAuthor,
                                        originalUrl = canonicalUrl,
                                        imageUrl = currentImage,
                                        publishedAtIso = iso,
                                        publishedAtMs = ms,
                                        categories = currentCategories.distinct()
                                    )
                                )
                            }
                        }
                    }
                }
            }
            eventType = parser.next()
        }

        return RssFetchResult(feedTitle = feedTitle, items = items)
    }

    private fun safeNextText(parser: XmlPullParser): String {
        return try {
            parser.nextText().orEmpty()
        } catch (_: Exception) {
            ""
        }
    }

    private fun extractImageFromHtml(html: String): String? {
        val match = Regex("""<img[^>]+src\s*=\s*["'](https?://[^"']+)["']""", RegexOption.IGNORE_CASE)
            .find(html)
        return validPhotoUrl(match?.groupValues?.getOrNull(1)?.replace("&amp;", "&"))
    }

    private fun isLikelyImageUrl(url: String): Boolean {
        val lower = url.substringBefore('?').lowercase(Locale.ROOT)
        return lower.endsWith(".jpg") || lower.endsWith(".jpeg") || lower.endsWith(".png") || lower.endsWith(".webp")
    }

    private fun parseDateToIsoAndMs(raw: String): Pair<String, Long> {
        val isoFormatter = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        val trimmed = raw.trim()
        if (trimmed.isBlank()) {
            val now = System.currentTimeMillis()
            return isoFormatter.format(Date(now)) to now
        }
        val patterns = listOf(
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ssXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
            "yyyy-MM-dd HH:mm:ss"
        )
        for (pattern in patterns) {
            try {
                val fmt = SimpleDateFormat(pattern, Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                    isLenient = false
                }
                val parsed = fmt.parse(trimmed)
                if (parsed != null) {
                    return isoFormatter.format(parsed) to parsed.time
                }
            } catch (_: Exception) {
                // try next pattern
            }
        }
        val fallbackNow = System.currentTimeMillis()
        return isoFormatter.format(Date(fallbackNow)) to fallbackNow
    }
}

private val articleMarkup = Regex("""(?is)</?(?:p|br|div|span|a|img|em|strong|i|b|ul|ol|li|h[1-6]|blockquote|script|style|figure|figcaption|section|article)(?=[\s/>])[^>]*>""")
private val articleScripts = Regex("""(?is)<(script|style)\b[^>]*>.*?</\1\s*>""")
private val articleEntity = Regex("""&(?:#[0-9]{1,8}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,30});""")
private val articleWhitespace = Regex("""[\s\p{Zs}]+""")

private val rssEntityOrLiteral = Regex("""<!\[CDATA\[.*?]]>|<!--.*?-->|&([A-Za-z][A-Za-z0-9]{1,30});""", RegexOption.DOT_MATCHES_ALL)
private val xmlEntities = setOf("amp", "lt", "gt", "apos", "quot")

private fun escapeUnknownXmlEntities(xml: String): String = rssEntityOrLiteral.replace(xml) { match ->
    val entity = match.groups[1]?.value
    if (entity == null || entity in xmlEntities) match.value else "&amp;$entity;"
}

internal fun cleanArticleText(raw: String?): String {
    if (raw.isNullOrBlank()) return ""
    var text: String = raw
    repeat(2) {
        text = if (articleMarkup.containsMatchIn(text)) {
            HtmlCompat.fromHtml(text.replace(articleScripts, " "), HtmlCompat.FROM_HTML_MODE_LEGACY).toString()
        } else {
            articleEntity.replace(text) { match ->
                if (match.value == "&apos;") "'" else HtmlCompat.fromHtml(match.value, HtmlCompat.FROM_HTML_MODE_LEGACY).toString()
            }
        }
    }
    return text.replace('\uFFFC', ' ').replace("\u200B", "").replace("\uFEFF", "")
        .replace(articleWhitespace, " ").trim()
}

private val placeholderPhoto = Regex("(?i)(?:^|[/_.-])(?:placeholder|noimage|no-image|default-image|spacer|tracking-pixel)(?:[/_.-]|$)")

fun validPhotoUrl(rawUrl: String?): String? {
    val url = rawUrl?.trim()?.toHttpUrlOrNull() ?: return null
    return url.takeIf {
        it.username.isEmpty() && it.password.isEmpty() && it.host.contains('.') &&
            it.host != "localhost" && !it.host.endsWith(".local") && !it.host.endsWith(".internal") &&
            !placeholderPhoto.containsMatchIn(it.encodedPath)
    }?.toString()
}

fun canonicalArticleUrl(rawUrl: String): String {
    val uri = runCatching { URI(rawUrl.trim()) }.getOrNull() ?: return ""
    val scheme = uri.scheme?.lowercase(Locale.ROOT) ?: return ""
    val host = uri.host?.lowercase(Locale.ROOT) ?: return ""
    if (scheme !in setOf("http", "https") || uri.userInfo != null) return ""
    val port = uri.port.takeUnless { it == -1 || (scheme == "https" && it == 443) || (scheme == "http" && it == 80) }
    val tracking = setOf("fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "srsltid", "vero_id", "_hsenc", "_hsmi", "twclid", "gbraid", "wbraid")
    val query = uri.rawQuery?.split('&')?.filterNot { field ->
        val name = runCatching { URLDecoder.decode(field.substringBefore('='), "UTF-8") }
            .getOrDefault(field.substringBefore('=')).lowercase(Locale.ROOT)
        name.startsWith("utm_") || name in tracking
    }?.joinToString("&")?.takeIf { it.isNotEmpty() }
    return buildString {
        append(scheme).append("://").append(host)
        if (port != null) append(':').append(port)
        append(uri.normalize().rawPath.ifEmpty { "/" })
        if (query != null) append('?').append(query)
    }
}

fun stableArticleId(canonicalUrl: String): String =
    okio.ByteString.of(*MessageDigest.getInstance("SHA-256")
        .digest(canonicalUrl.toByteArray(Charsets.UTF_8))).base64Url().trimEnd('=')

fun articleIdentity(originalUrl: String, legacyId: String): String =
    stableArticleId(canonicalArticleUrl(originalUrl).ifEmpty { "quickies:legacy:$legacyId" })
