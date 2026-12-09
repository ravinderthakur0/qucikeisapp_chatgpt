package com.example.data.radio

import android.util.Xml
import com.example.data.rss.stableArticleId
import com.example.model.RadioStation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.StringReader
import java.text.Normalizer
import java.util.Locale

enum class RadioCategory(val title: String) {
    POPULAR("Popular"), NEWS("News"), MUSIC("Music"), TALK("Talk"), LANGUAGES("Languages"), COUNTRIES("Countries")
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
    if (country != null && radioCountryCode(country)?.let { it == radioCountryCode(station.country) } != true) return false
    val acceptedLanguages = language?.let(::radioLanguageTerms)?.map(::radioSearchKey).orEmpty()
    val languageMatches = acceptedLanguages.isEmpty() ||
        (station.language + "," + station.tags).split(',', ';', '/', '|').any { metadata -> radioSearchKey(metadata) in acceptedLanguages }
    return languageMatches
}

internal data class RadioSearchUpdate(val stations: List<RadioStation>, val anySourceAvailable: Boolean)

private data class DirectorySnapshot(val stations: List<RadioStation>, val loadedAt: Long = System.currentTimeMillis()) {
    fun fresh(now: Long, maxAge: Long) = now - loadedAt in 0 until maxAge
}

internal class WorldwideRadioDirectory(private val radioBrowser: RadioBrowserApi) {
    private val browserCache = LinkedHashMap<Triple<String, RadioCategory, RadioFilters>, DirectorySnapshot>()
    private val onlineCache = LinkedHashMap<Pair<String, String?>, DirectorySnapshot>()
    private val xiphLock = Mutex()
    private var xiphSnapshot: DirectorySnapshot? = null

    suspend fun more(query: String, category: RadioCategory, filters: RadioFilters, page: Int): List<RadioStation>? =
        kotlinx.coroutines.withContext(Dispatchers.IO) {
            radioResult { radioBrowser.searchStations(query, category, filters, offset = page * 60) }
        }

    fun search(query: String, category: RadioCategory, filters: RadioFilters, refresh: Boolean = false): Flow<RadioSearchUpdate> = flow {
        val key = Triple(query.lowercase(Locale.ROOT), category, filters)
        val now = System.currentTimeMillis()
        val genre = when (category) {
            RadioCategory.NEWS, RadioCategory.MUSIC, RadioCategory.TALK -> category
            else -> RadioCategory.POPULAR
        }
        fun eligible(station: RadioStation) = filters.matches(station) && matchesRadio(station, "", genre)
        val previous = synchronized(browserCache) { browserCache[key] }
        val browserFresh = !refresh && previous?.fresh(now, 5 * 60_000) == true
        val browser = if (browserFresh) emptyFlow() else flow {
            val stations = radioResult { radioBrowser.searchStations(query, category, filters) }
            if (stations != null) synchronized(browserCache) {
                browserCache[key] = DirectorySnapshot(stations)
                if (browserCache.size > 35) browserCache.remove(browserCache.keys.first())
            }
            emit(0 to stations)
        }
        val xiph = flow {
            emit(1 to xiphLock.withLock {
                val cached = xiphSnapshot
                if (cached != null && cached.fresh(now, 30 * 60_000L)) cached.stations
                else radioResult {
                    parseIcecastDirectory(readRadioDocument("https://dir.xiph.org/yp.xml", 16_000_000))
                }?.also { xiphSnapshot = DirectorySnapshot(it) } ?: cached?.stations
            }?.filter { eligible(it) && matchesRadio(it, query, category) }?.take(75))
        }
        val onlineQuery = query.trim().ifBlank { filters.language?.let(::radioLanguageTerms)?.first().orEmpty() }.take(80)
        val onlineCountry = filters.country?.let(::radioCountryCode) ?: radioCountryCode(onlineQuery)
        val onlineText = onlineQuery.takeUnless { radioCountryCode(it) == onlineCountry && onlineCountry != null }.orEmpty()
        val onlineKey = onlineText.lowercase(Locale.ROOT) to onlineCountry
        val previousOnline = synchronized(onlineCache) { onlineCache[onlineKey] }
        val online = if ((onlineText.length < 2 && onlineCountry == null) || (!refresh && previousOnline?.fresh(now, 60 * 60_000L) == true)) {
            emptyFlow()
        } else flow {
            val stations = radioResult { searchOnlineRadios(onlineText, onlineCountry) }
            if (stations != null) synchronized(onlineCache) {
                onlineCache[onlineKey] = DirectorySnapshot(stations)
                if (onlineCache.size > 35) onlineCache.remove(onlineCache.keys.first())
            }
            emit(3 to stations)
        }
        val official = (paradisePlaylists + redFmStations).filter { eligible(it) && matchesRadio(it, query, category) }
        val results = mutableMapOf(0 to previous?.stations, 2 to official, 3 to previousOnline?.stations)
        fun mergedResults() = mergeRadioStations(query, results.values.filterNotNull().flatten().filter(::eligible))
        if (official.isNotEmpty() || previous != null || previousOnline != null) emit(RadioSearchUpdate(
            mergedResults(),
            previous != null || previousOnline != null
        ))
        merge(browser, xiph, online).collect { (source, stations) ->
            if (stations != null) results[source] = stations
            emit(RadioSearchUpdate(
                mergedResults(),
                results.any { (source, list) -> source != 2 && list != null }
            ))
        }
    }.flowOn(Dispatchers.IO)
}

