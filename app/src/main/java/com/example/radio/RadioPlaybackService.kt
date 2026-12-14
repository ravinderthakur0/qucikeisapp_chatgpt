package com.example.radio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import com.example.diagnostics.Diagnostics
import com.example.diagnostics.DiagnosticChannel
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import com.example.MainActivity
import com.example.R
import com.example.model.RadioStation

import com.example.data.radio.isManualRadioStation
import com.example.data.radio.resolveRadioStream
import com.example.data.radio.streamCandidates
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay

class RadioPlaybackService : Service() {

    private val playbackScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var streamJob: Job? = null
    private var streamTimeout: Job? = null
    private var reconnectAttempts = 0
    private var mediaPlayer: MediaPlayer? = null
    private var currentStation: RadioStation? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private var playId = "-"
    private var connectStarted = 0L
    private var bufferStarted = 0L
    private var radioSample: Job? = null
    private val audioDevices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(devices: Array<out AudioDeviceInfo>) =
            radioLog("onAudioDevicesAdded", "types=${devices.map { it.type }}")
        override fun onAudioDevicesRemoved(devices: Array<out AudioDeviceInfo>) =
            radioLog("onAudioDevicesRemoved", "types=${devices.map { it.type }}")
    }

    private fun radioLog(method: String, message: String, error: Throwable? = null, snapshot: Boolean = false) {
        Diagnostics.event(DiagnosticChannel.RADIO, "RadioPlaybackService.$method", message, playId, error, snapshot)
    }

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { change ->
        radioLog("audioFocus", "change=$change")
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                pausePlayback()
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                mediaPlayer?.setVolume(0.25f, 0.25f)
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                mediaPlayer?.setVolume(1.0f, 1.0f)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        createNotificationChannel()
        if (Diagnostics.enabled) audioManager?.registerAudioDeviceCallback(audioDevices, Handler(Looper.getMainLooper()))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        radioLog("onStartCommand", "action=${intent?.action.orEmpty()} startId=$startId")
        when (intent?.action) {
            ACTION_PLAY -> {
                val uuid = intent.getStringExtra(EXTRA_UUID).orEmpty()
                val name = intent.getStringExtra(EXTRA_NAME).orEmpty()
                val url = intent.getStringExtra(EXTRA_URL).orEmpty()
                val country = intent.getStringExtra(EXTRA_COUNTRY).orEmpty()
                val state = intent.getStringExtra(EXTRA_STATE).orEmpty()
                val codec = intent.getStringExtra(EXTRA_CODEC).orEmpty()
                val bitrate = intent.getIntExtra(EXTRA_BITRATE, 0)
                if (url.isNotBlank()) {
                    val station = RadioStation(
                        stationUuid = uuid,
                        name = name,
                        streamUrl = url,
                        country = country,
                        state = state,
                        codec = codec,
                        bitrate = bitrate,
                        alternativeStreams = intent.getStringArrayListExtra(EXTRA_ALTERNATIVES).orEmpty().take(4)
                    )
                    val selected = RadioPlaybackController.state.value.activeStation
                    startStream(selected?.takeIf { it.stationUuid == uuid && it.streamUrl == url } ?: station)
                }
            }
            ACTION_TOGGLE -> {
                val playback = RadioPlaybackController.state.value
                when {
                    playback.playing || playback.buffering -> pausePlayback()
                    mediaPlayer != null -> resumePlayback()
                    else -> currentStation?.let { startStream(it) }
                }
            }
            ACTION_STOP -> {
                stopAndShutdown()
            }
        }
        return START_NOT_STICKY
    }

    private fun startStream(station: RadioStation, reconnecting: Boolean = false) {
        if (!reconnecting) reconnectAttempts = 0
        streamJob?.cancel()
        currentStation = station
        playId = Diagnostics.id()
        connectStarted = SystemClock.elapsedRealtime()
        radioLog("startStream", "station=${station.stationUuid} name=${station.name} stream=${Diagnostics.url(station.streamUrl)} codec=${station.codec} bitrate=${station.bitrate}", snapshot = true)
        releasePlayer()
        startForegroundSafe(buildNotification(station.name, isPlaying = false, buffering = true))
        RadioPlaybackController.updateState {
            it.copy(
                activeStation = station,
                playing = false,
                buffering = true,
                errorMessage = null
            )
        }

        if (!requestAudioFocus()) {
            radioLog("startStream", "focus denied")
            RadioPlaybackController.updateState {
                it.copy(playing = false, buffering = false, errorMessage = "Unable to obtain audio focus.")
            }
            return
        }

        streamJob = playbackScope.launch {
            try {
                val candidates = station.streamCandidates()
                val candidate = candidates.getOrNull(reconnectAttempts) ?: candidates.lastOrNull() ?: station.streamUrl
                val url = resolveRadioStream(candidate, inspect = station.isManualRadioStation(), operationId = playId)
                prepareStream(station, url)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                handleUnavailableStream(station, failure)
            }
        }
    }

    private fun prepareStream(station: RadioStation, url: String) {
        val player = MediaPlayer()
        mediaPlayer = player
        try {
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .build()
            )
            player.setWakeMode(this, PowerManager.PARTIAL_WAKE_LOCK)
            radioLog("prepareStream", "preparing origin=${Diagnostics.url(url)}")
            player.setDataSource(url)
            player.setOnPreparedListener { prepared ->
                if (prepared === mediaPlayer) {
                    try {
                        streamTimeout?.cancel()
                        prepared.start()
                        radioLog("onPrepared", "playing connectMs=${SystemClock.elapsedRealtime() - connectStarted}", snapshot = true)
                        samplePlayback(prepared)
                        RadioPlaybackController.updateState {
                            it.copy(activeStation = station, playing = true, buffering = false, errorMessage = null)
                        }
                        updateNotification(station.name, isPlaying = true, buffering = false)
                    } catch (failure: Exception) {
                        handleUnavailableStream(station, failure)
                    }
                }
            }
            player.setOnCompletionListener { ended ->
                if (ended === mediaPlayer) handleUnavailableStream(station, java.io.EOFException("Audio stream ended"))
            }
            player.setOnErrorListener { failed, what, extra ->
                if (failed === mediaPlayer) handleUnavailableStream(station, java.io.IOException("MediaPlayer $what/$extra"))
                true
            }
            player.setOnInfoListener { reporting, what, _ ->
                if (reporting === mediaPlayer) {
                    when (what) {
                        MediaPlayer.MEDIA_INFO_BUFFERING_START -> {
                            watchStreamTimeout(player, station)
                            bufferStarted = SystemClock.elapsedRealtime()
                            radioLog("onBufferingStart", "buffering")
                            RadioPlaybackController.updateState { it.copy(buffering = true) }
                        }
                        MediaPlayer.MEDIA_INFO_BUFFERING_END -> {
                            radioLog("onBufferingEnd", "durationMs=${if (bufferStarted > 0) SystemClock.elapsedRealtime() - bufferStarted else "unavailable"}")
                            if (runCatching { reporting.isPlaying }.getOrDefault(false)) streamTimeout?.cancel()
                            bufferStarted = 0
                            RadioPlaybackController.updateState { it.copy(buffering = false) }
                        }
                        else -> radioLog("onInfo", "code=$what")
                    }
                }
                false
            }
            player.prepareAsync()
            watchStreamTimeout(player, station)
        } catch (failure: Exception) {
            handleUnavailableStream(station, failure)
        }
    }

    private fun watchStreamTimeout(player: MediaPlayer, station: RadioStation) {
        streamTimeout?.cancel()
        streamTimeout = playbackScope.launch {
            delay(22_000)
            if (player === mediaPlayer) handleUnavailableStream(station, java.io.IOException("Audio stream timed out"))
        }
    }

    private fun samplePlayback(player: MediaPlayer) {
        radioSample?.cancel()
        if (!Diagnostics.enabled) return
        radioSample = playbackScope.launch {
            while (player === mediaPlayer) {
                delay(30_000)
                if (player === mediaPlayer && runCatching { player.isPlaying }.getOrDefault(false)) {
                    val route = if (Build.VERSION.SDK_INT >= 28) player.routedDevice?.type else null
                    radioLog("samplePlayback", "route=${route ?: "unavailable"} volume=${audioManager?.getStreamVolume(AudioManager.STREAM_MUSIC)}", snapshot = true)
                }
            }
        }
    }

    private fun handleUnavailableStream(station: RadioStation, failure: Exception) {
        radioLog("handleUnavailableStream", "station=${station.stationUuid} durationMs=${SystemClock.elapsedRealtime() - connectStarted} reason=${failure.message}", failure, true)
        releasePlayer()
        abandonAudioFocus()
        if (reconnectAttempts < maxOf(2, station.streamCandidates().lastIndex)) {
            val attempt = ++reconnectAttempts
            RadioPlaybackController.updateState { it.copy(playing = false, buffering = true, errorMessage = null) }
            updateNotification(station.name, isPlaying = false, buffering = true)
            radioLog("reconnect", "attempt=" + attempt)
            streamJob?.cancel()
            streamJob = playbackScope.launch {
                delay(attempt * 1500L)
                startStream(station, reconnecting = true)
            }
            return
        }
        Log.w(TAG, "Failed to initialize stream for ${station.name}", failure)
        RadioPlaybackController.updateState {
            it.copy(activeStation = station, playing = false, buffering = false,
                errorMessage = "Could not connect to ${station.name}. Stream may be offline.")
        }
        updateNotification(station.name, isPlaying = false, buffering = false)
    }

    private fun pausePlayback() {
        streamTimeout?.cancel()
        radioLog("pausePlayback", "pause")
        val playback = RadioPlaybackController.state.value
        if (playback.buffering && !playback.playing) {
            streamJob?.cancel()
            releasePlayer()
        }
        try {
            if (mediaPlayer?.isPlaying == true) {
                mediaPlayer?.pause()
            }
        } catch (_: Exception) {}
        RadioPlaybackController.updateState { it.copy(playing = false, buffering = false) }
        currentStation?.let { updateNotification(it.name, isPlaying = false, buffering = false) }
    }

    private fun resumePlayback() {
        radioLog("resumePlayback", "resume")
        val station = currentStation ?: return
        if (!requestAudioFocus()) return
        try {
            mediaPlayer?.start()
            RadioPlaybackController.updateState { it.copy(playing = true, buffering = false, errorMessage = null) }
            updateNotification(station.name, isPlaying = true, buffering = false)
        } catch (_: Exception) {
            startStream(station)
        }
    }

    private fun stopAndShutdown() {
        radioLog("stopAndShutdown", "stop")
        streamJob?.cancel()
        releasePlayer()
        abandonAudioFocus()
        currentStation = null
        RadioPlaybackController.updateState { RadioPlaybackState() }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun releasePlayer() {
        streamTimeout?.cancel()
        radioSample?.cancel()
        val player = mediaPlayer
        if (player != null) radioLog("releasePlayer", "released media resources")
        mediaPlayer = null
        runCatching { player?.release() }
    }

    private fun requestAudioFocus(): Boolean {
        val am = audioManager ?: return true
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setOnAudioFocusChangeListener(focusChangeListener)
                .build()
            focusRequest = req
            am.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            am.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(focusChangeListener)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Quickies Live Radio",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Live Canadian and worldwide radio playback controls"
                setShowBadge(false)
            }
            val nm = getSystemService(NotificationManager::class.java)
            nm?.createNotificationChannel(channel)
        }
    }

    private fun startForegroundSafe(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification(stationName: String, isPlaying: Boolean, buffering: Boolean) {
        val nm = getSystemService(NotificationManager::class.java)
        nm?.notify(NOTIFICATION_ID, buildNotification(stationName, isPlaying, buffering))
    }

    private fun buildNotification(stationName: String, isPlaying: Boolean, buffering: Boolean): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val toggleIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, RadioPlaybackService::class.java).apply { action = ACTION_TOGGLE },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val stopIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, RadioPlaybackService::class.java).apply { action = ACTION_STOP },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val subtitle = when {
            buffering -> "Connecting to live stream…"
            isPlaying -> "Live on Quickies Radio"
            else -> "Paused"
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(stationName.ifBlank { "Quickies Live Radio" })
            .setContentText(subtitle)
            .setContentIntent(openIntent)
            .setOngoing(isPlaying || buffering)
            .setOnlyAlertOnce(true)
            .addAction(
                0,
                if (isPlaying) "Pause" else "Play",
                toggleIntent
            )
            .addAction(0, "Stop", stopIntent)
            .build()
    }

    override fun onDestroy() {
        if (Diagnostics.enabled) audioManager?.unregisterAudioDeviceCallback(audioDevices)
        radioLog("onDestroy", "service destroyed")
        playbackScope.cancel()
        releasePlayer()
        abandonAudioFocus()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val TAG = "RadioPlaybackService"
        private const val CHANNEL_ID = "quickies_live_radio"
        private const val NOTIFICATION_ID = 4102

        const val ACTION_PLAY = "com.example.radio.ACTION_PLAY"
        const val ACTION_TOGGLE = "com.example.radio.ACTION_TOGGLE"
        const val ACTION_STOP = "com.example.radio.ACTION_STOP"

        const val EXTRA_UUID = "extra_uuid"
        const val EXTRA_NAME = "extra_name"
        const val EXTRA_URL = "extra_url"
        const val EXTRA_COUNTRY = "extra_country"
        const val EXTRA_STATE = "extra_state"
        const val EXTRA_CODEC = "extra_codec"
        const val EXTRA_BITRATE = "extra_bitrate"
        const val EXTRA_ALTERNATIVES = "alternative_streams"
    }
}
