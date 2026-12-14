package com.example.audio

import android.content.Context
import android.os.SystemClock
import android.util.AtomicFile
import com.example.data.radio.isoRadioCountry
import com.example.data.radio.radioResult
import com.example.data.radio.radioSearchKey
import com.example.data.radio.readRadioDocument
import com.example.data.radio.readSyndicatedAudio
import com.example.data.radio.validRadioUrl
import com.example.data.rss.stableArticleId
import com.google.firebase.firestore.FirebaseFirestore
import com.example.R
import java.io.File
import java.text.SimpleDateFormat
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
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
    val terms: String = ""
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

internal fun observeAudioSettings(context: Context): Flow<AudioSettings> = callbackFlow {
    val db = runCatching { FirebaseFirestore.getInstance(context.getString(R.string.firestore_database_id)) }.getOrNull()
    if (db == null) {
        trySend(AudioSettings())
        awaitClose()
    } else {
        var state = AudioSettings()
        val feeds = db.collection("audio_sources").whereEqualTo("enabled", true).limit(150)
            .addSnapshotListener { snapshot, _ ->
                if (snapshot != null) {
                    state = state.copy(sources = snapshot.documents.mapNotNull { doc ->
                        val url = canonicalAudioFeed(doc.getString("url").orEmpty()) ?: return@mapNotNull null
                        val title = doc.getString("name")?.takeIf(String::isNotBlank) ?: return@mapNotNull null
                        AudioShow(url, title, doc.getString("publisher").orEmpty(), doc.getString("language").orEmpty(),
                            doc.getString("country").orEmpty(), doc.getString("category").orEmpty(),
                            publicAudioUrl(doc.getString("artwork").orEmpty()).orEmpty(),
                            publicAudioUrl(doc.getString("site").orEmpty()).orEmpty(),
                            briefing = doc.getString("kind") == "briefs", featured = doc.getBoolean("featured") == true,
                            priority = doc.getLong("priority")?.toInt() ?: 50, terms = doc.getString("terms").orEmpty())
                    })
                    trySend(state)
                }
            }
        val providers = db.collection("public_config").document("audio_directory").addSnapshotListener { doc, _ ->
            if (doc != null) {
                state = state.copy(apple = doc.getBoolean("apple") != false, radioBrowser = doc.getBoolean("radioBrowser") != false,
                    onlineRadios = doc.getBoolean("onlineRadios") != false, icecast = doc.getBoolean("icecast") != false,
                    blocked = (doc.get("blocked") as? List<*>)?.filterIsInstance<String>()?.toSet().orEmpty())
                trySend(state)
            }
        }
        trySend(state)
        awaitClose { feeds.remove(); providers.remove() }
    }
}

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

internal fun combineShows(rows: List<AudioShow>): List<AudioShow> {
    val result = mutableListOf<AudioShow>()
    for (item in rows) {
        val match = result.indexOfFirst {
            it.briefing == item.briefing && (it.feed == item.feed ||
                (item.guid.isNotBlank() && it.guid == item.guid) ||
                (item.directoryId.isNotBlank() && it.directoryId == item.directoryId) ||
                (item.publisher.isNotBlank() && item.title.isNotBlank() &&
                    radioSearchKey(it.publisher) == radioSearchKey(item.publisher) &&
                    radioSearchKey(it.title) == radioSearchKey(item.title) &&
                    it.country == item.country && it.language == item.language))
        }
        if (match == -1) result.add(item)
        else {
            val first = result[match]
            result[match] = first.copy(
                artwork = first.artwork.ifBlank { item.artwork }, language = first.language.ifBlank { item.language },
                country = first.country.ifBlank { item.country }, category = first.category.ifBlank { item.category },
                publisher = first.publisher.ifBlank { item.publisher }, site = first.site.ifBlank { item.site },
                guid = first.guid.ifBlank { item.guid }, directoryId = first.directoryId.ifBlank { item.directoryId }
            )
        }
    }
    return result
}

internal fun matchesAudio(show: AudioShow, search: AudioSearch): Boolean {
    if (search.language.isNotBlank() && !show.language.substringBefore('-').equals(search.language, true)) return false
    if (search.country.isNotBlank() && isoRadioCountry(show.country) != search.country) return false
    if (search.category != "All" && show.category != search.category) return false
    val terms = search.text.trim().split(Regex("\\s+")).map(::radioSearchKey).filter(String::isNotEmpty)
    val haystack = radioSearchKey(listOf(show.title, show.publisher, show.category, show.terms).joinToString(" "))
    return terms.all { it in haystack }
}

