package com.example.data.radio

import android.os.SystemClock
import com.example.model.NewsRegion
import com.example.audio.AudioSettings
import kotlinx.coroutines.delay
import com.example.data.rss.stableArticleId
import com.example.model.RadioStation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONObject
import org.jsoup.Jsoup
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.text.Normalizer
import java.util.Locale

enum class RadioCategory(val title: String) {
    POPULAR("All"), NEWS("News"), MUSIC("Music"), TALK("Talk"), LANGUAGES("Languages"), COUNTRIES("Countries")
}

data class RadioFilters(val language: String? = null, val country: String? = null)

internal fun radioLanguageTerms(language: String): List<String> = when (language.lowercase(Locale.ROOT)) {
    "mandarin", "chinese (mandarin)" -> listOf("mandarin", "chinese")
    "cantonese" -> listOf("cantonese", "yue")
    "tagalog", "filipino / tagalog" -> listOf("tagalog", "filipino", "pilipino")
    "punjabi" -> listOf("punjabi", "panjabi")
    else -> listOf(language.lowercase(Locale.ROOT))
}

internal fun RadioFilters.matches(station: RadioStation): Boolean {
    if (country != null && isoRadioCountry(country)?.let { it == (isoRadioCountry(station.countryCode) ?: isoRadioCountry(station.country)) } != true) return false
    val acceptedLanguages = language?.let(::radioLanguageTerms)?.map(::radioSearchKey).orEmpty()
    val languageMatches = acceptedLanguages.isEmpty() ||
        (station.language + "," + station.tags).split(',', ';', '/', '|').any { metadata -> radioSearchKey(metadata) in acceptedLanguages }
    return languageMatches
}

internal data class RadioPage(val stations: List<RadioStation>, val next: String? = null)
internal data class RadioSearchUpdate(
    val stations: List<RadioStation>,
    val anySourceAvailable: Boolean,
    val next: Map<String, String>
)

private data class DirectoryKey(
    val source: String, val query: String, val category: RadioCategory, val filters: RadioFilters, val cursor: String
)
private data class DirectorySnapshot(val page: RadioPage, val loadedAt: Long = SystemClock.elapsedRealtime())

internal class WorldwideRadioDirectory(private val radioBrowser: RadioBrowserApi) {
    private val cache = LinkedHashMap<DirectoryKey, DirectorySnapshot>(48, 0.75f, true)
    private val onlineLock = Mutex()
    private var nextOnlineRequest = 0L

    fun search(
        query: String, category: RadioCategory, filters: RadioFilters, refresh: Boolean = false,
        cursors: Map<String, String>? = null, settings: AudioSettings = AudioSettings()
    ): Flow<RadioSearchUpdate> = flow {
        fun eligible(station: RadioStation) = filters.matches(station) && when (category) {
            RadioCategory.NEWS, RadioCategory.MUSIC, RadioCategory.TALK -> matchesRadio(station, "", category)
            else -> true
        }
        fun provider(name: String, maxAge: Long, fetch: suspend (String) -> RadioPage): Flow<Pair<String, RadioPage?>> = flow {
            val cursor = if (cursors == null) "" else cursors[name] ?: return@flow
            val key = DirectoryKey(name, query.lowercase(Locale.ROOT), category, filters, cursor)
            val cached = synchronized(cache) { cache[key] }
            val maxCacheAge = if (refresh) 15_000L else maxAge
            val page = if (cached != null && SystemClock.elapsedRealtime() - cached.loadedAt < maxCacheAge) cached.page
            else radioResult { fetch(cursor) }?.also {
                synchronized(cache) {
                    cache[key] = DirectorySnapshot(it)
                    if (cache.size > 72) cache.remove(cache.keys.first())
                }
            } ?: cached?.page
            emit(name to page)
        }
        val browser = provider("browser", 5 * 60_000L) { cursor ->
            radioBrowser.searchStations(query, category, filters, cursor.toIntOrNull() ?: 0)
        }
        val online = provider("online", 60 * 60_000L) { cursor ->
            onlineLock.withLock {
                if (nextOnlineRequest - SystemClock.elapsedRealtime() > 750L) throw java.io.IOException("Online Radios is cooling down")
                delay((nextOnlineRequest - SystemClock.elapsedRealtime()).coerceAtLeast(0))
                nextOnlineRequest = SystemClock.elapsedRealtime() + 750
                try {
                    searchOnlineRadios(query, category, filters, cursor.toIntOrNull() ?: 0)
                } catch (rateLimited: RadioRateLimitException) {
                    nextOnlineRequest = SystemClock.elapsedRealtime() + rateLimited.retryAfterMs
                    throw rateLimited
                }
            }
        }
        val icecast = provider("icecast", 15 * 60_000L) { cursor ->
            searchIcecast(query, category, cursor)
        }
        val official = if (cursors == null) (curatedRadioStations + paradisePlaylists).filter { matchesRadio(it, query, category) } else emptyList()
        val results = linkedMapOf<String, RadioPage>()
        fun snapshot() = RadioSearchUpdate(
            // Keep provider precedence stable even when one of the requests takes longer.
            mergeRadioStations(query, (official + listOf("browser", "online", "icecast")
                .flatMap { results[it]?.stations.orEmpty() }),
                preferNorthAmericanEnglish = query.isBlank() && filters == RadioFilters()).filter(::eligible),
            results.isNotEmpty(),
            results.mapNotNull { (provider, page) -> page.next?.let { provider to it } }.toMap()
        )
        if (official.any(::eligible)) emit(snapshot())
        val sources = buildList {
            if (settings.radioBrowser) add(browser)
            if (settings.onlineRadios) add(online)
            if (settings.icecast && filters == RadioFilters() && category != RadioCategory.COUNTRIES &&
                category != RadioCategory.LANGUAGES) add(icecast)
        }
        merge(*sources.toTypedArray()).collect { (source, page) ->
            if (page != null) results[source] = page
            emit(snapshot())
        }
    }.flowOn(Dispatchers.IO)
}

