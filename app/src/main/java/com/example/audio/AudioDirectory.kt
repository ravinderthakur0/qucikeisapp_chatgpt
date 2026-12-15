package com.example.audio

import android.content.Context
import android.os.SystemClock
import android.util.AtomicFile
import com.example.data.radio.isoRadioCountry
import com.example.data.radio.RadioRateLimitException
import com.example.data.radio.radioResult
import com.example.data.radio.radioSearchKey
import com.example.data.radio.readRadioDocument
import com.example.data.radio.readSyndicatedAudio
import com.example.data.radio.validRadioUrl
import com.example.data.rss.stableArticleId
import java.io.File
import java.text.ParsePosition
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser

internal val podcastCategories = listOf("All", "News", "Comedy", "Culture", "Business", "Sports",
    "Education", "Technology", "True Crime", "Health")

internal data class AudioShow(
    val feed: String,
    val title: String,
    val publisher: String = "",
    val language: String = "",
    val country: String = "",
    val category: String = "",
    val artwork: String = "",
    val site: String = "",
    val directoryId: String = "",
    val guid: String = "",
    val briefing: Boolean = false,
    val featured: Boolean = false,
    val priority: Int = 50,
    val terms: String = "",
    val aliases: Set<String> = emptySet(),
    val keywords: String = "",
    val description: String = ""
) {
    val id: String get() = (if (briefing) "brief:" else "podcast:") + stableArticleId(feed)
}
internal data class AudioEpisode(val track: SpokenTrack, val date: Long, val summary: String)
internal data class EpisodeFeed(val show: AudioShow, val episodes: List<AudioEpisode>, val next: String?)
internal data class AudioSearch(val text: String, val category: String = "All", val language: String = "", val country: String = "")
internal data class AudioDirectoryPage(val shows: List<AudioShow>, val hasMore: Boolean)
internal data class AudioSettings(
    val sources: List<AudioShow> = emptyList(),
    val apple: Boolean = true,
    val radioBrowser: Boolean = true,
    val onlineRadios: Boolean = true,
    val icecast: Boolean = true,
    val blocked: Set<String> = emptySet()
)

internal fun observeAudioSettings(context: Context): Flow<AudioSettings> = observePagedAudioSettings(context)

internal fun publicAudioUrl(value: String): String? {
    val url = validRadioUrl(value)?.toHttpUrl() ?: return null
    val host = url.host
    if (host.endsWith(".local") || host.endsWith(".localhost") || host.endsWith(".internal") ||
        host.count { it == '.' } < 1 || host.all { it == '.' || it.isDigit() } ||
        url.port != 443) return null
    return url.toString()
}

internal fun canonicalAudioFeed(value: String): String? {
    val url = publicAudioUrl(value)?.toHttpUrl() ?: return null
    return url.newBuilder().apply {
        url.queryParameterNames.filter { it.startsWith("utm_", true) || it.equals("fbclid", true) }
            .forEach { removeAllQueryParameters(it) }
    }.build().toString()
}

internal fun playableAudioUrl(value: String): String? {
    val input = value.trim()
    if (input.length > 2048 || input.any { it.isISOControl() || it.isWhitespace() }) return null
    val url = input.toHttpUrlOrNull() ?: return null
    val bbcDownload = url.host == "open.live.bbc.co.uk" &&
        url.encodedPath.startsWith("/mediaselector/") && "/proto/http/" in url.encodedPath &&
        ((url.scheme == "http" && url.port == 80) || (url.isHttps && url.port == 443))
    val secure = if (bbcDownload) url.newBuilder().scheme("https").port(443)
        .encodedPath(url.encodedPath.replace("/proto/http/", "/proto/https/")).build().toString()
    else value
    return publicAudioUrl(secure)
}

private fun audioIdentityKeys(show: AudioShow): List<String> {
    val scope = if (show.briefing) "brief:" else "podcast:"
    val feeds = (show.aliases + show.feed).mapNotNull(::canonicalAudioFeed)
    return feeds.map { scope + "feed:" + it } + listOfNotNull(
        show.guid.takeIf(String::isNotBlank)?.let { scope + "guid:" + it },
        show.directoryId.takeIf(String::isNotBlank)?.let { scope + "directory:" + it })
}

