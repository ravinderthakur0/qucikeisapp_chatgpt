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

class RadioPlaybackService : Service() {

    private var mediaPlayer: MediaPlayer? = null
    private var currentStation: RadioStation? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { change ->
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
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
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
                        bitrate = bitrate
                    )
                    startStream(station)
                }
            }
            ACTION_TOGGLE -> {
                val player = mediaPlayer
                if (player != null) {
                    if (player.isPlaying) {
                        pausePlayback()
                    } else {
                        resumePlayback()
                    }
                } else {
                    currentStation?.let { startStream(it) }
                }
            }
            ACTION_STOP -> {
                stopAndShutdown()
            }
        }
        return START_NOT_STICKY
    }

    private fun startStream(station: RadioStation) {
        currentStation = station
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
            RadioPlaybackController.updateState {
                it.copy(playing = false, buffering = false, errorMessage = "Unable to obtain audio focus.")
            }
            return
        }

        try {
            val player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .build()
                )
                setDataSource(station.streamUrl)
                setOnPreparedListener { mp ->
                    mp.start()
                    RadioPlaybackController.updateState {
                        it.copy(
                            activeStation = station,
                            playing = true,
                            buffering = false,
                            errorMessage = null
                        )
                    }
                    updateNotification(station.name, isPlaying = true, buffering = false)
                }
                setOnErrorListener { _, what, extra ->
                    Log.w(TAG, "Radio stream error what=$what extra=$extra for ${station.name}")
                    RadioPlaybackController.updateState {
                        it.copy(
                            activeStation = station,
                            playing = false,
                            buffering = false,
                            errorMessage = "This live radio stream is currently unavailable. Try another station."
                        )
                    }
                    updateNotification(station.name, isPlaying = false, buffering = false)
                    true
                }
                setOnInfoListener { _, what, _ ->
                    when (what) {
                        MediaPlayer.MEDIA_INFO_BUFFERING_START -> {
                            RadioPlaybackController.updateState { it.copy(buffering = true) }
                        }
                        MediaPlayer.MEDIA_INFO_BUFFERING_END -> {
                            RadioPlaybackController.updateState { it.copy(buffering = false) }
                        }
                    }
                    false
                }
                prepareAsync()
            }
            mediaPlayer = player
        } catch (e: Exception) {
            Log.e(TAG, "Failed to initialize stream for ${station.name}", e)
            RadioPlaybackController.updateState {
                it.copy(
                    activeStation = station,
                    playing = false,
                    buffering = false,
                    errorMessage = "Could not connect to ${station.name}. Stream may be offline."
                )
            }
            updateNotification(station.name, isPlaying = false, buffering = false)
        }
    }

    private fun pausePlayback() {
        try {
            if (mediaPlayer?.isPlaying == true) {
                mediaPlayer?.pause()
            }
        } catch (_: Exception) {}
        RadioPlaybackController.updateState { it.copy(playing = false, buffering = false) }
        currentStation?.let { updateNotification(it.name, isPlaying = false, buffering = false) }
    }

    private fun resumePlayback() {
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
        try {
            mediaPlayer?.reset()
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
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
    }
}
