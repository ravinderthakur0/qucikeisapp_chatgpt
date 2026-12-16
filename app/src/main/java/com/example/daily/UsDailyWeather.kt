package com.example.daily

import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.util.Locale

private const val NWS = "https://api.weather.gov"

internal suspend fun usWeather(
    place: DailyPlace.UnitedStates,
    read: suspend (key: String, url: String, ttl: Long) -> JSONObject?
): DailyWeather? = coroutineScope {
    val point = String.format(Locale.ROOT, "%.2f,%.2f", place.latitude, place.longitude)
    val metadata = read("us_grid_$point", "$NWS/points/$point", 86_400_000)
        ?.optJSONObject("properties") ?: return@coroutineScope null
    val zone = runCatching { ZoneId.of(metadata.optString("timeZone")) }.getOrDefault(ZoneId.systemDefault())
    val now = Instant.now()
    val today = now.atZone(zone).toLocalDate()
    val hourly = async {
        metadata.nwsUrl("forecastHourly")?.let { read("us_hourly_$point", it, 20 * 60_000) }
            ?.optJSONObject("properties")?.optJSONArray("periods").objects()
    }
    val observation = async {
        val stations = metadata.nwsUrl("observationStations")?.let { read("us_stations_$point", it, 86_400_000) }
            ?.optJSONArray("features").objects()
        for (station in stations.take(2)) {
            val id = station.optJSONObject("properties")?.optString("stationIdentifier").orEmpty()
            if (!id.matches(Regex("[A-Z0-9]{3,12}"))) continue
            val entry = read("us_obs_$id", "$NWS/stations/$id/observations/latest", 12 * 60_000)
                ?.optJSONObject("properties") ?: continue
            val time = entry.optString("timestamp").asInstant() ?: continue
            if (entry.measure("temperature") != null && Duration.between(time, now).toMinutes() in -10..120) return@async entry
        }
        null
    }
    val sun = async {
        // USNO accepts local standard offset in hours and applies DST on request.
        val offset = zone.rules.getStandardOffset(now).totalSeconds / 3600.0
        val dst = zone.rules.isDaylightSavings(now)
        val url = "https://aa.usno.navy.mil/api/rstt/oneday?date=$today&coords=$point&tz=$offset&dst=$dst"
        val events = read("us_sun_${point}_$today", url, 86_400_000)
            ?.optJSONObject("properties")?.optJSONObject("data")?.optJSONArray("sundata").objects()
        fun time(phenomenon: String): Instant? = events.firstOrNull {
            it.optString("phen").equals(phenomenon, true)
        }?.optString("time")?.let { clock ->
            runCatching { today.atTime(LocalTime.parse(clock)).atZone(zone).toInstant() }.getOrNull()
        }
        time("Rise") to time("Set")
    }
    val alerts = async {
        read("us_alerts_$point", "$NWS/alerts/active?point=$point", 15 * 60_000)?.optJSONArray("features")
            .objects().mapNotNull { row ->
                val props = row.optJSONObject("properties") ?: return@mapNotNull null
                val expires = props.optString("expires").asInstant()?.takeIf { it > now } ?: return@mapNotNull null
                val title = props.optString("event").takeIf(String::isNotBlank) ?: return@mapNotNull null
                val link = row.nwsUrl("id") ?: props.nwsUrl("@id") ?: return@mapNotNull null
                WeatherAlert(title, link, expires)
            }.distinctBy(WeatherAlert::title)
    }

    val rows = hourly.await()
    val observed = observation.await()
    val hourNow = rows.firstOrNull { row ->
        val start = row.optString("startTime").asInstant()
        val end = row.optString("endTime").asInstant()
        start != null && end != null && now >= start && now < end
    }
    val temperature = observed?.measure("temperature") ?: hourNow?.hourTemperature()
        ?: return@coroutineScope null
    val (rise, set) = sun.await()
    val description = observed?.optString("textDescription")?.takeIf(String::isNotBlank)
        ?: hourNow?.optString("shortForecast")?.takeIf(String::isNotBlank)
    val icon = weatherIllustration(description, null, now, rise, set, hourNow?.optBoolean("isDaytime"))
    val hours = rows.mapNotNull { row ->
        val date = row.optString("startTime").asInstant()?.takeIf { it > now } ?: return@mapNotNull null
        val degrees = row.hourTemperature() ?: return@mapNotNull null
        val forecastIcon = weatherIllustration(row.optString("shortForecast"), null, date, rise, set, row.optBoolean("isDaytime"))
        HourlyWeather(date, degrees, row.measure("probabilityOfPrecipitation")?.takeIf { it in 0.0..100.0 }?.toInt(), forecastIcon)
    }.take(4)
    val temperaturesToday = rows.filter { it.optString("startTime").asInstant()?.atZone(zone)?.toLocalDate() == today }
        .mapNotNull(JSONObject::hourTemperature)
    val time = observed?.optString("timestamp")?.asInstant()
        ?: hourNow?.optString("startTime")?.asInstant() ?: now
    DailyWeather(time, temperature, description, icon, temperaturesToday.maxOrNull(), temperaturesToday.minOrNull(),
        hours, rise, set, observed?.measure("heatIndex") ?: observed?.measure("windChill"), alerts.await(),
        forecastOnly = observed == null, zone = zone)
}

private fun JSONObject.nwsUrl(key: String) = optString(key).takeIf { it.startsWith("$NWS/") }
private fun JSONArray?.objects() = (0 until (this?.length() ?: 0)).mapNotNull { this?.optJSONObject(it) }
private fun JSONObject.measure(key: String) = optJSONObject(key)?.optDouble("value")?.takeIf(Double::isFinite)

private fun JSONObject.hourTemperature(): Double? {
    val value = optDouble("temperature").takeIf(Double::isFinite) ?: return null
    return when (optString("temperatureUnit")) {
        "C" -> value
        "F" -> (value - 32) * 5 / 9
        else -> null
    }
}
private fun String.asInstant(): Instant? = runCatching {
    java.time.OffsetDateTime.parse(this).toInstant()
}.getOrNull()
