package com.example.data.radio

import android.content.SharedPreferences
import com.example.model.RadioStation
import org.json.JSONArray
import org.json.JSONObject

internal class LocalRadioStations(private val prefs: SharedPreferences?) {
    fun stations(): List<RadioStation> = read("manual_radio_stations")
    fun recent(): List<RadioStation> = read("recent_radio_stations")
    fun favorites(): Set<String> = prefs?.getStringSet("manual_radio_favorites", emptySet()).orEmpty().toSet()

    fun save(station: RadioStation) {
        val current = stations()
        val index = current.indexOfFirst { it.stationUuid == station.stationUuid }
        val updated = if (index < 0) {
            require(current.size < 200) { "The custom station list is full." }
            current + station
        } else current.toMutableList().apply { set(index, station) }
        prefs?.edit()?.putString("manual_radio_stations", serialize(updated))
            ?.putString("recent_radio_stations", serialize(recent().map { if (it.stationUuid == station.stationUuid) station else it }))
            ?.apply()
    }

    fun delete(id: String) {
        prefs?.edit()?.putString("manual_radio_stations", serialize(stations().filterNot { it.stationUuid == id }))
            ?.putString("recent_radio_stations", serialize(recent().filterNot { it.stationUuid == id }))
            ?.putStringSet("manual_radio_favorites", favorites() - id)?.apply()
    }

    fun toggleFavorite(id: String) {
        val favoriteIds = favorites()
        prefs?.edit()?.putStringSet("manual_radio_favorites", if (id in favoriteIds) favoriteIds - id else favoriteIds + id)?.apply()
    }

    fun recordPlayback(station: RadioStation) {
        val resolved = stations().firstOrNull { it.stationUuid == station.stationUuid } ?: station
        val updated = listOf(resolved) + recent().filterNot {
            it.stationUuid == station.stationUuid || it.streamUrl == station.streamUrl
        }
        prefs?.edit()?.putString("recent_radio_stations", serialize(updated.take(24)))?.apply()
    }

    private fun read(key: String): List<RadioStation> = runCatching {
        val data = JSONArray(prefs?.getString(key, "[]") ?: "[]")
        buildList {
            for (index in 0 until data.length()) {
                val json = data.optJSONObject(index) ?: continue
                val id = json.optString("id")
                val url = validRadioUrl(json.optString("url")) ?: continue
                if (id.isBlank()) continue
                add(RadioStation(id, json.optString("name"), url, json.optString("country"),
                    json.optString("state"), json.optString("tags"), json.optString("favicon"),
                    json.optString("codec"), json.optInt("bitrate"), json.optString("language"),
                    json.optInt("reliability"), json.optString("sourceWebsite"),
                    json.optString("city"), json.optString("countryCode"), json.optString("genre"),
                    json.optJSONArray("alternativeStreams")?.let { urls ->
                        (0 until urls.length()).mapNotNull { validRadioUrl(urls.optString(it)) }.take(4)
                    }.orEmpty()))
            }
        }
    }.getOrDefault(emptyList())

    private fun serialize(stations: List<RadioStation>) = JSONArray(stations.map { station ->
        JSONObject().put("id", station.stationUuid).put("name", station.name).put("url", station.streamUrl)
            .put("country", station.country).put("state", station.state).put("tags", station.tags)
            .put("favicon", station.favicon).put("codec", station.codec).put("bitrate", station.bitrate)
            .put("language", station.language).put("reliability", station.reliability).put("sourceWebsite", station.sourceWebsite)
            .put("city", station.city).put("countryCode", station.countryCode).put("genre", station.genre)
            .put("alternativeStreams", JSONArray(station.alternativeStreams))
    }).toString()
}

internal fun RadioStation.isManualRadioStation(): Boolean = stationUuid.startsWith("manual_")
