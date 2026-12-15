package com.example.daily

import android.Manifest
import android.content.pm.PackageManager
import android.location.Location
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.example.ui.screens.currentApproximateLocation
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

@Composable
internal fun DailyCityPicker(cities: List<ForecastCity>, onSelect: (ForecastCity) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var query by remember { mutableStateOf("") }
    var status by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val shown = remember(cities, query) { cities.filter { it.name.contains(query.trim(), true) }.take(120) }
    fun locate() {
        busy = true
        status = null
        scope.launch {
            try {
                val position = withTimeoutOrNull(10_000) { currentApproximateLocation(context) }
                val nearest = position?.let { location ->
                    cities.map { city ->
                        val distance = FloatArray(1)
                        Location.distanceBetween(location.latitude, location.longitude, city.lat, city.lon, distance)
                        city to distance[0]
                    }.minByOrNull { it.second }?.takeIf { it.second <= 85_000f }?.first
                }
                if (nearest != null) onSelect(nearest)
                else status = "A nearby weather city couldn’t be found. Choose one from the list."
            } finally { busy = false }
        }
    }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
        if (allowed) locate() else status = "Location was unavailable. Choose a weather city from the list."
    }
    AlertDialog(onDismissRequest = onDismiss, title = { Text("Weather city") }, text = {
        Column {
            TextButton(enabled = !busy, onClick = {
                if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) locate()
                else request.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
            }) { Text(if (busy) "Finding a nearby city…" else "Use approximate location") }
            status?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            OutlinedTextField(query, { query = it }, label = { Text("Find a city") }, singleLine = true)
            LazyColumn(Modifier.heightIn(max = 230.dp)) {
                items(shown) { city -> TextButton({ onSelect(city) }) { Text(city.name) } }
            }
        }
    }, confirmButton = { TextButton(onDismiss) { Text("Cancel") } })
}