internal fun sameAudioShow(first: AudioShow, second: AudioShow): Boolean {
    if (first.briefing != second.briefing) return false
    val keys = audioIdentityKeys(second).toHashSet()
    return audioIdentityKeys(first).any { it in keys }
}

internal fun combineShows(rows: List<AudioShow>): List<AudioShow> {
    val result = mutableListOf<AudioShow?>()
    val identities = mutableMapOf<String, Int>()
    for (item in rows) {
        val feed = canonicalAudioFeed(item.feed) ?: continue
        val aliases = item.aliases.mapNotNull(::canonicalAudioFeed).filterNot { it == feed }.toSet()
        val keys = audioIdentityKeys(item.copy(aliases = aliases))
        val matches = keys.mapNotNull(identities::get).distinct().sorted()
        val index = matches.firstOrNull() ?: result.size
        val normalized = item.copy(aliases = aliases)
        if (matches.isEmpty()) result.add(normalized) else {
            var first = checkNotNull(result[index])
            for (duplicate in matches.drop(1)) {
                first = mergeAudioMetadata(first, checkNotNull(result[duplicate]))
                result[duplicate] = null
            }
            result[index] = mergeAudioMetadata(first, normalized)
            if (matches.size > 1) identities.entries.forEach { if (it.value in matches) it.setValue(index) }
        }
        keys.forEach { identities[it] = index }
    }
    return result.filterNotNull()
}

private fun mergeAudioMetadata(first: AudioShow, later: AudioShow): AudioShow = first.copy(
    artwork = first.artwork.ifBlank { later.artwork }, language = first.language.ifBlank { later.language },
    country = first.country.ifBlank { later.country }, category = first.category.ifBlank { later.category },
    publisher = first.publisher.ifBlank { later.publisher }, site = first.site.ifBlank { later.site },
    keywords = first.keywords.ifBlank { later.keywords }, description = first.description.ifBlank { later.description },
    guid = first.guid.ifBlank { later.guid }, directoryId = first.directoryId.ifBlank { later.directoryId },
    aliases = (first.aliases + later.aliases + later.feed).mapNotNull(::canonicalAudioFeed)
        .filterNot { it == canonicalAudioFeed(first.feed) }.toSet()
)

internal fun matchesAudio(show: AudioShow, search: AudioSearch): Boolean =
    matchesAudioFilters(show, search) && audioRelevance(show, search.text) > 0

private fun FeedText(element: Element, vararg tags: String): String =
    tags.firstNotNullOfOrNull { tag -> element.children().firstOrNull { it.normalName() == tag } }
        ?.let { Jsoup.parse(it.text()).text() }.orEmpty()

private fun parseAudioDate(value: String): Long {
    val input = value.trim()
    val patterns = listOf("EEE, dd MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss Z",
        "yyyy-MM-dd'T'HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXX")
    return patterns.firstNotNullOfOrNull { pattern ->
        runCatching {
            val position = ParsePosition(0)
            SimpleDateFormat(pattern, Locale.US).apply {
                isLenient = false
                timeZone = TimeZone.getTimeZone("UTC")
            }.parse(input, position)?.takeIf { position.index == input.length }?.time
        }.getOrNull()
    } ?: 0L
}

private fun audioDuration(value: String): Long {
    val fields = value.trim().split(':').map { it.toLongOrNull() ?: return 0 }
    if (fields.size > 3 || fields.any { it !in 0..86400 } || fields.drop(1).any { it >= 60 }) return 0
    return fields.fold(0L) { total, next -> total * 60 + next }.coerceAtMost(86_400) * 1000
}

private val briefingTrailerTitle = Regex(
    "^(?:(?:official|podcast)\\s+)?(?:trailer|bande[ -]annonce)(?:\\s*[:\\-–—|].*)?$",
    RegexOption.IGNORE_CASE)

private fun briefingPromotion(source: AudioShow, title: String, duration: Long, episodeType: String): Boolean {
    if (episodeType.equals("trailer", true) || briefingTrailerTitle.matches(title.trim())) return true
    if (duration !in 1..60_000L) return false
    val host = source.feed.toHttpUrlOrNull()?.host.orEmpty()
    val key = radioSearchKey(title)
    return (host == "radiofrance-podcast.net" && key.startsWith("retrouveztouslesepisodessurlappli")) ||
        (host == "podkast.nrk.no" && title.trim().startsWith("I NRK Radio:", true))
}

