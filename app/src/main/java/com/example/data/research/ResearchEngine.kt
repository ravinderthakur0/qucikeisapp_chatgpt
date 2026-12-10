package com.example.data.research

import android.app.ActivityManager
import android.content.Context
import android.os.PowerManager
import android.os.SystemClock
import com.example.diagnostics.Diagnostics
import com.example.model.Article
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ConcurrentHashMap
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.parser.Parser
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.concurrent.TimeUnit

internal enum class ResearchMode(val label: String) {
    AUTOMATIC("Automatic"), QUICK("Quick"), BALANCED("Balanced"), DEEP("Deep"), CUSTOM("Custom")
}

internal data class ResearchSettings(
    val mode: ResearchMode = ResearchMode.AUTOMATIC,
    val count: Int = 10,
    val historyDays: Int = -1,
    val seconds: Int = -1,
    val length: String = "Follow prompt",
    val geography: String = "Automatic",
    val sourceLanguage: String = "Automatic",
    val outputLanguage: String = "Automatic",
    val batterySaver: Boolean = false,
    val offline: Boolean = false,
    val articleCap: Int = 50
)

internal data class ResearchBudget(val count: Int, val days: Int, val seconds: Int, val concurrency: Int)

internal fun ResearchSettings.budget(topic: String, lowPower: Boolean, conflicting: Boolean = false): ResearchBudget {
    val efficient = batterySaver || lowPower
    val effective = if (mode != ResearchMode.AUTOMATIC) mode else when {
        efficient -> ResearchMode.QUICK
        conflicting || terms(topic).size >= 5 -> ResearchMode.BALANCED
        else -> ResearchMode.QUICK
    }
    val normal = when (effective) {
        ResearchMode.QUICK -> ResearchBudget(5, 1, 30, 3)
        ResearchMode.BALANCED -> ResearchBudget(10, 7, 60, 4)
        ResearchMode.DEEP -> ResearchBudget(20, 30, 180, 5)
        else -> ResearchBudget(count.coerceIn(3, 50), historyDays.takeUnless { it == -1 } ?: 7,
            when (seconds) { -1 -> 60; 0 -> 240; else -> seconds.coerceIn(15, 180) }, 4)
    }
    val bounded = normal.copy(count = normal.count.coerceAtMost(articleCap.coerceIn(5, 50)))
    return if (efficient) bounded.copy(count = bounded.count.coerceAtMost(5), concurrency = 1) else bounded
}

internal enum class Retrieval(val label: String) {
    FULL("Full article"), PARTIAL("Partial article"), RSS("RSS description only"), UNAVAILABLE("Full text unavailable · headline only")
}

internal data class ResearchSource(
    val url: String, val title: String, val publisher: String, val publication: Long = 0,
    val text: String = "", val status: Retrieval = Retrieval.UNAVAILABLE, val country: String = "",
    val language: String = "", val official: Boolean = false, val discoveredBy: String = ""
)

internal data class ResearchEvidence(
    val sources: List<ResearchSource>, val discovered: Int, val retrieved: Int,
    val unavailable: Int, val elapsedMs: Long
) {
    fun independent(usedSources: Set<Int>) = sources.filterIndexed { index, _ -> index + 1 in usedSources }
        .map(::publisherIdentity).distinct().size
}

private val stopWords = setOf("the", "was", "were", "with", "from", "what", "about", "after", "latest",
    "into", "will", "which", "that", "have", "this", "there", "news", "today", "pour", "dans", "avec")

internal fun terms(text: String): Set<String> =
    Regex("[\\p{L}\\p{N}]+").findAll(text.lowercase(Locale.ROOT))
        .map { it.value }.filter { (it.length >= 3 || it.any(Char::isDigit)) && it !in stopWords }
        .take(60).toSet()

