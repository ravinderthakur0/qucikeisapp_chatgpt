package com.example.daily

import android.Manifest
import android.content.Intent
import android.location.LocationManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.location.LocationManagerCompat
import com.example.ui.theme.QuickiesChromeMuted
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface

@Composable
internal fun DailyWeatherPermission(automatic: Boolean, onChange: (Boolean) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    var denied by remember { mutableStateOf(false) }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) onChange(true) else denied = true
    }
    fun openSetting(intent: Intent) {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (runCatching { context.startActivity(intent) }.isFailure) denied = true
    }
    val colors = ButtonDefaults.textButtonColors(contentColor = QuickiesChromeOnPrimary)
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = QuickiesChromeSurface,
        titleContentColor = QuickiesChromeOnPrimary,
        textContentColor = QuickiesChromeMuted,
        title = { Text("Weather location", style = MaterialTheme.typography.titleMedium) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(if (denied) "Allow location in Android settings to use automatic weather."
                    else "Use your approximate location for the local forecast.")
                TextButton(onClick = {
                    when {
                        denied -> openSetting(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", context.packageName, null)))
                        !hasWeatherPermission(context) -> request.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
                        else -> {
                            val manager = context.getSystemService(LocationManager::class.java)
                            if (manager != null && !LocationManagerCompat.isLocationEnabled(manager))
                                openSetting(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                            else onChange(true)
                        }
                    }
                }, modifier = Modifier.fillMaxWidth(), colors = colors) {
                    Text(if (denied) "Open Android settings" else "Use my location")
                }
                if (automatic) TextButton({ onChange(false) }, Modifier.fillMaxWidth(), colors = colors) {
                    Text("Turn off automatic weather")
                }
            }
        },
        confirmButton = { TextButton(onDismiss, colors = colors) { Text("Close") } }
    )
}