internal fun parseAudioFeed(xml: String, source: AudioShow, pageUrl: String = source.feed): EpisodeFeed {
    val document = Jsoup.parse(xml, pageUrl, Parser.xmlParser())
    val root = document.children().firstOrNull { it.normalName() == "rss" || it.normalName() == "feed" }
        ?: throw java.io.IOException("The URL did not return an RSS or Atom feed")
    val channel = root.children().firstOrNull { it.normalName() == "channel" } ?: root
    val art = channel.children().firstOrNull { it.normalName() == "itunes:image" }?.absUrl("href")
        ?: channel.children().firstOrNull { it.normalName() == "image" }?.let { FeedText(it, "url") }
    val author = channel.children().firstOrNull { it.normalName() == "author" }?.let { FeedText(it, "name") }
    val show = source.copy(
        title = source.title.ifBlank { FeedText(channel, "title").take(150) },
        publisher = source.publisher.ifBlank { FeedText(channel, "itunes:author").ifBlank { author.orEmpty() }.take(140) },
        language = source.language.ifBlank { FeedText(channel, "language", "dc:language").ifBlank { root.attr("xml:lang") }.take(30) },
        artwork = source.artwork.ifBlank { if (source.terms == "NASA") "" else publicAudioUrl(art.orEmpty()).orEmpty() },
        guid = FeedText(channel, "podcast:guid").ifBlank { source.guid },
        description = source.description.ifBlank { FeedText(channel, "description", "subtitle", "itunes:summary").take(800) }
    )
    val episodes = ArrayList<AudioEpisode>()
    val seenGuids = mutableSetOf<String>()
    val seenEnclosures = mutableSetOf<String>()
    for (entry in channel.children()) {
        if (entry.normalName() !in setOf("item", "entry")) continue
        val element = entry.children().firstOrNull {
            (it.normalName() == "enclosure" || (it.normalName() == "link" && it.attr("rel") == "enclosure")) &&
                (it.attr("type").startsWith("audio/", true) || it.attr("type") in listOf("", "application/octet-stream"))
        } ?: continue
        val url = playableAudioUrl(element.absUrl("url").ifBlank { element.absUrl("href") }) ?: continue
        val guid = FeedText(entry, "guid", "id")
        if (url in seenEnclosures || (guid.isNotBlank() && guid in seenGuids)) continue
        val date = parseAudioDate(FeedText(entry, "pubdate", "published", "updated", "dc:date"))
        val title = FeedText(entry, "title").ifBlank { show.title }.take(180)
        val duration = audioDuration(FeedText(entry, "itunes:duration"))
        if (show.briefing && (duration !in 1..20 * 60_000L ||
                briefingPromotion(show, title, duration, FeedText(entry, "itunes:episodetype")))) continue
        seenEnclosures.add(url)
        if (guid.isNotBlank()) seenGuids.add(guid)
        episodes += AudioEpisode(SpokenTrack(stableArticleId(show.feed + "|" + guid.ifBlank { url }), title,
            show.publisher.ifBlank { show.title }, url, show.artwork, duration, show.briefing, show.site),
            date, FeedText(entry, "description", "summary", "content:encoded").take(420))
        if (episodes.size >= 250) break
    }
    val next = channel.children().firstOrNull {
        it.normalName().substringAfter(':') == "link" && it.attr("rel").equals("next", true)
    }?.absUrl("href")?.let(::canonicalAudioFeed)?.takeIf { it != pageUrl }
    return EpisodeFeed(show, episodes.sortedByDescending { it.date }, next)
}

internal fun latestBulletins(episodes: List<AudioEpisode>, now: Long): List<AudioEpisode> =
    episodes.filter { it.date > 0 && it.date <= now && now - it.date <= 3 * 24 * 60 * 60_000L &&
        it.track.durationMs in 1..20 * 60_000L && !briefingTrailerTitle.matches(it.track.title.trim()) }
        .distinctBy { it.track.url }