internal const val ONLINE_RADIOS_ATTRIBUTION_URL = "https://www.onlineradios.app/radio-api"

private suspend fun searchOnlineRadios(query: String, category: RadioCategory, filters: RadioFilters, offset: Int): RadioPage {
    val countryCode = filters.country?.let(::isoRadioCountry) ?: radioCountryCode(query)
    val text = query.takeUnless { it.isNotBlank() && radioCountryCode(it) != null && radioCountryCode(it) == countryCode }.orEmpty()
        .ifBlank { filters.language?.let(::radioLanguageTerms)?.first().orEmpty() }
        .ifBlank { if (category == RadioCategory.TALK || category == RadioCategory.MUSIC) category.title else "" }.take(80)
    val url = "https://www.onlineradios.app/api/v1/stations".toHttpUrl().newBuilder()
        .addQueryParameter("limit", "40")
        .addQueryParameter("offset", offset.toString())
        .apply {
            if (text.length >= 2) addQueryParameter("q", text)
            else if (category == RadioCategory.NEWS) addQueryParameter("genre", "news")
            if (countryCode != null) addQueryParameter("country", countryCode.lowercase(Locale.ROOT))
        }.build()
    return parseOnlineRadios(readRadioDocument(url.toString(), 512_000), offset)
}

internal fun parseOnlineRadios(document: String, offset: Int = 0): RadioPage {
    val page = JSONObject(document)
    val stations = page.getJSONArray("stations")
    val parsed = buildList {
        for (index in 0 until stations.length()) {
            val station = stations.optJSONObject(index) ?: continue
            val id = station.optLong("id")
            val name = station.optString("name").trim().take(145)
            val streamUrl = validRadioUrl(station.optString("stream_url")) ?: continue
            val codec = cleanRadioMetadata(station.optString("content_type")).substringAfter('/').uppercase(Locale.ROOT)
            if (id <= 0L || name.isBlank() || !supportedRadioCodec(codec, station.optBoolean("hls"))) continue
            val country = isoRadioCountry(station.optString("country")).orEmpty()
            val tags = station.optJSONArray("tags")
            val labels = (0 until (tags?.length() ?: 0)).mapNotNull { tags?.optString(it) }
            val state = cleanRadioMetadata(station.optString("state")).ifBlank {
                val regions = NewsRegion.localRegions.filter { it.country == country }
                labels.firstOrNull { label -> regions.any { it.label.equals(label, true) } }.orEmpty()
            }
            add(RadioStation(
                stationUuid = "online_$id", name = name, streamUrl = streamUrl,
                country = country.takeIf(String::isNotEmpty)?.let(::radioCountryName).orEmpty(),
                countryCode = country, state = state, city = cleanRadioMetadata(station.optString("city")),
                genre = cleanRadioMetadata(station.optString("genre")), tags = labels.joinToString(",").take(240),
                language = cleanRadioMetadata(station.optString("language")).ifBlank {
                    labels.mapNotNull(::knownRadioLanguage).distinct().joinToString(",")
                },
                favicon = validRadioUrl(station.optString("logo_url")).orEmpty(), codec = codec, reliability = 1,
                sourceWebsite = validRadioUrl(station.optString("website"))
                    ?: validRadioUrl(station.optString("station_url")).orEmpty()
            ))
        }
    }
    return RadioPage(parsed, page.optInt("next_offset", -1).takeIf { it > offset && it <= 30_000 }?.toString())
}