internal fun canonicalEvidenceUrl(value: String): String? {
    val url = value.trim().toHttpUrlOrNull() ?: return null
    if (!url.isHttps || url.username.isNotEmpty() || url.password.isNotEmpty() || url.port != 443 ||
        !url.host.contains('.') || url.host.endsWith(".local") || url.host.endsWith(".localhost") || url.host.all { it.isDigit() || it == '.' }) return null
    return url.newBuilder().fragment(null).apply {
        url.queryParameterNames.filter { it.startsWith("utm_", true) || it in setOf("fbclid", "gclid") }
            .forEach { removeAllQueryParameters(it) }
    }.build().toString()
}

private fun publisherIdentity(source: ResearchSource) = source.publisher.lowercase(Locale.ROOT)
    .replace(Regex("[^\\p{L}\\p{N}]"), "").ifBlank { source.url.toHttpUrl().host.removePrefix("www.") }

private fun inferScriptLanguage(value: String): String = when {
    value.count { it in '\u0A00'..'\u0A7F' } >= 5 -> "Punjabi"
    value.count { it in '\u0900'..'\u097F' } >= 5 -> "Hindi"
    value.count { it in '\u4E00'..'\u9FFF' } >= 8 && value.none { it in '\u3040'..'\u30FF' } -> "Chinese"
    else -> ""
}

private fun Article.researchSource(): ResearchSource? = canonicalEvidenceUrl(originalUrl)?.let { url ->
    ResearchSource(url, headline, publisher, publishedAtMs.coerceAtLeast(0), summary.take(1800),
        if (summary.isBlank()) Retrieval.UNAVAILABLE else Retrieval.RSS, language = inferScriptLanguage(headline + " " + summary))
}

internal fun stripUnsupportedCitations(text: String, count: Int): String = stripUnsupportedCitations(text, (1..count).toSet())

internal fun stripUnsupportedCitations(text: String, allowed: Set<Int>): String = text
    .replace(Regex("(?i)\\b(?:https?://|www\\.)[^\\s<>]+"), "")
    .replace(Regex("\\[S(\\d+)]", RegexOption.IGNORE_CASE)) { match ->
        match.groupValues[1].toIntOrNull()?.takeIf { it in allowed }?.let { "[S$it]" }.orEmpty()
    }

internal class ResearchDiscovery(private val context: Context) {
    private val client = OkHttpClient.Builder()
        .followRedirects(false).followSslRedirects(false)
        .callTimeout(8, TimeUnit.SECONDS).connectTimeout(5, TimeUnit.SECONDS).build()
    private val nasaLock = Mutex()
    private val gdeltLock = Mutex()
    private var lastGdelt = 0L
    private var nasaFeed: Pair<Long, List<ResearchSource>>? = null
    private var statisticsFeed: Pair<Long, List<ResearchSource>>? = null
    private val statisticsLock = Mutex()
    private val extracted = object : android.util.LruCache<String, Pair<Long, ResearchSource>>(60) {}

    private val lowPower get() = context.getSystemService(PowerManager::class.java).isPowerSaveMode
    private val lowMemory get() = ActivityManager.MemoryInfo()
        .also(context.getSystemService(ActivityManager::class.java)::getMemoryInfo).lowMemory

    fun budget(settings: ResearchSettings, topic: String, conflicting: Boolean = false): ResearchBudget =
        settings.budget(topic, lowPower || lowMemory, conflicting)

