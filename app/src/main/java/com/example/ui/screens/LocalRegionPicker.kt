package com.example.ui.screens

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.LocationManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedTextField
import androidx.compose.runtime.LaunchedEffect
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
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

@Composable
internal fun LocalRegionPicker(
    startWithLocation: Boolean,
    onSelect: (NewsRegion) -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var manual by remember { mutableStateOf(false) }
    var search by remember { mutableStateOf("") }

    fun detect() {
        busy = true
        error = null
        scope.launch {
            try {
                val result = withTimeoutOrNull(10_000) { detectRegion(context) }
                when {
                    result?.region != null -> onSelect(result.region)
                    result?.outsideCoverage == true -> error = "Local news is available in Canada and the U.S."
                    else -> error = "We couldn't find your region. Try again or choose it manually."
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                error = "Location is unavailable. You can choose your region manually."
            } finally {
                busy = false
            }
        }
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) detect() else error = "Location permission was declined. You can choose your region manually."
    }
    val requestLocation = {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) detect()
        else permission.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
    }
    LaunchedEffect(Unit) { if (startWithLocation) requestLocation() }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (manual) "Choose your region" else "Local news region") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (!manual) {
                    Text("Quickies saves only your province, territory or state.")
                    error?.let { Text(it) }
                    Button(onClick = requestLocation, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                        Text(if (busy) "Finding your region…" else "Use my location")
                    }
                    TextButton({ manual = true }, enabled = !busy) { Text("Choose manually") }
                } else {
                    OutlinedTextField(search, { search = it }, singleLine = true, label = { Text("Search regions") })
                    Column(Modifier.heightIn(max = 280.dp).verticalScroll(rememberScrollState())) {
                        NewsRegion.localRegions.filter {
                            it.label.contains(search.trim(), true) || it.key.substringAfter("US-").equals(search.trim(), true)
                        }.forEach { region ->
                            TextButton({ onSelect(region) }, modifier = Modifier.fillMaxWidth()) { Text(region.tabLabel) }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onDismiss) { Text("Close") } }
    )
}

private data class RegionDetection(val region: NewsRegion?, val outsideCoverage: Boolean)

@Suppress("MissingPermission", "DEPRECATION")
private suspend fun detectRegion(context: Context): RegionDetection? {
    val manager = context.getSystemService(LocationManager::class.java) ?: return null
    val provider = LocationManager.NETWORK_PROVIDER.takeIf(manager::isProviderEnabled) ?: return null
    val location = suspendCancellableCoroutine<android.location.Location?> { continuation ->
        val signal = androidx.core.os.CancellationSignal()
        continuation.invokeOnCancellation { signal.cancel() }
        LocationManagerCompat.getCurrentLocation(manager, provider, signal, ContextCompat.getMainExecutor(context)) {
            if (continuation.isActive) continuation.resume(it)
        }
    } ?: return null
    return withContext(Dispatchers.IO) {
        val address = Geocoder(context, Locale.CANADA).getFromLocation(location.latitude, location.longitude, 1)?.firstOrNull()
        val country = address?.countryCode?.uppercase(Locale.ROOT)
        RegionDetection(NewsRegion.fromArea(country, address?.adminArea), country != null && country !in setOf("CA", "US"))
    }
}
