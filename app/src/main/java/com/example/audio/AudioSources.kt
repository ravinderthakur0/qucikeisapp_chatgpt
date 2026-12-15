package com.example.audio

import android.content.Context
import java.io.ByteArrayOutputStream
import java.util.Locale
import org.json.JSONObject

// The publisher URLs are listed in NASA's NASACast feed directory and the producers' own subscription pages.
internal val builtInAudio = listOf(
    AudioShow("https://feeds.acast.com/public/shows/dth", "Daily Tech Headlines",
        "Daily Tech News Show", "en", "US", artwork = "", site = "https://dailytechnewsshow.com/subscribe/",
        briefing = true, featured = true, terms = "Publisher-syndicated RSS"),
    AudioShow("https://www.spreaker.com/show/3549823/episodes/feed", "Modern Technology Watches",
        "Modern Technology Podcast Network", "en", category = "Culture",
        site = "https://modern.technology/open-sauce/", terms = "CC BY-SA 4.0"),

    AudioShow("https://www.hackerpublicradio.org/hpr_mp3.rss", "Hacker Public Radio",
        "Hacker Public Radio", "en", category = "Technology",
        site = "https://www.hackerpublicradio.org/contribute.html", terms = "CC BY-SA 4.0"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/curious-universe", "NASA’s Curious Universe",
        "NASA", "en", "US", "Education", site = "https://www.nasa.gov/podcasts/curious-universe/",
        featured = true, terms = "NASA"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/universo-curioso-de-la-nasa", "Universo curioso de la NASA",
        "NASA", "es", "US", "Education", site = "https://www.nasa.gov/rss-feeds/", terms = "NASA"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/houston-we-have-a-podcast", "Houston, We Have a Podcast",
        "NASA", "en", "US", "Education", site = "https://www.nasa.gov/podcasts/houston-we-have-a-podcast/", terms = "NASA"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/small-steps-giant-leaps", "Small Steps, Giant Leaps",
        "NASA", "en", "US", "Technology", site = "https://www.nasa.gov/rss-feeds/", terms = "NASA")
)

private const val bundledAudioByteLimit = 500_000
private const val bundledAudioEntryLimit = 1_500
private val bundledAudioLock = Any()
private val bundledAudioCountries = Locale.getISOCountries().toSet()
private val bundledAudioLanguage = Regex("[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*")
@Volatile private var bundledAudioCache: List<AudioShow>? = null

internal fun loadBundledAudio(context: Context): List<AudioShow> {
    bundledAudioCache?.let { return it }
    return synchronized(bundledAudioLock) {
        bundledAudioCache ?: try {
            context.assets.open("audio/catalogue-v1.json").use { input ->
                val bytes = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    val count = input.read(buffer)
                    if (count == -1) break
                    if (bytes.size() + count > bundledAudioByteLimit) {
                        return@use builtInAudio
                    }
                    bytes.write(buffer, 0, count)
                }
                parseBundledAudioJson(bytes.toString(Charsets.UTF_8.name()))
            }
        } catch (_: Exception) {
            builtInAudio
        }.also { bundledAudioCache = it }
    }
}

internal fun parseBundledAudioJson(text: String): List<AudioShow> {
    if (text.length > bundledAudioByteLimit || text.toByteArray(Charsets.UTF_8).size > bundledAudioByteLimit ||
        !hasBoundedAudioJsonDepth(text)) return builtInAudio
    return try {
        val root = JSONObject(text)
        if ((root.opt("schemaVersion") as? Number)?.toDouble() != 1.0) return builtInAudio
        val records = root.optJSONArray("sources") ?: return builtInAudio
        if (records.length() > bundledAudioEntryLimit) return builtInAudio
        val result = builtInAudio.toMutableList()
        val feedIndices = builtInAudio.mapIndexedNotNull { index, show ->
            canonicalAudioFeed(show.feed)?.let { it to index }
        }.toMap().toMutableMap()
        for (index in 0 until records.length()) {
            val record = records.optJSONObject(index) ?: continue
            val show = parseBundledAudioRecord(record) ?: continue
            val identities = show.aliases + show.feed
            val existingIndex = identities.mapNotNull(feedIndices::get).minOrNull()
            if (existingIndex == null) {
                identities.forEach { feedIndices[it] = result.size }
                result.add(show)
            } else {
                val original = result[existingIndex]
                val aliases = (original.aliases + identities) - original.feed
                if (aliases != original.aliases) result[existingIndex] = original.copy(aliases = aliases)
                identities.forEach { feedIndices[it] = existingIndex }
            }
        }
        result.toList()
    } catch (_: Exception) {
        builtInAudio
    }
}