    suspend fun collect(
        topic: String, seed: Article?, archive: List<Article>, settings: ResearchSettings,
        previous: List<ResearchSource> = emptyList(), since: Long = 0,
        onStage: (ResearchProgress) -> Unit = {}, shorten: () -> Boolean = { false }, operationId: String = "-"
    ): ResearchEvidence = coroutineScope {
        val start = SystemClock.elapsedRealtime()
        var limits = budget(settings, topic)
        val archivedStory = seed != null && seed.publishedAtMs > 0 && seed.publishedAtMs < System.currentTimeMillis() - 7 * 86_400_000L
        if (settings.mode == ResearchMode.AUTOMATIC && archivedStory && limits.count > 5) limits = limits.copy(days = 30)
        val headlineWords = terms(topic)
        val contextWords = terms(seed?.summary.orEmpty().take(650))
        val keywords = headlineWords + contextWords
        val query = (headlineWords.take(4) + contextWords.filterNot { it in headlineWords }.take(2)).joinToString(" ")
        Diagnostics.ai("ResearchDiscovery.collect", "windowDays=${limits.days} count=${limits.count} queryTerms=${terms(query).size}", operationId)
        Diagnostics.detail("ResearchDiscovery.query", operationId) { query }
        val seedSource = seed?.researchSource()?.let { source ->
            source.copy(official = source.url.toHttpUrl().host in setOf("www.nasa.gov", "www150.statcan.gc.ca"))
        }
        val nasa = async { if (settings.offline || settings.geography == "Canada") emptyList() else sourceAttempt { nasaFeed() } }
        val statistics = async {
            if (settings.offline || settings.geography !in setOf("Automatic", "Canada", "Worldwide")) emptyList()
            else sourceAttempt { statisticsCanadaFeed() }
        }
        val web = async { if (settings.offline) emptyList() else sourceAttempt { gdelt(query, settings, limits.days, since) } }
        val discoveredCandidates = (listOfNotNull(seedSource) + previous + archive.mapNotNull { it.researchSource() } +
            nasa.await() + statistics.await() + web.await()).filter { it.title.isNotBlank() }
        val candidatesInWindow = discoveredCandidates
            .distinctBy { it.url }
            .filter { source ->
                if (source.url == seedSource?.url || source in previous) return@filter true
                val publishedInRange = source.publication == 0L || limits.days == 0 ||
                    source.publication >= System.currentTimeMillis() - limits.days * 86_400_000L
                val languageMatches = settings.sourceLanguage == "Automatic" || source.language.equals(settings.sourceLanguage, true)
                val countryMatches = settings.geography in setOf("Automatic", "Worldwide") || source.country.equals(settings.geography, true)
                val candidateWords = terms(source.title + " " + source.text)
                val relevant = headlineWords.isNotEmpty() && (
                    candidateWords.count { it in headlineWords } >= minOf(2, headlineWords.size) ||
                    (candidateWords.any { it in headlineWords } && candidateWords.count { it in keywords } >= 3)
                )
                (publishedInRange || settings.mode == ResearchMode.AUTOMATIC) && languageMatches && countryMatches && relevant
            }
        val cutoff = System.currentTimeMillis() - limits.days * 86_400_000L
        val recent = candidatesInWindow.filter { it.publication == 0L || it.publication >= cutoff || it == seedSource || it in previous }
        val discovered = if (settings.mode == ResearchMode.AUTOMATIC && !lowPower && !settings.batterySaver &&
            recent.map(::publisherIdentity).distinct().size < 3) {
            val backgroundCutoff = System.currentTimeMillis() - 30 * 86_400_000L
            (recent + candidatesInWindow.filter { it.publication >= backgroundCutoff }).distinctBy { it.url }
        } else if (settings.mode == ResearchMode.AUTOMATIC) recent else candidatesInWindow
        val sorted = discovered.sortedWith(compareByDescending<ResearchSource> {
            val matches = terms(it.title).count { term -> term in keywords }
            (if (it.url == seedSource?.url) 99 else 0) + matches * 4 +
                (if (it.text.isNotBlank()) 3 else 0) + (if (it.official) 2 else 0) +
                (if (since > 0 && it !in previous) 4 else 0)
        }.thenByDescending { it.publication })
        if (settings.mode == ResearchMode.AUTOMATIC && sorted.take(5).any { "dispute" in terms(it.title) || "denies" in terms(it.title) })
            limits = budget(settings, topic, conflicting = true)
        val unique = mutableListOf<ResearchSource>()
        val shortlist = sorted.take(150)
        shortlist.forEach { source -> if (unique.none { duplicate(it, source) }) unique += source }
        val duplicates = discoveredCandidates.size - discoveredCandidates.distinctBy { it.url }.size + shortlist.size - unique.size
        Diagnostics.ai("ResearchDiscovery.rank", "found=${discoveredCandidates.size} shortlisted=${shortlist.size} relevant=${unique.size} duplicates=$duplicates", operationId)
        Diagnostics.detail("ResearchDiscovery.sources", operationId) { unique.joinToString { "${it.title} via ${Diagnostics.url(it.url)} status=${it.status}" } }
        val diverse = unique.distinctBy(::publisherIdentity)
        val candidates = (diverse + unique.filterNot { it in diverse }).take(if (shorten()) minOf(5, limits.count) else limits.count)
        val progress = ResearchProgress("Retrieving sources", discoveredCandidates.size, duplicates, unique.size)
        onStage(progress)
        val concurrency = Semaphore(limits.concurrency)
        val retrievedByUrl = ConcurrentHashMap<String, ResearchSource>()
        val retrievalTimeLeft = (limits.seconds * 1_000L / 2 - (SystemClock.elapsedRealtime() - start)).coerceIn(500L, 20_000L)
        if (!settings.offline && !shorten()) {
            withTimeoutOrNull(retrievalTimeLeft) {
                candidates.filter { it.official && it.status != Retrieval.FULL }.map { candidate ->
                    async {
                        concurrency.withPermit {
                            if (!shorten()) {
                                sourceAttempt { listOf(retrieveOfficial(candidate, operationId)) }.firstOrNull()?.let { retrievedByUrl[candidate.url] = it }
                            }
                        }
                    }
                }.awaitAll()
            }
        }
        val sources = candidates.map { retrievedByUrl[it.url] ?: it }
        val retrieved = sources.count { it.status == Retrieval.FULL || it.status == Retrieval.PARTIAL }
        val unavailable = sources.count { it.status == Retrieval.UNAVAILABLE }
        onStage(progress.copy(stage = "Preparing evidence", retrieved = retrieved, unavailable = unavailable))
        ResearchEvidence(sources, discoveredCandidates.size, retrieved, unavailable, SystemClock.elapsedRealtime() - start)
    }