internal fun parseAppleShows(document: String): List<AudioShow> {
    val results = JSONObject(document).getJSONArray("results")
    return (0 until minOf(results.length(), 200)).mapNotNull { index ->
        val row = results.optJSONObject(index) ?: return@mapNotNull null
        val feed = canonicalAudioFeed(row.optString("feedUrl")) ?: return@mapNotNull null
        val name = row.optString("collectionName").trim().take(150).takeIf(String::isNotEmpty) ?: return@mapNotNull null
        val publisher = row.optString("artistName").take(140)
        val genre = row.optString("primaryGenreName")
        val genreLabel = when (genre) {
            "Society & Culture", "Arts", "History" -> "Culture"
            "Health & Fitness" -> "Health"
            else -> podcastCategories.firstOrNull { it.equals(genre, true) }.orEmpty()
        }
        AudioShow(feed, name, publisher, category = genreLabel,
            directoryId = "apple:" + (row.optLong("collectionId").takeIf { it > 0 }?.toString() ?: feed),
            site = publicAudioUrl(row.optString("collectionViewUrl")).orEmpty())
    }
}

internal fun pageAudioShows(rows: List<AudioShow>, page: Int): AudioDirectoryPage {
    val limit = (page.coerceAtLeast(1).toLong() * 20).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    return AudioDirectoryPage(rows.take(limit), rows.size > limit)
}

internal fun audioSearchResults(local: List<AudioShow>, discovered: List<AudioShow>, query: AudioSearch): List<AudioShow> {
    val known = combineShows(local)
    val localMatches = known.filter { matchesAudio(it, query) }
    val discoveredKeys = discovered.flatMap(::audioIdentityKeys).toHashSet()
    val structuredFilters = query.copy(text = "")
    val providerMatches = combineShows(known + discovered).filter { show ->
        audioIdentityKeys(show).any { it in discoveredKeys } && matchesAudio(show, structuredFilters)
    }
    return combineShows(localMatches + providerMatches).map { it to audioRelevance(it, query.text) }
        .sortedByDescending { it.second }.map { it.first }
}

internal fun expandedAudioBlocks(known: List<AudioShow>, blocked: Set<String>): Set<String> {
    if (blocked.isEmpty()) return blocked
    val expanded = blocked.toMutableSet()
    for (show in known) {
        val identities = (show.aliases + show.feed).map(::stableArticleId)
        if (identities.any { it in blocked }) expanded.addAll(identities)
    }
    return expanded
}

private data class ApplePage(val shows: List<AudioShow>, val limit: Int)
private fun interface PodcastProvider {
    suspend fun search(query: AudioSearch, limit: Int): List<AudioShow>
}

internal class AudioDirectory(context: Context) {
    private val applicationContext = context.applicationContext
    val bundledSources: List<AudioShow> by lazy { loadPopularPodcasts(applicationContext, loadBundledAudio(applicationContext)) }
    private val cache = File(context.cacheDir, "audio_feeds").apply { mkdirs() }
    private val playedBriefings = context.getSharedPreferences("quickies_played_briefings", Context.MODE_PRIVATE)
    private val feedLocks = List(24) { Mutex() }
    private val feedRequests = Semaphore(4)
    private val appleLock = Mutex()
    private val applePages = LinkedHashMap<AudioSearch, Pair<Long, ApplePage>>(24, 0.75f, true)
    private val enrichedShows = LinkedHashMap<String, AudioShow>(32, 0.75f, true)
    private var nextAppleRequest = 0L
    private var appleUnavailableUntil = 0L
    private val apple = PodcastProvider { query, limit ->
        appleLock.withLock {
            val boundedLimit = limit.coerceIn(1, 200)
            val now = SystemClock.elapsedRealtime()
            val cached = synchronized(applePages) { applePages[query] }
            if (cached != null && now - cached.first < 10 * 60_000 && cached.second.limit >= boundedLimit) {
                return@withLock cached.second.shows
            }
            if (now < appleUnavailableUntil) return@withLock cached?.second?.shows.orEmpty()
            delay((nextAppleRequest - now).coerceIn(0, 3300))
            nextAppleRequest = SystemClock.elapsedRealtime() + 3300
            val country = (query.country.ifBlank { Locale.getDefault().country }).lowercase(Locale.ROOT)
                .takeIf { it.length == 2 }.orEmpty().ifBlank { "us" }
            val term = query.text.trim().ifBlank { if (query.category == "All") "podcasts" else query.category }
            val url = "https://itunes.apple.com/search".toHttpUrl().newBuilder()
                .addQueryParameter("term", term.take(100)).addQueryParameter("country", country)
                .addQueryParameter("media", "podcast").addQueryParameter("entity", "podcast")
                .addQueryParameter("limit", boundedLimit.toString()).build()
            val shows = radioResult {
                try {
                    parseAppleShows(readRadioDocument(url.toString(), 1_500_000))
                } catch (limited: RadioRateLimitException) {
                    appleUnavailableUntil = SystemClock.elapsedRealtime() + limited.retryAfterMs.coerceIn(1_000L, 3_600_000L)
                    throw limited
                }
            }
            if (shows == null) {
                appleUnavailableUntil = maxOf(appleUnavailableUntil, SystemClock.elapsedRealtime() + 60_000)
                return@withLock cached?.second?.shows.orEmpty()
            }
            synchronized(applePages) {
                applePages[query] = SystemClock.elapsedRealtime() to ApplePage(shows, boundedLimit)
                if (applePages.size > 24) applePages.remove(applePages.keys.first())
            }
            shows
        }
    }