private fun parseBundledAudioRecord(record: JSONObject): AudioShow? {
    val feed = record.audioString("feed", 2048, required = true)?.let(::canonicalAudioFeed) ?: return null
    val title = record.audioString("title", 256, required = true) ?: return null
    val publisher = record.audioString("publisher", 256) ?: return null
    val language = record.audioString("language", 35) ?: return null
    if (language.isNotEmpty() && !language.matches(bundledAudioLanguage)) return null
    val country = record.audioString("country", 2)?.uppercase(Locale.ROOT) ?: return null
    if (country.isNotEmpty() && country !in bundledAudioCountries) return null
    val category = record.audioString("category", 32, required = true) ?: return null
    if (category == "All" || category !in podcastCategories) return null
    val rawSite = record.audioString("site", 2048) ?: return null
    val site = if (rawSite.isEmpty()) "" else publicAudioUrl(rawSite) ?: return null
    val briefing = if (record.has("briefing")) record.opt("briefing") as? Boolean ?: return null else false
    val featured = if (record.has("featured")) record.opt("featured") as? Boolean ?: return null else false
    val number = if (record.has("priority")) record.opt("priority") as? Number ?: return null else 50
    val priority = number.toInt()
    if (number.toDouble() != priority.toDouble() || priority !in 0..1000) return null
    val terms = record.audioString("terms", 512) ?: return null
    val aliases = mutableSetOf<String>()
    if (record.has("aliases")) {
        val values = record.optJSONArray("aliases") ?: return null
        if (values.length() > 16) return null
        for (index in 0 until values.length()) {
            val raw = values.opt(index) as? String ?: return null
            val alias = canonicalAudioFeed(raw) ?: return null
            if (alias != feed) aliases.add(alias)
        }
    }
    return AudioShow(feed, title, publisher, language, country, category, site = site,
        briefing = briefing, featured = featured, priority = priority, terms = terms, aliases = aliases)
}

private fun JSONObject.audioString(key: String, limit: Int, required: Boolean = false): String? {
    val value = if (!has(key)) "" else opt(key) as? String ?: return null
    val trimmed = value.trim()
    if (trimmed.length > limit || trimmed.any(Char::isISOControl) || (required && trimmed.isEmpty())) return null
    return trimmed
}

private fun hasBoundedAudioJsonDepth(text: String): Boolean {
    var depth = 0
    var quoted = false
    var escaped = false
    for (character in text) {
        if (quoted) {
            if (escaped) escaped = false
            else if (character == '\\') escaped = true
            else if (character == '"') quoted = false
        } else when (character) {
            '"' -> quoted = true
            '{', '[' -> if (++depth > 6) return false
            '}', ']' -> if (--depth < 0) return false
        }
    }
    return !quoted && depth == 0
}

internal fun loadPopularPodcasts(context: android.content.Context, rows: List<AudioShow>): List<AudioShow> {
    return runCatching {
        val catalogue = context.assets.open("audio/popular-podcasts.json").bufferedReader().use {
            org.json.JSONObject(it.readText())
        }
        val featured = catalogue.getJSONObject("featured")
        val originals = rows.map { show ->
            val preference = featured.optJSONArray(show.title)?.takeUnless { show.briefing }
            if (preference == null) show else show.copy(featured = true, priority = preference.optInt(1, 10),
                keywords = preference.optString(0))
        }
        val additions = catalogue.getJSONArray("additions")
        val extra = (0 until additions.length()).mapNotNull { index ->
            val item = additions.optJSONObject(index) ?: return@mapNotNull null
            val feed = canonicalAudioFeed(item.optString("feed")) ?: return@mapNotNull null
            val title = item.optString("title")
            if (title.isBlank() || originals.any { it.feed == feed || it.aliases.contains(feed) }) return@mapNotNull null
            AudioShow(feed, title, item.optString("publisher"), item.optString("language"), item.optString("country"),
                item.optString("category"), site = publicAudioUrl(item.optString("site")).orEmpty(),
                featured = true, priority = item.optInt("priority", 20), keywords = item.optString("keywords"))
        }
        combineShows(originals + extra)
    }.getOrDefault(rows)
}
