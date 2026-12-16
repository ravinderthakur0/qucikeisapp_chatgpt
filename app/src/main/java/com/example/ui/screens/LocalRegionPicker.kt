package com.example.ui.screens

import android.Manifest
import android.location.Address
import android.location.Location
import android.os.Build
import android.os.SystemClock
import android.content.Context
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.LocationManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Alignment
import androidx.compose.runtime.saveable.rememberSaveable
import com.example.ui.theme.MapleCrimson
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeSurface
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedTextField
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import com.example.model.NewsRegion
import java.util.Locale
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.resume
import kotlinx.coroutines.Job
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

@Composable
internal fun LocalRegionPicker(
    selectedRegion: NewsRegion?,
    onSelect: (NewsRegion) -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var manual by rememberSaveable { mutableStateOf(false) }
    var search by rememberSaveable { mutableStateOf("") }
    var detection by remember { mutableStateOf<Job?>(null) }

    fun detect() {
        busy = true
        error = null
        detection = scope.launch {
            try {
                val result = withTimeoutOrNull(12_000) { detectRegion(context) }
                    ?: RegionDetection.Unavailable
                when {
                    result is RegionDetection.Found -> onSelect(result.region)
                    result == RegionDetection.OutsideCoverage -> { error = "Local news is available in Canada and the U.S."; manual = true }
                    else -> { error = "We couldn't find your region. Choose it manually."; manual = true }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                error = "Location is unavailable. Choose your region manually."
                manual = true
            } finally {
                busy = false
            }
        }
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) detect() else {
            error = "Location access is unavailable. Choose a region manually or allow it in Android settings."
            manual = true
        }
    }
    val requestLocation = {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) detect()
        else permission.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = QuickiesChromeSurface,
        titleContentColor = QuickiesChromeOnPrimary,
        textContentColor = QuickiesChromeMuted,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (manual) IconButton(onClick = { manual = false; search = ""; error = null }) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = QuickiesChromeOnPrimary)
                }
                Text(if (manual) "Choose your region" else "Local news region", Modifier.weight(1f),
                    style = MaterialTheme.typography.titleMedium)
                IconButton(onClick = onDismiss) {
                    Icon(Icons.Filled.Close, "Close", tint = QuickiesChromeOnPrimary)
                }
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                error?.let { Text(it) }
                if (!manual) {
                    Text("Quickies saves only your news region.")
                    Button(onClick = requestLocation, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                        Text(if (busy) "Finding your region…" else "Use my location")
                    }
                } else {
                    OutlinedTextField(search, { search = it }, Modifier.fillMaxWidth(), singleLine = true, label = { Text("Search regions") })
                    val query = search.trim()
                    val groups = NewsRegion.localRegions.filter {
                        it.label.contains(query, true) || it.key.substringAfter("US-").equals(query, true)
                    }.groupBy { it.country }
                    LazyColumn(Modifier.fillMaxWidth().height(280.dp)) {
                        groups.forEach { (country, regions) ->
                            item(country) {
                                Text(if (country == "CA") "Canada" else "United States", color = QuickiesChromeMuted,
                                    style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(top = 10.dp, bottom = 4.dp))
                            }
                            items(regions.sortedBy { it.label }, key = { it.key }) { region ->
                                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { onSelect(region) },
                                    verticalAlignment = Alignment.CenterVertically) {
                                    Text(region.label, Modifier.weight(1f), color = QuickiesChromeOnPrimary)
                                    if (selectedRegion == region) Icon(Icons.Filled.Check, "Selected", tint = MapleCrimson)
                                }
                            }
                        }
                        if (groups.isEmpty()) item { Text("No regions found", Modifier.padding(vertical = 8.dp)) }
                    }
                }
            }
        },
        confirmButton = {
            if (!manual) TextButton({ detection?.cancel(); busy = false; manual = true }) {
                Text("Choose manually", color = QuickiesChromeOnPrimary)
            }
        }
    )
}