private suspend fun searchIcecast(query: String, category: RadioCategory, cursor: String): RadioPage {
    val genre = category.title.takeIf { category in setOf(RadioCategory.NEWS, RadioCategory.MUSIC, RadioCategory.TALK) }
    val url = "https://dir.xiph.org/".toHttpUrl().newBuilder().apply {
        if (query.isNotBlank()) {
            addPathSegment("search")
            addQueryParameter("q", query)
            if (genre != null) addQueryParameter("genre", genre)
        } else if (genre != null) {
            addPathSegment("genres").addPathSegment(genre)
        }
        if (cursor.isNotBlank()) addQueryParameter("cursor", cursor)
    }.build()
    return parseIcecastDirectory(readRadioDocument(url.toString(), 192_000), url.toString())
}

internal fun parseIcecastDirectory(document: String, url: String): RadioPage {
    val page = Jsoup.parse(document, url)
    val cards = page.select(".card:has(.card-title)")
    if (cards.isEmpty() && "No streams to show" !in page.text()) throw java.io.IOException("Icecast directory is unavailable")
    val stations = cards.mapNotNull { card ->
        val name = card.selectFirst(".card-title")?.text()?.trim()?.take(145).orEmpty()
        val stream = card.selectFirst(".card-footer a.btn-primary[href]")?.attr("href")?.let(::validRadioUrl)
        val codec = card.selectFirst("a[href^=/codecs/]")?.text()?.uppercase(Locale.ROOT).orEmpty()
        if (stream == null || name.isEmpty() || !supportedRadioCodec(codec)) return@mapNotNull null
        RadioStation("ice_" + stableArticleId(stream).take(32), name, stream, "",
            tags = card.select("a[href^=/genres/]").joinToString(",") { it.text() }.take(240), codec = codec)
    }
    val next = page.select("a.page-link").firstOrNull { it.text() == "Next" }?.absUrl("href")
        ?.toHttpUrlOrNull()?.queryParameter("cursor")
    return RadioPage(stations, next?.take(512))
}

// Radio Paradise publishes these playlists for third-party players. Playback resolves their audio URLs.
private val paradisePlaylists = listOf(
    Triple("aac-128", "Main Mix", "Music,Eclectic"),
    Triple("rock-128", "Rock Mix", "Music,Rock"),
    Triple("mellow-128", "Mellow Mix", "Music,Chill"),
    Triple("global-128", "Global Mix", "Music,World"),
    Triple("serenity", "Serenity", "Music,Ambient")
).map { (mount, name, tags) ->
    RadioStation("rp_$mount", "Radio Paradise · $name", "https://stream.radioparadise.com/$mount.m3u",
        "United States", tags = tags, codec = "AAC", bitrate = 128, language = "English", reliability = 2,
        sourceWebsite = "https://radioparadise.com/listen/stream-links")
}

internal fun supportedRadioCodec(codec: String, hls: Boolean = false): Boolean =
    hls || codec.isBlank() || listOf("MP3", "MPEG", "AAC", "OGG", "HLS", "OPUS", "FLAC").any { it in codec }

private val diacritics = Regex("""\p{M}+""")

internal fun radioSearchKey(value: String): String = Normalizer.normalize(value.lowercase(Locale.ROOT), Normalizer.Form.NFD)
    .replace(diacritics, "").filter(Char::isLetterOrDigit)

private val countryAliases = mapOf(
    "usa" to "US", "us" to "US", "theunitedstatesofamerica" to "US", "unitedstatesofamerica" to "US",
    "uk" to "GB", "unitedkingdomofgreatbritainandnorthernireland" to "GB",
    "theunitedkingdomofgreatbritainandnorthernireland" to "GB", "uae" to "AE", "theunitedarabemirates" to "AE",
    "thenetherlands" to "NL", "russianfederation" to "RU", "russia" to "RU"
)
private val countriesByName by lazy {
    Locale.getISOCountries().associateBy { radioSearchKey(Locale.Builder().setRegion(it).build().getDisplayCountry(Locale.ENGLISH)) }
}

internal fun radioCountryCode(query: String): String? = radioSearchKey(query).let { key ->
    countryAliases[key] ?: countriesByName[key]
}

