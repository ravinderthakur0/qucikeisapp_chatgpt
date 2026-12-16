package com.example.daily

import android.content.Context
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.Location
import androidx.core.content.ContextCompat
import com.example.model.NewsRegion
import com.example.ui.screens.currentApproximateLocation
import com.example.ui.screens.reverseGeocode
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import java.util.Locale
import kotlin.math.round

internal sealed interface DailyPlace {
    val label: String
    val regional: Boolean

    data class Canada(val city: ForecastCity, override val label: String, override val regional: Boolean) : DailyPlace
    data class UnitedStates(val latitude: Double, val longitude: Double, override val label: String,
        override val regional: Boolean) : DailyPlace
}

internal fun hasWeatherPermission(context: Context): Boolean =
    ContextCompat.checkSelfPermission(context, android.Manifest.permission.ACCESS_COARSE_LOCATION) ==
        PackageManager.PERMISSION_GRANTED

internal suspend fun locateDailyWeather(context: Context, cities: List<ForecastCity>, region: NewsRegion?): DailyPlace? {
    val position = withTimeoutOrNull(8_000) { currentApproximateLocation(context) }
    val address = if (position == null || !Geocoder.isPresent()) null else try {
        withTimeoutOrNull(3_000) { reverseGeocode(context, position) }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
    val nearest = position?.let { closestCanadianSites(cities, it).firstOrNull() }
    val country = address?.countryCode?.uppercase(Locale.ROOT) ?: when {
        nearest != null && nearest.second < 35_000 -> "CA"
        position != null && (position.latitude in 17.0..72.0 && position.longitude in -179.0..-60.0) ->
            region?.country ?: "US"
        else -> region?.country
    }
    val area = address?.adminArea?.takeIf(String::isNotBlank)
    val locality = address?.locality?.takeIf(String::isNotBlank)
    if (country == "US" && position != null) {
        val roundedLat = round(position.latitude * 20) / 20
        val roundedLon = round(position.longitude * 20) / 20
        val state = area ?: region?.takeIf { it.country == "US" && it.key != "US" }?.label
        return DailyPlace.UnitedStates(roundedLat, roundedLon,
            listOfNotNull(locality, state).joinToString(", ").ifBlank { "United States" }, locality == null)
    }
    if (country != "CA") return null
    val province = NewsRegion.fromArea("CA", area) ?: if (position != null) {
        NewsRegion.fromSaved(nearest?.first?.province)
    } else region?.takeIf { it.country == "CA" }
    val regionalSites = cities.filter { it.province == province?.key }
    if (position != null) {
        val nearby = closestCanadianSites(regionalSites.ifEmpty { cities }, position)
        val exact = nearby.firstOrNull { (city, distance) ->
            distance <= 55_000 && locality != null &&
                (city.name.equals(locality, true) || city.aliases.any { it.equals(locality, true) })
        }?.first
        if (exact != null) return DailyPlace.Canada(exact, listOfNotNull(locality, province?.label).joinToString(", "), false)
        val fallback = nearby.firstOrNull()?.first ?: return null
        return DailyPlace.Canada(fallback, province?.label ?: area ?: "Canada", true)
    }
    // With no current fix, use a verified station in the saved province.
    val centre = regionalSites.takeIf { it.isNotEmpty() }?.let {
        val middle = Location("province").apply {
            latitude = it.map(ForecastCity::lat).average()
            longitude = it.map(ForecastCity::lon).average()
        }
        closestCanadianSites(it, middle).firstOrNull()?.first
    } ?: return null
    return DailyPlace.Canada(centre, province?.label ?: "Canada", true)
}

private fun closestCanadianSites(cities: List<ForecastCity>, position: Location): List<Pair<ForecastCity, Float>> {
    val distance = FloatArray(1)
    return cities.map { city ->
        Location.distanceBetween(position.latitude, position.longitude, city.lat, city.lon, distance)
        city to distance[0]
    }.sortedBy { it.second }
}