    private fun duplicate(first: ResearchSource, second: ResearchSource): Boolean {
        if (first.url == second.url) return true
        val a = terms(first.title)
        val b = terms(second.title)
        if (a.isNotEmpty() && a == b) return true
        if (a.size >= 5 && b.size >= 5 && (a intersect b).size.toDouble() / (a union b).size >= .8) return true
        val bodyA = terms(first.text)
        val bodyB = terms(second.text)
        return bodyA.size >= 12 && bodyB.size >= 12 &&
            (bodyA intersect bodyB).size.toDouble() / (bodyA union bodyB).size >= .83
    }

    private suspend fun gdelt(topic: String, settings: ResearchSettings, days: Int, since: Long): List<ResearchSource> {
        val query = terms(topic).take(6).joinToString(" ")
        if (query.isBlank()) return emptyList()
        val language = mapOf("English" to "english", "French" to "french", "Hindi" to "hindi", "Punjabi" to "punjabi",
            "Spanish" to "spanish", "Arabic" to "arabic", "Chinese" to "chinese", "Russian" to "russian")[settings.sourceLanguage]
        val country = mapOf("Canada" to "CA", "United States" to "US", "United Kingdom" to "UK",
            "India" to "IN", "France" to "FR")[settings.geography]
        val queryWithFilters = listOfNotNull(query, language?.let { "sourcelang:$it" }, country?.let { "sourcecountry:$it" }).joinToString(" ")
        val window = if (since > 0) ((System.currentTimeMillis() - since) / 86_400_000L + 1).toInt() else days
        val url = "https://api.gdeltproject.org/api/v2/doc/doc".toHttpUrl().newBuilder()
            .addQueryParameter("query", queryWithFilters)
            .addQueryParameter("mode", "artlist").addQueryParameter("format", "json")
            .addQueryParameter("maxrecords", "75").addQueryParameter("sort", "HybridRel")
            .addQueryParameter("timespan", "${if (window <= 0) 90 else window.coerceIn(1, 90)}d").build()
        val result = gdeltLock.withLock {
            val now = SystemClock.elapsedRealtime()
            if (lastGdelt != 0L && now - lastGdelt < 6_000L) return emptyList()
            lastGdelt = now
            read(url.toString(), 400_000)
        } ?: return emptyList()
        val articles = JSONObject(result.body).optJSONArray("articles") ?: return emptyList()
        return buildList {
            for (index in 0 until articles.length()) {
                val item = articles.optJSONObject(index) ?: continue
                val link = canonicalEvidenceUrl(item.optString("url")) ?: continue
                add(ResearchSource(link, item.optString("title").take(250), item.optString("domain").take(120),
                    country = item.optString("sourcecountry"), language = item.optString("language"), discoveredBy = "GDELT"))
            }
        }
    }