internal fun matchesRadio(station: RadioStation, query: String, category: RadioCategory): Boolean {
    val term = radioSearchKey(query)
    val metadata = listOf(station.name, station.country, station.countryCode, station.city, station.state, station.language, station.tags)
    val words = query.trim().split(Regex("\\s+")).map(::radioSearchKey).filter(String::isNotBlank)
    val allMetadata = radioSearchKey(metadata.joinToString(" "))
    if (term.isNotBlank()) {
        val country = radioCountryCode(query)
        return (country != null && country == (isoRadioCountry(station.countryCode) ?: isoRadioCountry(station.country))) || metadata.any { term in radioSearchKey(it) } ||
            (words.size > 1 && words.all { it in allMetadata })
    }
    return when (category) {
        RadioCategory.NEWS -> station.radioGenre() == "News"
        RadioCategory.MUSIC -> station.radioGenre() == "Music"
        RadioCategory.TALK -> station.radioGenre() == "Talk" ||
            (station.radioGenre() == "Sports" && "talk" in radioSearchKey(station.tags))
        RadioCategory.LANGUAGES -> station.language.isNotBlank()
        RadioCategory.COUNTRIES -> station.country.isNotBlank()
        RadioCategory.POPULAR -> true
    }
}

internal fun mergeRadioStations(query: String, stations: List<RadioStation>, preferNorthAmericanEnglish: Boolean = false): List<RadioStation> {
    val term = radioSearchKey(query)
    val english = RadioFilters(language = "English")
    val sorted = stations.sortedWith(compareByDescending<RadioStation> {
        query.isBlank() && it.stationUuid.startsWith("curated_")
    }.thenByDescending {
        preferNorthAmericanEnglish && isoRadioCountry(it.country) in setOf("CA", "US") && english.matches(it)
    }.thenByDescending {
        val name = radioSearchKey(it.name)
        when {
            term.isBlank() -> 0
            name == term -> 3
            name.startsWith(term) -> 2
            matchesRadio(it, query, RadioCategory.POPULAR) -> 1
            else -> 0
        }
    }.thenByDescending { it.reliability })
    val groups = mutableListOf<RadioStation?>()
    val aliases = mutableMapOf<String, Int>()
    for (station in sorted) {
        val country = isoRadioCountry(station.countryCode) ?: isoRadioCountry(station.country)
        val area = radioSearchKey(cleanRadioMetadata(station.city).ifBlank { cleanRadioMetadata(station.state) })
        val name = radioSearchKey(station.name)
        val keys = station.streamCandidates().map { "url:$it" } + "id:${station.stationUuid}" +
            listOfNotNull(country?.takeIf { name.isNotEmpty() }?.let { "station:$name:$it:$area" })
        val matches = keys.mapNotNull(aliases::get).distinct().sorted()
        val first = matches.firstOrNull()
        val index = first ?: groups.size
        if (first == null) groups.add(station)
        else {
            var combined = groups[first] ?: station
            for (other in matches.drop(1)) {
                groups[other]?.let { combined = combineRadioMetadata(combined, it) }
                groups[other] = null
            }
            if (matches.size > 1) aliases.replaceAll { _, owner -> if (owner in matches) first else owner }
            groups[first] = combineRadioMetadata(combined, station)
        }
        for (key in keys) aliases[key] = index
    }
    return groups.filterNotNull()
}

internal fun RadioStation.streamCandidates(): List<String> =
    (listOf(streamUrl) + alternativeStreams).mapNotNull(::validRadioUrl).distinct()

internal fun combineRadioMetadata(primary: RadioStation, other: RadioStation): RadioStation {
    fun mergeLabels(first: String, second: String) = (first + "," + second).split(',')
        .map(::cleanRadioMetadata).filter(String::isNotBlank).distinctBy(::radioSearchKey).joinToString(",")
    fun prefer(first: String, second: String) = first.takeIf { cleanRadioMetadata(it).isNotEmpty() }.orEmpty().ifBlank { second }
    return primary.copy(
        country = prefer(primary.country, other.country),
        countryCode = prefer(primary.countryCode, other.countryCode),
        state = prefer(primary.state, other.state),
        city = prefer(primary.city, other.city),
        genre = prefer(primary.genre, other.genre),
        language = mergeLabels(primary.language, other.language).take(120),
        tags = mergeLabels(primary.tags, other.tags).take(240),
        favicon = primary.favicon.ifBlank { other.favicon },
        sourceWebsite = primary.sourceWebsite.ifBlank { other.sourceWebsite },
        alternativeStreams = (primary.streamCandidates() + other.streamCandidates()).distinct()
            .filterNot { it == validRadioUrl(primary.streamUrl) }.take(4)
    )
}