internal const val ONLINE_RADIOS_ATTRIBUTION_URL = "https://www.onlineradios.app/radio-api"

private suspend fun searchOnlineRadios(query: String, countryCode: String?): List<RadioStation> {
    val url = "https://www.onlineradios.app/api/v1/stations".toHttpUrl().newBuilder()
        .addQueryParameter("limit", "60")
        .apply {
            if (query.length >= 2) addQueryParameter("q", query)
            if (countryCode != null) addQueryParameter("country", countryCode.lowercase(Locale.ROOT))
        }.build()
    val stations = JSONObject(readRadioDocument(url.toString(), 512_000)).getJSONArray("stations")
    return buildList {
        for (index in 0 until stations.length()) {
            val station = stations.optJSONObject(index) ?: continue
            val id = station.optLong("id")
            val name = station.optString("name").trim().take(145)
            val streamUrl = validRadioUrl(station.optString("stream_url")) ?: continue
            val codec = if (station.isNull("content_type")) ""
                else station.optString("content_type").substringAfter('/').uppercase(Locale.ROOT)
            if (id <= 0L || name.isBlank() || !supportedRadioCodec(codec, station.optBoolean("hls"))) continue
            val region = station.optString("country")
            val country = if (region.length == 2 && region.all { it.isLetter() }) {
                runCatching { Locale.Builder().setRegion(region).build().getDisplayCountry(Locale.ENGLISH) }.getOrDefault(region)
            } else ""
            val tags = station.optJSONArray("tags")
            add(RadioStation(
                stationUuid = "online_$id", name = name, streamUrl = streamUrl, country = country,
                tags = (0 until (tags?.length() ?: 0)).joinToString(",") { tags?.optString(it).orEmpty() }.take(240),
                codec = codec, reliability = 1,
                sourceWebsite = validRadioUrl(station.optString("website"))
                    ?: validRadioUrl(station.optString("station_url")).orEmpty()
            ))
        }
    }
}

