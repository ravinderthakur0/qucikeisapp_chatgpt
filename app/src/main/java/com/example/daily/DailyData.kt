package com.example.daily

import android.content.Context
import android.location.Location
import com.example.model.NewsRegion
import com.example.ui.screens.currentApproximateLocation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.TimeUnit
import quickies.core.ReaderCore

internal data class ForecastCity(
    val name: String, val province: String, val lat: Double, val lon: Double,
    val siteId: String, val aliases: List<String>
)

internal data class HourlyWeather(val time: Instant, val temperature: Double, val precipitation: Int?, val icon: Int?)
internal data class WeatherAlert(val title: String, val url: String, val expires: Instant)
internal data class DailyWeather(
    val time: Instant, val temperature: Double?, val condition: String?, val icon: Int?,
    val high: Double?, val low: Double?, val hours: List<HourlyWeather>, val sunrise: Instant?, val sunset: Instant?,
    val feelsLike: Double?, val alerts: List<WeatherAlert>
)

internal class DailyData(private val context: Context) {
    private val prefs = context.getSharedPreferences("quickies_daily", Context.MODE_PRIVATE)
    private val client = OkHttpClient.Builder().callTimeout(9, TimeUnit.SECONDS).build()
    private val content by lazy {
        runCatching { context.assets.open("daily.json").bufferedReader().use { JSONObject(it.readText()) } }.getOrDefault(JSONObject())
    }
    val cities: List<ForecastCity> by lazy {
        runCatching { context.assets.open("weather-geomet-sites.json").bufferedReader().use {
            val rows = JSONArray(it.readText())
            List(rows.length()) { i ->
                val row = rows.getJSONArray(i)
                val aliases = row.getJSONArray(5)
                ForecastCity(row.getString(0), row.getString(1), row.getDouble(2), row.getDouble(3),
                    row.getString(4), List(aliases.length()) { aliases.getString(it) })
            }
        } }.getOrDefault(emptyList())
    }

    fun content(day: LocalDate): JSONObject? = content.optJSONObject(ReaderCore.dayKey(day.monthValue, day.dayOfMonth))
    fun city(region: String): ForecastCity? {
        val selection = prefs.getString("city_$region", null) ?: return null
        return cities.firstOrNull { it.province == region && it.siteId == selection }
            ?: cities.firstOrNull { it.province == region &&
                (selection == "$region/${it.name}" || selection.substringAfter('/') in it.aliases) }
    }

    fun save(city: ForecastCity) = prefs.edit().putString("city_${city.province}", city.siteId).apply()
    fun enabled(section: String) = prefs.getBoolean("section_$section", true)
    fun setEnabled(section: String, value: Boolean) = prefs.edit().putBoolean("section_$section", value).apply()

    suspend fun resolveWeatherCity(region: NewsRegion?): ForecastCity? {
        region?.let { city(it.key) }?.let { return it }
        val position = currentApproximateLocation(context) ?: return null
        val available = cities.filter { region == null || it.province == region.key }
        return nearestWeatherCity(available, position)
    }

    suspend fun weather(city: ForecastCity): DailyWeather? = withContext(Dispatchers.IO) {
        val url = "https://api.weather.gc.ca/collections/citypageweather-realtime/items".toHttpUrl()
            .newBuilder().addPathSegment(city.siteId).build().toString()
        val data = cached("weather_site_${city.siteId}", url, TimeUnit.MINUTES.toMillis(30)) ?: return@withContext null
        val w = data.optJSONObject("properties")?.takeIf { data.optString("id") == city.siteId }
            ?: return@withContext null
        val now = Instant.now()
        val current = w.optJSONObject("currentConditions")
        val hourly = w.optJSONObject("hourlyForecastGroup")?.optJSONArray("hourlyForecasts")
        val hours = (0 until (hourly?.length() ?: 0)).mapNotNull { i ->
            val row = hourly?.optJSONObject(i) ?: return@mapNotNull null
            val time = row.optString("timestamp").instant() ?: return@mapNotNull null
            val temperature = row.value("temperature") ?: return@mapNotNull null
            val precipitation = row.value("lop")?.takeIf { it in 0.0..100.0 }?.toInt()
            HourlyWeather(time, temperature, precipitation, row.weatherIcon())
        }
        val timezone = ZoneId.systemDefault()
        val today = now.atZone(timezone).toLocalDate()
        val forecast = w.optJSONObject("forecastGroup")
        val forecastDay = forecast?.en("timestamp")?.instant()?.atZone(timezone)?.toLocalDate()
        val periods = forecast?.optJSONArray("forecasts")
        val temperatures = (0 until (periods?.length() ?: 0)).flatMap { i ->
            val row = periods?.optJSONObject(i)
            val period = row?.optJSONObject("period")?.en("textForecastName").orEmpty()
            val weekday = java.time.DayOfWeek.entries.firstOrNull {
                period.substringBefore(' ').equals(it.name, ignoreCase = true)
            }
            val periodDay = when {
                period in listOf("Today", "Tonight", "This evening", "This afternoon") -> forecastDay
                weekday != null -> forecastDay?.with(java.time.temporal.TemporalAdjusters.nextOrSame(weekday))
                else -> null
            }
            val entries = row?.optJSONObject("temperatures")?.optJSONArray("temperature")
            if (periodDay != today) emptyList()
            else (0 until (entries?.length() ?: 0)).mapNotNull { index -> entries?.optJSONObject(index) }
        }
        val high = temperatures.firstOrNull { it.en("class") == "high" }?.optJSONObject("value")?.optDouble("en")?.takeIf(Double::isFinite)
        val low = temperatures.firstOrNull { it.en("class") == "low" }?.optJSONObject("value")?.optDouble("en")?.takeIf(Double::isFinite)
        val rise = w.optJSONObject("riseSet")
        val dataTime = current?.en("timestamp")?.instant() ?: w.optString("lastUpdated").instant() ?: return@withContext null
        if (Duration.between(dataTime, now).toHours() >= 12 || current?.value("temperature") == null) return@withContext null
        DailyWeather(dataTime, current?.value("temperature"), current?.en("condition")?.ifBlank { null },
            current?.weatherIcon(),
            high, low,
            hours.filter { it.time >= now }.take(4), rise?.en("sunrise")?.instant(), rise?.en("sunset")?.instant(),
            current?.value("humidex") ?: current?.value("windChill"), activeWeatherAlerts(w.optJSONArray("warnings"), now))
    }

