package com.example.data.radio

import com.example.model.RadioStation
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONArray
import java.io.IOException
import java.util.Locale

class RadioBrowserApi {
    private val mirrors = listOf("de1.api.radio-browser.info", "all.api.radio-browser.info")

    internal suspend fun searchStations(query: String, category: RadioCategory, filters: RadioFilters, offset: Int): RadioPage = supervisorScope {
        val fields = radioSearchFields(query, category, filters)
        if (fields.isEmpty()) return@supervisorScope RadioPage(emptyList())
        val responses = fields.map { field ->
            async { withTimeoutOrNull(14_000) { radioResult { searchMirrors(field, offset) } } }
        }.awaitAll()
        if (responses.all { it == null }) throw IOException("Radio Browser is unavailable")
        val pages = responses.filterNotNull()
        RadioPage(pages.flatMap { it.stations }, pages.firstNotNullOfOrNull { it.next })
    }

    private suspend fun searchMirrors(filters: Map<String, String>, offset: Int): RadioPage {
        var lastError: Exception? = null
        for (mirror in mirrors) {
            try {
                val url = "https://$mirror/json/stations/search".toHttpUrl().newBuilder()
                    .addQueryParameter("hidebroken", "true")
                    .addQueryParameter("order", "votes")
                    .addQueryParameter("reverse", "true")
                    .addQueryParameter("limit", "40")
                    .addQueryParameter("offset", offset.toString())
                filters.forEach { (field, value) -> url.addQueryParameter(field, value) }
                return parseStations(readRadioDocument(url.build().toString(), 512_000), offset)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                lastError = failure
            }
        }
        throw IOException("Radio Browser is unavailable", lastError)
    }

    private fun parseStations(jsonText: String, offset: Int): RadioPage {
        val array = JSONArray(jsonText)
        val stations = buildList {
            for (index in 0 until array.length()) {
                val station = array.optJSONObject(index) ?: continue
                val id = station.optString("stationuuid")
                val name = station.optString("name").trim()
                val url = validRadioUrl(station.optString("url_resolved")) ?: validRadioUrl(station.optString("url"))
                val codec = station.optString("codec").uppercase(Locale.ROOT)
                if (id.isBlank() || name.isBlank() || url == null ||
                    !supportedRadioCodec(codec, station.optInt("hls") == 1)) continue
                add(RadioStation(
                    stationUuid = id.take(120), name = name.take(145), streamUrl = url,
                    country = station.optString("country").take(95),
                    state = station.optString("state").take(95), tags = station.optString("tags").take(240),
                    favicon = validRadioUrl(station.optString("favicon")).orEmpty(),
                    codec = codec, bitrate = station.optInt("bitrate").coerceIn(0, 2000),
                    language = station.optString("language").take(120), reliability = 1,
                    countryCode = station.optString("countrycode"), city = station.optString("city").take(95),
                    alternativeStreams = listOfNotNull(validRadioUrl(station.optString("url"))).filter { it != url }
                ))
            }
        }
        return RadioPage(stations, (offset + 40).toString().takeIf { array.length() == 40 })
    }
}

internal fun radioSearchFields(
    query: String,
    category: RadioCategory,
    filters: RadioFilters = RadioFilters()
): List<Map<String, String>> {
    val options = radioQueryFields(query, category)
    val genre = when (category) {
        RadioCategory.NEWS, RadioCategory.MUSIC, RadioCategory.TALK -> category.title.lowercase(Locale.ROOT)
        else -> null
    }
    val countryCode = filters.country?.let(::radioCountryCode)
    val languages = filters.language?.let(::radioLanguageTerms) ?: listOf(null)
    val requests = languages.flatMap { language ->
        options.filterNot { candidate ->
            (language != null && candidate["language"]?.let { it != language } == true) ||
                (countryCode != null && ("country" in candidate ||
                    candidate["countrycode"]?.let { it != countryCode } == true))
        }.map { candidate ->
            candidate.toMutableMap().apply {
                if (countryCode != null) {
                    put("countrycode", countryCode)
                }
                if (language != null) put("language", language)
                if (genre != null) {
                    val extraTag = remove("tag")
                    if (extraTag == null || extraTag == genre) put("tag", genre)
                    else put("tagList", "$genre,$extraTag")
                }
            }
        }
    }.distinct()
    if (query.isNotBlank() || filters != RadioFilters()) return requests
    return requests.flatMap { fields ->
        listOf("CA", "US").map { fields + mapOf("countrycode" to it, "language" to "english") } + listOf(fields)
    }
}

private fun radioQueryFields(query: String, category: RadioCategory): List<Map<String, String>> {
    val term = query.trim()
    if (term.isBlank()) return listOf(when (category) {
        RadioCategory.NEWS, RadioCategory.MUSIC, RadioCategory.TALK ->
            mapOf("tag" to category.title.lowercase(Locale.ROOT))
        RadioCategory.LANGUAGES, RadioCategory.COUNTRIES, RadioCategory.POPULAR -> emptyMap()
    })
    val simple = radioSearchKey(term)
    val directoryTerm = term.lowercase(Locale.ROOT)
    val names = when (simple) {
        "redfm" -> listOf("RED FM", "REDFM")
        else -> listOf(term)
    }
    val country = radioCountryCode(term)?.let { mapOf("countrycode" to it) } ?: mapOf("country" to term)
    return when (category) {
        RadioCategory.LANGUAGES -> listOf(mapOf("language" to directoryTerm), mapOf("tag" to directoryTerm))
        RadioCategory.COUNTRIES -> listOf(country, mapOf("state" to term), mapOf("name" to term))
        else -> buildList {
            names.forEach { add(mapOf("name" to it)) }
            add(mapOf("language" to directoryTerm))
            add(country)
            add(mapOf("state" to term))
            add(mapOf("tag" to directoryTerm))
        }
    }
}
