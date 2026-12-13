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
import com.example.model.CanadianRegion
import java.util.Locale
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

@Composable
internal fun LocalRegionPicker(onSelect: (CanadianRegion) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun detect() {
        busy = true
        error = null
        scope.launch {
            try {
                val region = withTimeoutOrNull(10_000) { detectRegion(context) }
                if (region != null) onSelect(region)
                else error = "Could not identify a Canadian province or territory. Choose one below."
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                error = "Location is unavailable. Choose a province or territory below."
            } finally {
                busy = false
            }
        }
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) detect() else error = "Location permission was declined. Choose a province or territory below."
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Local news region") },
        text = {
            Column(Modifier.heightIn(max = 380.dp).verticalScroll(rememberScrollState())) {
                Text("Quickies saves only the selected region.")
                TextButton(enabled = !busy, onClick = {
                    if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
                        detect()
                    } else permission.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
                }) { Text(if (busy) "Finding region…" else "Use My Location") }
                error?.let { Text(it) }
                CanadianRegion.entries.forEach { region ->
                    TextButton({ onSelect(region) }, modifier = Modifier.fillMaxWidth()) { Text(region.label) }
                }
            }
        },
        confirmButton = { TextButton(onDismiss) { Text("Close") } }
    )
}

@Suppress("MissingPermission", "DEPRECATION")
private suspend fun detectRegion(context: Context): CanadianRegion? {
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
        if (address?.countryCode.equals("CA", ignoreCase = true)) CanadianRegion.fromArea(address?.adminArea) else null
    }
}
