package com.example.daily

import android.content.Context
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
    val feelsLike: Double?, val alerts: List<WeatherAlert>,
    val forecastOnly: Boolean = false, val zone: ZoneId = ZoneId.systemDefault()
)

internal class DailyData(private val context: Context) {
    private val prefs = context.getSharedPreferences("quickies_daily", Context.MODE_PRIVATE)
    private val client = OkHttpClient.Builder().callTimeout(9, TimeUnit.SECONDS).build()
    private val content by lazy {
        runCatching { context.assets.open("daily.json").bufferedReader().use { JSONObject(it.readText()) } }.getOrDefault(JSONObject())
    }
    private fun calendarAsset(name: String): Map<String, JSONObject> = runCatching {
        val rows = context.assets.open(name).bufferedReader().use { JSONArray(it.readText()) }
        (0 until rows.length()).mapNotNull { rows.optJSONObject(it) }.associateBy { it.getString("date") }
    }.getOrDefault(emptyMap())

    private val facts by lazy { calendarAsset("daily_facts.json") }
    private val words by lazy { calendarAsset("daily_words.json") }
    private fun dayKey(day: LocalDate) = ReaderCore.dayKey(day.monthValue, day.dayOfMonth)
    fun fact(day: LocalDate) = facts[dayKey(day)]?.optString("fact")?.takeIf(String::isNotBlank)
    fun word(day: LocalDate) = words[dayKey(day)]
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
    fun enabled(section: String) = prefs.getBoolean(sectionPreference(section), true)
    fun setEnabled(section: String, value: Boolean) = prefs.edit().putBoolean(sectionPreference(section), value).apply()
    private fun sectionPreference(section: String) =
        "section_" + if (section == "Did You Know") "Today in history" else section

    fun automaticWeather() = prefs.getBoolean("automatic_weather", true)
    fun setAutomaticWeather(enabled: Boolean) {
        prefs.edit().putBoolean("automatic_weather", enabled).apply()
    }

    suspend fun weatherFor(place: DailyPlace): DailyWeather? = when (place) {
        is DailyPlace.Canada -> weather(place.city)
        is DailyPlace.UnitedStates -> usWeather(place, ::cachedWeatherJson)
    }

    private suspend fun cachedWeatherJson(key: String, url: String, ttl: Long): JSONObject? =
        withContext(Dispatchers.IO) { cached(key, url, ttl) }

    suspend fun weather(city: ForecastCity): DailyWeather? = withContext(Dispatchers.IO) {
        val url = "https://api.weather.gc.ca/collections/citypageweather-realtime/items".toHttpUrl()
            .newBuilder().addPathSegment(city.siteId).build().toString()
        val data = cached("weather_site_${city.siteId}", url, TimeUnit.MINUTES.toMillis(12)) ?: return@withContext null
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
            HourlyWeather(time, temperature, precipitation,
                weatherIllustration(row.en("condition"), row.weatherIcon(), time, null, null, row.weatherIcon()?.let { it !in 30..42 }))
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
        val observation = current?.en("timestamp")?.instant()
            ?.takeIf { Duration.between(it, now).toMinutes() in -10..120 && current?.value("temperature") != null }
        val hourlyRows = (0 until (hourly?.length() ?: 0)).mapNotNull { hourly?.optJSONObject(it) }
        val hourlyNow = hourlyRows.firstOrNull { row ->
            row.optString("timestamp").instant()?.let { Duration.between(it, now).toMinutes() in 0..59 } == true
        }
        val conditionForecast = hourlyNow ?: hourlyRows.firstOrNull { row ->
            row.optString("timestamp").instant()?.let { Duration.between(now, it).toMinutes() in 0..90 } == true
        }
        val predicted = if (observation == null) hourlyNow else null
        val temperature = if (observation != null) current?.value("temperature") else predicted?.value("temperature")
        val sunrise = rise?.en("sunrise")?.instant()
        val sunset = rise?.en("sunset")?.instant()
        val observedCondition = if (observation != null) current?.en("condition")?.takeIf(String::isNotBlank) else null
        val observedIcon = if (observation != null) current?.weatherIcon()?.takeIf(::weatherIconSupported) else null
        val projectedCondition = conditionForecast?.en("condition")?.takeIf(String::isNotBlank)
        val usingForecastArt = observedCondition == null && observedIcon == null
        val condition = observedCondition ?: if (usingForecastArt) projectedCondition?.let { "$it forecast" } else null
        val icon = if (usingForecastArt) weatherIllustration(projectedCondition, conditionForecast?.weatherIcon(), now, sunrise, sunset)
            else weatherIllustration(observedCondition, observedIcon, now, sunrise, sunset)
        val dataTime = observation ?: predicted?.optString("timestamp")?.instant() ?: return@withContext null
        if (temperature == null) return@withContext null
        DailyWeather(dataTime, temperature, condition, icon, high, low,
            hours.filter { it.time >= now }.take(4), sunrise, sunset,
            if (observation != null) current?.value("humidex") ?: current?.value("windChill") else null,
            activeWeatherAlerts(w.optJSONArray("warnings"), now), forecastOnly = observation == null)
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
            client.newCall(Request.Builder().url(url).header("User-Agent", "Quickies/2.1 (+https://quickies.online)").build()).execute().use { response ->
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