private fun FeedText(element: Element, vararg tags: String): String =
    tags.firstNotNullOfOrNull { tag -> element.children().firstOrNull { it.normalName() == tag } }
        ?.let { Jsoup.parse(it.text()).text() }.orEmpty()

private fun parseAudioDate(value: String): Long {
    val patterns = listOf("EEE, dd MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss Z",
        "yyyy-MM-dd'T'HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXX")
    return patterns.firstNotNullOfOrNull { pattern ->
        runCatching { SimpleDateFormat(pattern, Locale.US).apply { isLenient = false }.parse(value)?.time }.getOrNull()
    } ?: 0L
}

private fun audioDuration(value: String): Long {
    val fields = value.split(':').map { it.toLongOrNull() ?: return 0 }
    if (fields.size > 3 || fields.any { it !in 0..86400 }) return 0
    return fields.fold(0L) { total, next -> total * 60 + next }.coerceAtMost(86_400) * 1000
}

internal fun parseAudioFeed(xml: String, source: AudioShow, pageUrl: String = source.feed): EpisodeFeed {
    val document = Jsoup.parse(xml, pageUrl, Parser.xmlParser())
    val root = document.children().firstOrNull { it.normalName() == "rss" || it.normalName() == "feed" }
        ?: throw java.io.IOException("The URL did not return an RSS or Atom feed")
    val channel = root.children().firstOrNull { it.normalName() == "channel" } ?: root
    val declaredFeed = channel.children().firstOrNull {
        it.normalName().substringAfter(':') == "link" && it.attr("rel").equals("self", true)
    }?.absUrl("href")?.let(::canonicalAudioFeed)
    val art = channel.children().firstOrNull { it.normalName() == "itunes:image" }?.absUrl("href")
        ?: channel.children().firstOrNull { it.normalName() == "image" }?.let { FeedText(it, "url") }
    val author = channel.children().firstOrNull { it.normalName() == "author" }?.let { FeedText(it, "name") }
    val show = source.copy(
        feed = declaredFeed ?: source.feed,
        title = source.title.ifBlank { FeedText(channel, "title").take(150) },
        publisher = source.publisher.ifBlank { FeedText(channel, "itunes:author").ifBlank { author.orEmpty() }.take(140) },
        language = source.language.ifBlank { FeedText(channel, "language", "dc:language").ifBlank { root.attr("xml:lang") }.take(30) },
        artwork = source.artwork.ifBlank { if (source.terms == "NASA") "" else publicAudioUrl(art.orEmpty()).orEmpty() },
        guid = FeedText(channel, "podcast:guid").ifBlank { source.guid }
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
        val url = publicAudioUrl(element.absUrl("url").ifBlank { element.absUrl("href") }) ?: continue
        val guid = FeedText(entry, "guid", "id")
        if (url in seenEnclosures || (guid.isNotBlank() && guid in seenGuids)) continue
        seenEnclosures.add(url)
        if (guid.isNotBlank()) seenGuids.add(guid)
        val date = parseAudioDate(FeedText(entry, "pubdate", "published", "updated", "dc:date"))
        val title = FeedText(entry, "title").ifBlank { show.title }.take(180)
        val duration = audioDuration(FeedText(entry, "itunes:duration"))
        if (show.briefing && duration > 20 * 60_000L) continue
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
    episodes.filter { now - it.date in 0..(3 * 24 * 60 * 60_000L) }
        .distinctBy { it.track.url }

private fun parseAppleShows(document: String, category: String): List<AudioShow> {
    val results = JSONObject(document).getJSONArray("results")
    return (0 until results.length()).mapNotNull { index ->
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
        if (category != "All" && genreLabel != category) return@mapNotNull null
        AudioShow(feed, name, publisher, category = genreLabel,
            directoryId = "apple:" + (row.optLong("collectionId").takeIf { it > 0 }?.toString() ?: feed),
            site = publicAudioUrl(row.optString("collectionViewUrl")).orEmpty())
    }
}

private data class ApplePage(val shows: List<AudioShow>, val limit: Int)
private fun interface PodcastProvider {
    suspend fun search(query: AudioSearch, limit: Int): List<AudioShow>
}

internal class AudioDirectory(context: Context) {
    private val cache = File(context.cacheDir, "audio_feeds").apply { mkdirs() }
    private val playedBriefings = context.getSharedPreferences("quickies_played_briefings", Context.MODE_PRIVATE)
    private val feedLocks = List(24) { Mutex() }
    private val feedRequests = Semaphore(4)
    private val appleLock = Mutex()
    private val applePages = LinkedHashMap<AudioSearch, Pair<Long, ApplePage>>(24, 0.75f, true)
    private var nextAppleRequest = 0L
    private val apple = PodcastProvider { query, limit ->
        appleLock.withLock {
            val now = SystemClock.elapsedRealtime()
            val cached = applePages[query]
            if (cached != null && now - cached.first < 10 * 60_000 && cached.second.limit >= limit) {
                return@withLock cached.second.shows
            }
            delay((nextAppleRequest - now).coerceIn(0, 3300))
            nextAppleRequest = SystemClock.elapsedRealtime() + 3300
            val country = (query.country.ifBlank { Locale.getDefault().country }).lowercase(Locale.ROOT)
                .takeIf { it.length == 2 }.orEmpty().ifBlank { "us" }
            val term = query.text.trim().ifBlank { if (query.category == "All") "podcasts" else query.category }
            val url = "https://itunes.apple.com/search".toHttpUrl().newBuilder()
                .addQueryParameter("term", term.take(100)).addQueryParameter("country", country)
                .addQueryParameter("media", "podcast").addQueryParameter("entity", "podcast")
                .addQueryParameter("limit", limit.toString()).build()
            val shows = radioResult { parseAppleShows(readRadioDocument(url.toString(), 1_500_000), query.category) }
                ?: return@withLock cached?.second?.shows.orEmpty()
            applePages[query] = SystemClock.elapsedRealtime() to ApplePage(shows, limit)
            if (applePages.size > 24) applePages.remove(applePages.keys.first())
            shows
        }
    }

    fun search(section: AudioSection, query: AudioSearch, settings: AudioSettings, page: Int): Flow<AudioDirectoryPage> = flow {
        val briefs = section == AudioSection.BRIEFS
        val sources = sources(section, settings).filter { matchesAudio(it, query) }
        val limit = (page * 20).coerceAtMost(80)
        emit(AudioDirectoryPage(sources.take(limit), sources.size > limit))
        if (!briefs && settings.apple && query.language.isBlank() && query.country.isBlank()) {
            val discovered = apple.search(query, limit).filterNot { stableArticleId(it.feed) in settings.blocked }
            emit(AudioDirectoryPage(combineShows(sources + discovered).take(limit), page < 4 &&
                (discovered.isNotEmpty() || sources.size > limit)))
        }
    }.flowOn(Dispatchers.IO)

    fun sources(section: AudioSection, settings: AudioSettings): List<AudioShow> =
        combineShows((settings.sources + builtInAudio).filter {
            it.briefing == (section == AudioSection.BRIEFS) && stableArticleId(it.feed) !in settings.blocked
        }.sortedWith(compareByDescending<AudioShow> { it.featured }.thenBy { it.priority }))

    suspend fun episodes(show: AudioShow, force: Boolean = false, next: String? = null): EpisodeFeed? = withContext(Dispatchers.IO) {
        val url = next ?: show.feed
        val key = stableArticleId(url)
        val file = File(cache, key)
        feedLocks[(key.hashCode() and Int.MAX_VALUE) % feedLocks.size].withLock {
            val age = System.currentTimeMillis() - file.lastModified()
            val maxAge = if (show.briefing) 5 * 60_000L else 45 * 60_000L
            val cached = radioResult { file.takeIf(File::isFile)?.readText()?.let { parseAudioFeed(it, show, url) } }
            if (cached != null && age in 0 until (if (force) 60_000L else maxAge)) return@withLock cached
            feedRequests.withPermit {
                radioResult {
                    val raw = readSyndicatedAudio(url, show.briefing)
                    val feed = parseAudioFeed(raw, show, url)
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
                row.optString("directoryId"), row.optString("guid"), row.optBoolean("briefing"))
        }
    }.getOrDefault(emptyList())
    fun write(items: List<AudioShow>) {
        val rows = JSONArray()
        items.take(200).forEach { show ->
            rows.put(JSONObject().put("feed", show.feed).put("title", show.title).put("publisher", show.publisher)
                .put("language", show.language).put("country", show.country).put("category", show.category)
                .put("artwork", show.artwork).put("site", show.site).put("directoryId", show.directoryId)
                .put("guid", show.guid).put("briefing", show.briefing))
        }
        storage.edit().putString("items", rows.toString()).apply()
    }
}
