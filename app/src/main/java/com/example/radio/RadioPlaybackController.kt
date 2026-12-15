package com.example.radio

import android.content.Context
import android.content.Intent
import android.os.Build
import com.example.model.RadioStation
import com.example.audio.AudioQueue
import com.example.audio.SpokenTrack
import com.example.audio.ArticleNarrator
import com.example.data.radio.withVerifiedStationStream
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class RadioPlaybackState(
    val activeStation: RadioStation? = null,
    val playing: Boolean = false,
    val buffering: Boolean = false,
    val errorMessage: String? = null,
    val spoken: SpokenTrack? = null,
    val positionMs: Long = 0,
    val durationMs: Long = 0,
    val speed: Float = 1f
)

object RadioPlaybackController {
    private val _state = MutableStateFlow(RadioPlaybackState())
    val state: StateFlow<RadioPlaybackState> = _state.asStateFlow()

    private val _queue = MutableStateFlow(AudioQueue())
    internal val queue = _queue.asStateFlow()

    internal fun startQueue(context: Context, tracks: List<SpokenTrack>, index: Int) {
        if (index !in tracks.indices) return
        ArticleNarrator.stop()
        _queue.value = AudioQueue(tracks, index)
        send(context, RadioPlaybackService.ACTION_SPOKEN, foreground = true)
    }

    internal fun selectQueueIndex(index: Int): SpokenTrack? {
        val current = _queue.value
        val track = current.tracks.getOrNull(index) ?: return null
        _queue.value = current.copy(index = index)
        return track
    }

    internal fun moveQueueItem(from: Int, to: Int) {
        _queue.value = _queue.value.move(from, to)
    }

    internal fun clearQueue() { _queue.value = AudioQueue() }

    internal fun skip(context: Context, index: Int) = send(context, RadioPlaybackService.ACTION_QUEUE_INDEX, index.toLong())
    internal fun seek(context: Context, positionMs: Long) = send(context, RadioPlaybackService.ACTION_SEEK, positionMs)
    internal fun speed(context: Context, speed: Float) = send(context, RadioPlaybackService.ACTION_SPEED, (speed * 100).toLong())
    internal fun sleep(context: Context, minutes: Int) = send(context, RadioPlaybackService.ACTION_SLEEP, minutes.toLong())

    private fun send(context: Context, command: String, argument: Long = 0, foreground: Boolean = false) {
        val intent = Intent(context, RadioPlaybackService::class.java).apply {
            action = command
            putExtra(RadioPlaybackService.EXTRA_NUMBER, argument)
        }
        if (foreground) startServiceCompat(context, intent) else context.startService(intent)
    }

    fun playStation(context: Context, selected: RadioStation) {
        val station = selected.withVerifiedStationStream()
        val current = _state.value
        if (current.activeStation?.stationUuid == station.stationUuid && (current.playing || current.buffering)) {
            togglePlayPause(context)
            return
        }
        ArticleNarrator.stop()
        clearQueue()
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
        clearQueue()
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
