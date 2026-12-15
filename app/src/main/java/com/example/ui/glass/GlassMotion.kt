package com.example.ui.glass

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.awaitCancellation

@Composable
internal fun glassMotionAllowed(): Boolean {
    val context = LocalContext.current
    return context.getSystemService(PowerManager::class.java)?.isPowerSaveMode != true &&
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
}

@Composable
internal fun rememberGlassTilt(active: Boolean): State<Offset> {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val tilt = remember { mutableStateOf(Offset.Zero) }
    LaunchedEffect(active, lifecycle) {
        if (!active) {
            tilt.value = Offset.Zero
            return@LaunchedEffect
        }
        val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            val listener = object : SensorEventListener {
                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
                override fun onSensorChanged(event: SensorEvent) {
                    val motion = Offset((-event.values[0] / 7f).coerceIn(-1f, 1f),
                        (event.values[1] / 9f - .5f).coerceIn(-1f, 1f))
                    tilt.value = tilt.value * .85f + motion * .15f
                }
            }
            if (manager.registerListener(listener, sensor, 45_000)) {
                try { awaitCancellation() } finally { manager.unregisterListener(listener) }
            }
        }
    }
    return tilt
}