    fun search(section: AudioSection, query: AudioSearch, settings: AudioSettings, page: Int): Flow<AudioDirectoryPage> = flow {
        val preferredCountry = query.country.ifBlank { Locale.getDefault().country }
        val local = sources(section, settings).map(::withKnownMetadata).let { shows ->
            if (query.text.isNotBlank() || preferredCountry.isBlank()) shows
            else shows.sortedByDescending { it.featured && it.country == preferredCountry }
        }
        val blocked = expandedAudioBlocks(combineShows(settings.sources + bundledSources), settings.blocked)
        val useApple = section == AudioSection.PODCASTS && settings.apple
        val cached = if (useApple) synchronized(applePages) { applePages[query]?.second?.shows.orEmpty() } else emptyList()
        fun results(remote: List<AudioShow>) = audioSearchResults(local,
            remote.filterNot { stableArticleId(it.feed) in blocked }.map(::withKnownMetadata), query)
        val initial = pageAudioShows(results(cached), page)
        emit(initial)
        if (useApple) {
            if (page == 1 && query.text.isNotBlank()) delay(325)
            val primary = apple.search(query, 200)
            val resolved = if (query.language.isBlank()) primary else coroutineScope {
                primary.filter { it.language.isBlank() }.take(6).map { show ->
                    async { episodes(show)?.show ?: show }
                }.awaitAll() + primary
            }
            val refreshed = pageAudioShows(results(resolved), page)
            if (refreshed != initial) emit(refreshed)
            if (query.text.isNotBlank() && query.country.isBlank() && refreshed.shows.count {
                    audioRelevance(it, query.text) >= 18
                } < 2) {
                val locale = Locale.getDefault().country.uppercase(Locale.ROOT)
                val knownCountry = local.firstOrNull { audioRelevance(it, query.text) >= 18 }?.country.orEmpty()
                val alternate = listOf(knownCountry, "US", "IN").firstOrNull { it.isNotBlank() && it != locale }
                if (alternate != null) {
                    val extended = pageAudioShows(results(resolved + apple.search(query.copy(country = alternate), 80)), page)
                    if (extended != refreshed) emit(extended)
                }
            }
        }
    }.flowOn(Dispatchers.IO)

    fun sources(section: AudioSection, settings: AudioSettings): List<AudioShow> {
        val known = combineShows(settings.sources + bundledSources)
        val blocked = expandedAudioBlocks(known, settings.blocked)
        return known.filter {
            it.briefing == (section == AudioSection.BRIEFS) && stableArticleId(it.feed) !in blocked
        }.sortedWith(compareByDescending<AudioShow> { it.featured }.thenBy { it.priority })
    }

    @Synchronized
    private fun rememberMetadata(show: AudioShow) {
        enrichedShows[show.feed] = show
        if (enrichedShows.size > 256) enrichedShows.remove(enrichedShows.keys.first())
    }

    @Synchronized
    private fun withKnownMetadata(show: AudioShow): AudioShow {
        val known = enrichedShows[show.feed] ?: return show
        return combineShows(listOf(show, known)).first()
    }