    private suspend fun nasaFeed(): List<ResearchSource> = nasaLock.withLock {
        val now = SystemClock.elapsedRealtime()
        nasaFeed?.takeIf { now - it.first < 1_800_000 }?.let { return@withLock it.second }
        val xml = read("https://www.nasa.gov/news-release/feed/", 500_000)?.body ?: return@withLock emptyList()
        val format = SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss Z", Locale.US)
        val entries = Jsoup.parse(xml, "", Parser.xmlParser()).select("item").mapNotNull { item ->
            val link = canonicalEvidenceUrl(item.selectFirst("link")?.text().orEmpty()) ?: return@mapNotNull null
            val title = item.selectFirst("title")?.text().orEmpty().take(250)
            val summary = Jsoup.parse(item.selectFirst("description")?.text().orEmpty()).text().take(1_800)
            val time = runCatching { format.parse(item.selectFirst("pubDate")?.text().orEmpty())?.time }.getOrNull() ?: 0L
            ResearchSource(link, title, "NASA", time, summary,
                if (summary.isBlank()) Retrieval.UNAVAILABLE else Retrieval.RSS, "United States", "English", true, "NASA RSS")
        }
        entries.also { nasaFeed = now to it }
    }

    private suspend fun statisticsCanadaFeed(): List<ResearchSource> = statisticsLock.withLock {
        val now = SystemClock.elapsedRealtime()
        statisticsFeed?.takeIf { now - it.first < 1_800_000 }?.let { return@withLock it.second }
        val xml = read("https://www150.statcan.gc.ca/n1/rss/dai-quo/0-eng.atom", 700_000)?.body
            ?: return@withLock emptyList()
        Jsoup.parse(xml, "", Parser.xmlParser()).select("entry").mapNotNull { item ->
            val rawLink = item.selectFirst("link[rel=alternate], link[href]")?.attr("href").orEmpty()
            val link = canonicalEvidenceUrl(rawLink.replace("https://www.statcan.gc.ca/daily-quotidien/", "https://www150.statcan.gc.ca/n1/daily-quotidien/"))
                ?: return@mapNotNull null
            val title = item.selectFirst("title")?.text().orEmpty().take(250)
            val summary = Jsoup.parse(item.selectFirst("summary")?.text().orEmpty()).text().take(1_800)
            val published = if (android.os.Build.VERSION.SDK_INT >= 26) runCatching {
                java.time.Instant.parse(item.selectFirst("published")?.text()).toEpochMilli()
            }.getOrDefault(0L) else 0L
            ResearchSource(link, title, "Statistics Canada", published, summary,
                if (summary.isNotBlank()) Retrieval.RSS else Retrieval.UNAVAILABLE, "Canada", "English", true, "Statistics Canada Atom")
        }.also { statisticsFeed = now to it }
    }

