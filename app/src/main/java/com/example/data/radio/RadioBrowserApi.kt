package com.example.data.radio

import android.net.Uri
import com.example.model.RadioStation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import java.util.Locale
import java.util.concurrent.TimeUnit

class RadioBrowserApi(
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(10, TimeUnit.SECONDS)
        .build()
) {
    private val mirrors = listOf(
        "https://de1.api.radio-browser.info",
        "https://nl1.api.radio-browser.info",
        "https://at1.api.radio-browser.info"
    )

    suspend fun searchStations(
        query: String,
        worldwide: Boolean,
        limit: Int = 50
    ): List<RadioStation> = withContext(Dispatchers.IO) {
        var lastError: Exception? = null
        val trimmedQuery = query.trim()

        for (base in mirrors) {
            try {
                val uriBuilder = Uri.parse("$base/json/stations/search").buildUpon()
                    .appendQueryParameter("hidebroken", "true")
                    .appendQueryParameter("order", "votes")
                    .appendQueryParameter("reverse", "true")
                    .appendQueryParameter("is_https", "true")
                    .appendQueryParameter("limit", limit.toString())

                if (!worldwide) {
                    uriBuilder.appendQueryParameter("countrycode", "CA")
                }
                if (trimmedQuery.isNotBlank()) {
                    uriBuilder.appendQueryParameter("name", trimmedQuery)
                }

                val request = Request.Builder()
                    .url(uriBuilder.build().toString())
                    .header("User-Agent", "QuickiesNewsAndroid/1.0")
                    .build()

                client.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) {
                        throw IllegalStateException("Radio directory HTTP ${response.code}")
                    }
                    val body = response.body?.string().orEmpty()
                    val parsed = parseStations(body)
                    if (parsed.isNotEmpty() || trimmedQuery.isNotBlank()) {
                        return@withContext parsed
                    }
                }
            } catch (e: Exception) {
                lastError = e
            }
        }
        throw lastError ?: IllegalStateException("Unable to reach Radio Browser directory.")
    }

    private fun parseStations(jsonText: String): List<RadioStation> {
        val array = JSONArray(jsonText)
        val result = mutableListOf<RadioStation>()
        val seenUrls = mutableSetOf<String>()

        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val uuid = obj.optString("stationuuid").trim()
                .replace(Regex("[^a-zA-Z0-9_\\-]"), "")
            val name = obj.optString("name").trim()
            val streamUrl = obj.optString("url_resolved").ifBlank { obj.optString("url") }.trim()
            val codec = obj.optString("codec").trim().uppercase(Locale.ROOT)
            val bitrate = obj.optInt("bitrate", 0)
            val country = obj.optString("country").trim().ifBlank { "Canada" }
            val state = obj.optString("state").trim()
            val tags = obj.optString("tags").trim()
            val favicon = obj.optString("favicon").trim()

            // Prefer secure HTTPS MP3/AAC/OGG/HLS streams compatible with Android MediaPlayer
            val supportedCodec = codec.isBlank() ||
                codec.contains("MP3") ||
                codec.contains("AAC") ||
                codec.contains("OGG") ||
                codec.contains("HLS")

            if (uuid.isNotBlank() &&
                name.isNotBlank() &&
                streamUrl.startsWith("https://") &&
                supportedCodec &&
                seenUrls.add(streamUrl)
            ) {
                result.add(
                    RadioStation(
                        stationUuid = uuid.take(120),
                        name = name.take(145),
                        streamUrl = streamUrl.take(990),
                        country = country.take(95),
                        state = state.take(95),
                        tags = tags.take(240),
                        favicon = favicon.take(990),
                        codec = codec.ifBlank { "MP3" }.take(35),
                        bitrate = bitrate.coerceIn(0, 2000)
                    )
                )
            }
        }
        return result
    }
}
