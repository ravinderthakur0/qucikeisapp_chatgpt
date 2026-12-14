package com.example.radio

import android.content.Context
import android.content.Intent
import android.os.Build
import com.example.model.RadioStation
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class RadioPlaybackState(
    val activeStation: RadioStation? = null,
    val playing: Boolean = false,
    val buffering: Boolean = false,
    val errorMessage: String? = null
)

object RadioPlaybackController {
    private val _state = MutableStateFlow(RadioPlaybackState())
    val state: StateFlow<RadioPlaybackState> = _state.asStateFlow()

    fun playStation(context: Context, station: RadioStation) {
        val current = _state.value
        if (current.activeStation?.stationUuid == station.stationUuid && (current.playing || current.buffering)) {
            togglePlayPause(context)
            return
        }
        _state.value = RadioPlaybackState(
            activeStation = station,
            playing = false,
            buffering = true,
            errorMessage = null
        )
        val intent = Intent(context.applicationContext, RadioPlaybackService::class.java).apply {
            action = RadioPlaybackService.ACTION_PLAY
            putExtra(RadioPlaybackService.EXTRA_UUID, station.stationUuid)
            putExtra(RadioPlaybackService.EXTRA_NAME, station.name)
            putExtra(RadioPlaybackService.EXTRA_URL, station.streamUrl)
            putExtra(RadioPlaybackService.EXTRA_COUNTRY, station.country)
            putExtra(RadioPlaybackService.EXTRA_STATE, station.state)
            putExtra(RadioPlaybackService.EXTRA_CODEC, station.codec)
            putExtra(RadioPlaybackService.EXTRA_BITRATE, station.bitrate)
            putStringArrayListExtra(RadioPlaybackService.EXTRA_ALTERNATIVES, ArrayList(station.alternativeStreams))
        }
        startServiceCompat(context.applicationContext, intent)
    }

    fun togglePlayPause(context: Context) {
        val intent = Intent(context.applicationContext, RadioPlaybackService::class.java).apply {
            action = RadioPlaybackService.ACTION_TOGGLE
        }
        startServiceCompat(context.applicationContext, intent)
    }

    fun stop(context: Context) {
        val intent = Intent(context.applicationContext, RadioPlaybackService::class.java).apply {
            action = RadioPlaybackService.ACTION_STOP
        }
        context.applicationContext.startService(intent)
        _state.value = RadioPlaybackState()
    }

    fun clearError() {
        _state.value = _state.value.copy(errorMessage = null)
    }

    internal fun updateState(transform: (RadioPlaybackState) -> RadioPlaybackState) {
        _state.value = transform(_state.value)
    }

    private fun startServiceCompat(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }
}