    private suspend fun retrieveOfficial(source: ResearchSource, operationId: String): ResearchSource {
        Diagnostics.ai("ResearchDiscovery.retrieveOfficial", "url=${Diagnostics.url(source.url)} provider=${source.discoveredBy}", operationId)
        val url = source.url.toHttpUrl()
        val permittedPath = when (url.host) {
            "www.nasa.gov" -> "/news-release/"
            "www150.statcan.gc.ca" -> "/n1/daily-quotidien/"
            else -> return source
        }
        if (!url.encodedPath.startsWith(permittedPath)) return source
        val now = SystemClock.elapsedRealtime()
        extracted.get(source.url)?.takeIf { now - it.first < 3_600_000 }?.let { return it.second }
        val robots = read("https://${url.host}/robots.txt", 80_000) ?: return source
        if (!permitsResearchFetch(robots.body, url.encodedPath)) return source
        val page = read(source.url, 1_000_000) ?: return source
        val document = Jsoup.parse(page.body)
        if (document.select("[itemprop=isAccessibleForFree][content=false], .paywall, .captcha").isNotEmpty()) return source
        val article = document.selectFirst("article") ?: document.selectFirst("main") ?: return source
        article.select("nav, footer, aside, script, style, form, .advertisement, .related-posts, figcaption").remove()
        val paragraphs = article.select("p").map { it.text() }.filter { it.length >= 40 }
        val body = paragraphs.joinToString("\n")
        Diagnostics.ai("ResearchDiscovery.retrieveOfficial", "url=${Diagnostics.url(source.url)} extractedChars=${body.length} truncated=${page.truncated}", operationId)
        if (body.length < 240) return source
        val cap = 7_000
        val publishedMeta = document.selectFirst("meta[name=dcterms.issued], meta[property=article:published_time]")?.attr("content").orEmpty()
        val publication = if (source.publication == 0L && android.os.Build.VERSION.SDK_INT >= 26) {
            runCatching { java.time.LocalDate.parse(publishedMeta.take(10)).atStartOfDay(java.time.ZoneOffset.UTC).toInstant().toEpochMilli() }
                .getOrDefault(0L)
        } else source.publication
        return source.copy(publication = publication, text = body.take(cap), status = if (body.length > cap || page.truncated) Retrieval.PARTIAL else Retrieval.FULL)
            .also { extracted.put(source.url, now to it) }
    }

    private data class Document(val body: String, val truncated: Boolean)
    private suspend fun read(url: String, cap: Int): Document? = withContext(Dispatchers.IO) {
        client.newCall(Request.Builder().url(url).header("User-Agent", "QuickiesResearch/1.0").build()).useWhileActive { call ->
            call.execute().use { response ->
                if (!response.isSuccessful) return@useWhileActive null
                val body = response.body ?: return@useWhileActive null
                val data = body.source().also { it.request(cap + 1L) }.buffer.clone().readByteArray(minOf(body.source().buffer.size, cap + 1L))
                Document(data.copyOf(minOf(data.size, cap)).toString(Charsets.UTF_8), data.size > cap)
            }
        }
    }

    private suspend fun sourceAttempt(block: suspend () -> List<ResearchSource>): List<ResearchSource> =
        try { block() } catch (cancelled: CancellationException) { throw cancelled } catch (_: Exception) { emptyList() }
}

internal fun permitsResearchFetch(robots: String, path: String): Boolean {
    val groups = mutableListOf<Pair<List<String>, List<Pair<Boolean, String>>>>()
    var agents = mutableListOf<String>()
    var rules = mutableListOf<Pair<Boolean, String>>()
    robots.lineSequence().forEach { line ->
        val name = line.substringBefore('#').substringBefore(':').trim().lowercase(Locale.ROOT)
        val value = line.substringBefore('#').substringAfter(':', "").trim()
        when (name) {
            "user-agent" -> {
                if (rules.isNotEmpty()) {
                    groups.add(agents to rules)
                    agents = mutableListOf()
                    rules = mutableListOf()
                }
                agents.add(value.lowercase(Locale.ROOT))
            }
            "allow", "disallow" -> if (agents.isNotEmpty() && value.isNotBlank()) rules.add((name == "allow") to value)
        }
    }
    groups.add(agents to rules)
    val direct = groups.filter { (names, _) -> "quickiesresearch" in names }
    val applicable = direct.ifEmpty { groups.filter { (names, _) -> "*" in names } }
    val matches = applicable.flatMap { it.second }.filter { (_, rule) ->
        val exactEnd = rule.endsWith('$')
        val prefix = rule.removeSuffix("$").split('*').joinToString(".*", transform = Regex::escape)
        Regex("^" + prefix + if (exactEnd) "$" else "").containsMatchIn(path)
    }
    val longest = matches.maxOfOrNull { it.second.length } ?: return true
    return matches.any { it.first && it.second.length == longest }
}