    suspend fun episodes(show: AudioShow, force: Boolean = false, next: String? = null): EpisodeFeed? = withContext(Dispatchers.IO) {
        val url = next ?: show.feed
        val key = stableArticleId(url)
        val file = File(cache, key)
        feedLocks[(key.hashCode() and Int.MAX_VALUE) % feedLocks.size].withLock {
            val age = System.currentTimeMillis() - file.lastModified()
            val maxAge = if (show.briefing) 5 * 60_000L else 45 * 60_000L
            val cached = radioResult { file.takeIf(File::isFile)?.readText()?.let { parseAudioFeed(it, show, url) } }
                ?.also { rememberMetadata(it.show) }
            if (cached != null && age in 0 until (if (force) 60_000L else maxAge)) return@withLock cached
            feedRequests.withPermit {
                radioResult {
                    val raw = readSyndicatedAudio(url, show.briefing)
                    val feed = parseAudioFeed(raw, show, url)
                    rememberMetadata(feed.show)
                    val atomic = AtomicFile(file)
                    val output = atomic.startWrite()
                    try {
                        output.write(raw.toByteArray())
                        atomic.finishWrite(output)
                    } catch (failure: Exception) {
                        atomic.failWrite(output)
                    }
                    trimCache()
                    feed
                } ?: cached
            }
        }
    }

    @Synchronized
    private fun trimCache() {
        var size = 0L
        cache.listFiles()?.filter { it.name.length == 43 }?.sortedByDescending(File::lastModified)?.forEach {
            size += it.length()
            if (size > 10L * 1024 * 1024) it.delete()
        }
    }

    fun markBriefingPlayed(id: String) {
        val now = System.currentTimeMillis()
        val edit = playedBriefings.edit().putLong(id, now)
        playedBriefings.all.filterValues { now - (it as? Long ?: 0L) > 3 * 24 * 60 * 60_000L }
            .keys.forEach(edit::remove)
        edit.apply()
    }

    suspend fun makeBriefingQueue(
        shows: List<AudioShow>, now: Long = System.currentTimeMillis(), skipPlayed: Boolean = false
    ): List<AudioEpisode> = coroutineScope {
        val episodes = shows.distinctBy { it.feed }.take(12).map { show ->
            async { latestBulletins(episodes(show, force = true)?.episodes.orEmpty(), now).firstOrNull() }
        }.awaitAll().filterNotNull()
        latestBulletins(episodes, now).distinctBy { it.track.id }.filter {
            !skipPlayed || now - playedBriefings.getLong(it.track.id, 0L) > 3 * 24 * 60 * 60_000L
        }
    }
}

internal class AudioFavorites(context: Context) {
    private val storage = context.getSharedPreferences("quickies_audio_favorites", Context.MODE_PRIVATE)
    fun read(): List<AudioShow> = runCatching {
        val rows = JSONArray(storage.getString("items", "[]"))
        (0 until rows.length()).mapNotNull { index ->
            val row = rows.optJSONObject(index) ?: return@mapNotNull null
            val feed = canonicalAudioFeed(row.optString("feed")) ?: return@mapNotNull null
            AudioShow(feed, row.optString("title"), row.optString("publisher"), row.optString("language"),
                row.optString("country"), row.optString("category"), row.optString("artwork"), row.optString("site"),
                row.optString("directoryId"), row.optString("guid"), row.optBoolean("briefing"),
                aliases = row.optJSONArray("aliases")?.let { aliases ->
                    (0 until minOf(aliases.length(), 16)).mapNotNull { canonicalAudioFeed(aliases.optString(it)) }.toSet()
                }.orEmpty())
        }
    }.getOrDefault(emptyList())
    fun write(items: List<AudioShow>) {
        val rows = JSONArray()
        items.take(200).forEach { show ->
            rows.put(JSONObject().put("feed", show.feed).put("title", show.title).put("publisher", show.publisher)
                .put("language", show.language).put("country", show.country).put("category", show.category)
                .put("artwork", show.artwork).put("site", show.site).put("directoryId", show.directoryId)
                .put("guid", show.guid).put("briefing", show.briefing)
                .put("aliases", JSONArray(show.aliases.take(16))))
        }
        storage.edit().putString("items", rows.toString()).apply()
    }
}