    suspend fun cadUsd(): DailyRate? = withContext(Dispatchers.IO) {
        val quotes = cached("fx_ecb_cad", quickies.core.DailyMarket.referenceUrl, TimeUnit.HOURS.toMillis(8), ::parseDailyRates)
            ?.optJSONArray("quotes") ?: return@withContext null
        val current = quotes.optJSONObject(0) ?: return@withContext null
        val date = current.optString("date")
        val age = runCatching { java.time.temporal.ChronoUnit.DAYS.between(LocalDate.parse(date), LocalDate.now()) }
            .getOrDefault(99L)
        if (age !in 0..10) return@withContext null
        val value = current.optDouble("value")
        val previous = quotes.optJSONObject(1)?.optDouble("value")
        val history = (0 until quotes.length()).mapNotNull { index ->
            quotes.optJSONObject(index)?.optDouble("value")?.takeIf { it.isFinite() && it > 0 }
        }.asReversed()
        DailyRate(value, date, previous?.let { quickies.core.DailyMarket.change(value, it) }, history)
    }

    private fun cached(key: String, url: String, ttl: Long,
        parse: (String) -> JSONObject? = { JSONObject(it) }): JSONObject? {
        fun fromDisk() = prefs.getString(key, null)?.let { runCatching { JSONObject(it) }.getOrNull() }
        val now = System.currentTimeMillis()
        if (now - prefs.getLong("${key}_attempt", 0L) < ttl) return fromDisk()
        prefs.edit().putLong("${key}_attempt", now).apply()
        return runCatching {
            client.newCall(Request.Builder().url(url).header("User-Agent", "Quickies/2.1").build()).execute().use { response ->
                if (!response.isSuccessful) return@use null
                val source = response.body?.source() ?: return@use null
                if (source.request(750_001)) return@use null
                parse(source.readUtf8())?.also { prefs.edit().putString(key, it.toString()).apply() }
            }
        }.getOrNull() ?: fromDisk()
    }
}

internal fun activeWeatherAlerts(rows: JSONArray?, now: Instant): List<WeatherAlert> =
    (0 until (rows?.length() ?: 0)).mapNotNull { index ->
        val alert = rows?.optJSONObject(index) ?: return@mapNotNull null
        val issued = alert.en("eventIssue").instant()
        if (issued != null && issued > now) return@mapNotNull null
        val title = alert.en("description").trim().takeIf(String::isNotEmpty) ?: return@mapNotNull null
        val url = alert.en("url").takeIf { it.startsWith("https://weather.gc.ca/") } ?: return@mapNotNull null
        val expiry = alert.en("expiryTime").instant()?.takeIf { it > now } ?: return@mapNotNull null
        WeatherAlert(title, url, expiry)
    }.distinctBy(WeatherAlert::url)

private fun JSONObject.weatherIcon(): Int? = optJSONObject("iconCode")?.optInt("value", -1)?.takeIf { it >= 0 }

private fun JSONObject.en(key: String): String = optJSONObject(key)?.optString("en").orEmpty()
private fun JSONObject.value(key: String): Double? =
    optJSONObject(key)?.optJSONObject("value")?.optDouble("en")?.takeIf(Double::isFinite)
private fun String.instant(): Instant? = runCatching { Instant.parse(this) }.getOrNull()

internal fun nearestWeatherCity(cities: List<ForecastCity>, location: Location): ForecastCity? {
    val distance = FloatArray(1)
    return cities.map { city ->
        Location.distanceBetween(location.latitude, location.longitude, city.lat, city.lon, distance)
        city to distance[0]
    }.minByOrNull { it.second }?.takeIf { it.second <= 85_000f }?.first
}