// Radio Paradise publishes these playlists for third-party players. Playback resolves their audio URLs.
private val redFmStations = listOf(
    RadioStation("official_redfm_calgary", "RED FM 106.7 · Calgary (CKYR-FM)",
        "https://ice10.securenetsystems.net/CKYR", "Canada", state = "Alberta",
        tags = "news,talk,music,South Asian", language = "Punjabi,Hindi",
        sourceWebsite = "https://redfm.ca/en-ca/calgary"),
    RadioStation("official_redfm_toronto", "RED FM 88.9 · Toronto (CIRV-FM)",
        "https://ice9.securenetsystems.net/CIRVFM", "Canada", state = "Ontario",
        tags = "news,talk,music,South Asian", language = "Punjabi,Hindi",
        sourceWebsite = "https://redfm.ca/en-ca/toronto")
)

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

internal fun parseIcecastDirectory(document: String): List<RadioStation> {
    val parser = Xml.newPullParser()
    parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
    parser.setInput(StringReader(document))
    val values = mutableMapOf<String, String>()
    val tags = setOf("server_name", "listen_url", "server_type", "bitrate", "genre")
    val stations = mutableListOf<RadioStation>()
    while (parser.eventType != XmlPullParser.END_DOCUMENT && stations.size < 8_000) {
        when (parser.eventType) {
            XmlPullParser.START_TAG -> when (parser.name) {
                "entry" -> values.clear()
                in tags -> {
                    val key = parser.name
                    values[key] = parser.nextText()
                }
            }
            XmlPullParser.END_TAG -> if (parser.name == "entry") {
                val url = validRadioUrl(values["listen_url"].orEmpty())
                val name = values["server_name"].orEmpty().trim().take(145)
                val codec = values["server_type"].orEmpty().substringAfter('/').uppercase(Locale.ROOT)
                if (url != null && name.isNotBlank() && supportedRadioCodec(codec)) {
                    stations.add(RadioStation("ice_${stableArticleId(url).take(32)}", name, url, "",
                        tags = values["genre"].orEmpty().take(240), codec = codec,
                        bitrate = (values["bitrate"]?.toIntOrNull() ?: 0).coerceIn(0, 2000)))
                }
            }
        }
        parser.next()
    }
    return stations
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
    val metadata = listOf(station.name, station.country, station.state, station.language, station.tags)
    if (term.isNotBlank()) {
        val country = radioCountryCode(query)
        return (country != null && country == radioCountryCode(station.country)) || metadata.any { term in radioSearchKey(it) }
    }
    return when (category) {
        RadioCategory.NEWS -> "news" in radioSearchKey(station.tags)
        RadioCategory.MUSIC -> listOf("music", "rock", "pop", "jazz", "classical", "dance", "country", "hiphop")
            .any { it in radioSearchKey(station.tags) }
        RadioCategory.TALK -> "talk" in radioSearchKey(station.tags)
        RadioCategory.LANGUAGES -> station.language.isNotBlank()
        RadioCategory.COUNTRIES -> station.country.isNotBlank()
        RadioCategory.POPULAR -> true
    }
}

internal fun mergeRadioStations(query: String, stations: List<RadioStation>): List<RadioStation> {
    val term = radioSearchKey(query)
    val sorted = stations.sortedWith(compareByDescending<RadioStation> {
        val name = radioSearchKey(it.name)
        when {
            term.isBlank() -> 0
            name == term -> 3
            name.startsWith(term) -> 2
            matchesRadio(it, query, RadioCategory.POPULAR) -> 1
            else -> 0
        }
    }.thenByDescending { it.reliability })
    val urls = mutableSetOf<String>()
    val ids = mutableSetOf<String>()
    val identities = mutableSetOf<String>()
    return sorted.filter { station ->
        val identity = radioSearchKey(station.name).takeIf { it.isNotBlank() }?.let {
            "$it|${radioSearchKey(station.country)}|${radioSearchKey(station.state)}"
        }
        if (station.stationUuid in ids || station.streamUrl in urls || identity in identities) {
            false
        } else {
            ids.add(station.stationUuid)
            urls.add(station.streamUrl)
            if (identity != null) identities.add(identity)
            true
        }
    }
}
