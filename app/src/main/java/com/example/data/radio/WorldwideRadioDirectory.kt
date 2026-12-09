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
import org.xmlpull.v1.XmlPullParser
import java.io.StringReader
import java.text.Normalizer
import java.util.Locale

enum class RadioCategory(val title: String) {
    POPULAR("Popular"), NEWS("News"), MUSIC("Music"), TALK("Talk"), LANGUAGES("Languages"), COUNTRIES("Countries")
}

internal data class RadioSearchUpdate(val stations: List<RadioStation>, val anySourceAvailable: Boolean)

private data class DirectorySnapshot(val stations: List<RadioStation>, val loadedAt: Long = System.currentTimeMillis()) {
    fun fresh(now: Long, maxAge: Long) = now - loadedAt in 0 until maxAge
}

internal class WorldwideRadioDirectory(private val radioBrowser: RadioBrowserApi) {
    private val browserCache = LinkedHashMap<Pair<String, RadioCategory>, DirectorySnapshot>()
    private val xiphLock = Mutex()
    private var xiphSnapshot: DirectorySnapshot? = null

    fun search(query: String, category: RadioCategory, refresh: Boolean = false): Flow<RadioSearchUpdate> = flow {
        val key = query.lowercase(Locale.ROOT) to category
        val now = System.currentTimeMillis()
        val previous = synchronized(browserCache) { browserCache[key] }
        val browserFresh = !refresh && previous?.fresh(now, 5 * 60_000) == true
        val browser = if (browserFresh) emptyFlow() else flow {
            val stations = radioResult { radioBrowser.searchStations(query, category) }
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
            }?.filter { matchesRadio(it, query, category) }?.take(75))
        }
        val official = paradisePlaylists.filter { matchesRadio(it, query, category) }
        val results = mutableMapOf(0 to previous?.stations, 2 to official)
        if (official.isNotEmpty() || previous != null) emit(RadioSearchUpdate(
            mergeRadioStations(query, previous?.stations.orEmpty() + official), previous != null
        ))
        merge(browser, xiph).collect { (source, stations) ->
            if (stations != null) results[source] = stations
            emit(RadioSearchUpdate(
                mergeRadioStations(query, results.values.filterNotNull().flatten()).take(150),
                results.any { (source, list) -> source != 2 && list != null }
            ))
        }
    }.flowOn(Dispatchers.IO)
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
    "thenetherlands" to "NL"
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
        RadioCategory.MUSIC -> "music" in radioSearchKey(station.tags)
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