private sealed interface RegionDetection {
    data class Found(val region: NewsRegion) : RegionDetection
    data object OutsideCoverage : RegionDetection
    data object Unavailable : RegionDetection
}

@Suppress("MissingPermission")
private suspend fun detectRegion(context: Context): RegionDetection {
    if (!Geocoder.isPresent()) return RegionDetection.Unavailable
    val location = currentApproximateLocation(context) ?: return RegionDetection.Unavailable
    val address = reverseGeocode(context, location) ?: return RegionDetection.Unavailable
    val country = address.countryCode?.uppercase(Locale.ROOT) ?: return RegionDetection.Unavailable
    if (country !in setOf("CA", "US")) return RegionDetection.OutsideCoverage
    return NewsRegion.fromArea(country, address.adminArea)?.let { RegionDetection.Found(it) } ?: RegionDetection.Unavailable
}

@Suppress("MissingPermission")
internal suspend fun currentApproximateLocation(context: Context): Location? {
    if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) return null
    val manager = context.getSystemService(LocationManager::class.java) ?: return null
    if (!LocationManagerCompat.isLocationEnabled(manager)) return null
    val providers = listOf("fused", LocationManager.NETWORK_PROVIDER).filter {
        runCatching { manager.isProviderEnabled(it) }.getOrDefault(false)
    }
    val now = SystemClock.elapsedRealtimeNanos()
    val cached = (providers + LocationManager.PASSIVE_PROVIDER)
        .mapNotNull { provider -> runCatching { manager.getLastKnownLocation(provider) }.getOrNull() }
        .filter { now - it.elapsedRealtimeNanos in 0..120_000_000_000L }
        .maxByOrNull { it.elapsedRealtimeNanos }
    return cached ?: kotlinx.coroutines.coroutineScope {
        val locations = kotlinx.coroutines.channels.Channel<Location?>(providers.size.coerceAtLeast(1))
        val requests = providers.map { provider ->
            launch { locations.send(withTimeoutOrNull(7_000) { currentRegionLocation(context, manager, provider) }) }
        }
        try {
            repeat(requests.size) {
                locations.receive()?.let { return@coroutineScope it }
            }
            null
        } finally {
            requests.forEach { it.cancel() }
            locations.close()
        }
    }
}

@Suppress("MissingPermission")
private suspend fun currentRegionLocation(context: Context, manager: LocationManager, provider: String): Location? =
    suspendCancellableCoroutine { continuation ->
        val signal = androidx.core.os.CancellationSignal()
        continuation.invokeOnCancellation { signal.cancel() }
        try {
            LocationManagerCompat.getCurrentLocation(manager, provider, signal, ContextCompat.getMainExecutor(context)) {
                if (continuation.isActive) continuation.resume(it)
            }
        } catch (_: IllegalArgumentException) {
            if (continuation.isActive) continuation.resume(null)
        } catch (_: SecurityException) {
            if (continuation.isActive) continuation.resume(null)
        }
    }

@Suppress("DEPRECATION")
internal suspend fun reverseGeocode(context: Context, location: Location): Address? =
    suspendCancellableCoroutine { continuation ->
        val geocoder = Geocoder(context, Locale.CANADA)
        if (Build.VERSION.SDK_INT >= 33) {
            geocoder.getFromLocation(location.latitude, location.longitude, 1, object : Geocoder.GeocodeListener {
                override fun onGeocode(addresses: MutableList<Address>) {
                    if (continuation.isActive) continuation.resume(addresses.firstOrNull())
                }
                override fun onError(errorMessage: String?) {
                    if (continuation.isActive) continuation.resume(null)
                }
            })
        } else {
            Dispatchers.IO.dispatch(EmptyCoroutineContext) {
                if (continuation.isActive) {
                    val result = runCatching {
                        geocoder.getFromLocation(location.latitude, location.longitude, 1)?.firstOrNull()
                    }.getOrNull()
                    if (continuation.isActive) continuation.resume(result)
                }
            }
        }
    }
