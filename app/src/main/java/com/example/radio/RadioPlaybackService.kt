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
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.toBitmap
import coil.request.SuccessResult
import com.example.QuickiesApplication
import com.example.audio.ArticleNarrator
import com.example.audio.SpokenTrack
import com.example.data.radio.validRadioUrl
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
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay

class RadioPlaybackService : Service() {

    private val playbackScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private lateinit var session: MediaSession
    private var currentSpoken: SpokenTrack? = null
    private var positionUpdates: Job? = null
    private var sleepTimer: Job? = null
    private var artworkJob: Job? = null
    private var artwork: Bitmap? = null
    private var requestedSpeed = 1f
    private var playbackRequested = false
    private var resumeAfterFocus = false
    private val positions by lazy { getSharedPreferences("quickies_audio_positions", MODE_PRIVATE) }
    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) pausePlayback()
        }
    }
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
            AudioManager.AUDIOFOCUS_LOSS -> pausePlayback()
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                val wasPlaying = playbackRequested || resumeAfterFocus
                pausePlayback()
                resumeAfterFocus = wasPlaying
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                runCatching { mediaPlayer?.setVolume(0.25f, 0.25f) }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                runCatching { mediaPlayer?.setVolume(1.0f, 1.0f) }
                if (resumeAfterFocus) { resumeAfterFocus = false; playCurrent() }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        createNotificationChannel()
        ContextCompat.registerReceiver(this, unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
            ContextCompat.RECEIVER_NOT_EXPORTED)
        session = MediaSession(this, "Quickies audio").apply {
            @Suppress("DEPRECATION")
            setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = playCurrent()
                override fun onPause() = pausePlayback()
                override fun onStop() = stopAndShutdown()
                override fun onSeekTo(pos: Long) = seekSpoken(pos)
                override fun onSkipToNext() { advanceQueue(1) }
                override fun onSkipToPrevious() { advanceQueue(-1) }
                override fun onFastForward() = seekSpoken(RadioPlaybackController.state.value.positionMs + 30_000)
                override fun onRewind() = seekSpoken(RadioPlaybackController.state.value.positionMs - 15_000)
                override fun onSetPlaybackSpeed(speed: Float) = applySpeed(speed)
            })
        }
        if (Diagnostics.enabled) audioManager?.registerAudioDeviceCallback(audioDevices, Handler(Looper.getMainLooper()))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        radioLog("onStartCommand", "action=${intent?.action.orEmpty()} startId=$startId")
        when (intent?.action) {
            ACTION_SPOKEN -> RadioPlaybackController.queue.value.current?.let(::startSpoken)
            ACTION_QUEUE_INDEX -> RadioPlaybackController.selectQueueIndex(intent.getLongExtra(EXTRA_NUMBER, -1).toInt())?.let(::startSpoken)
            ACTION_SEEK -> seekSpoken(intent.getLongExtra(EXTRA_NUMBER, 0))
            ACTION_SPEED -> applySpeed(intent.getLongExtra(EXTRA_NUMBER, 100) / 100f)
            ACTION_SLEEP -> {
                sleepTimer?.cancel()
                val minutes = intent.getLongExtra(EXTRA_NUMBER, 0).takeIf { it in listOf(15L, 30L, 45L, 60L) }
                if (minutes != null) sleepTimer = playbackScope.launch {
                    delay(minutes * 60_000)
                    stopAndShutdown()
                }
            }
            ACTION_PLAY -> {
                savePosition()
                currentSpoken = null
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

    private fun startSpoken(track: SpokenTrack) {
        savePosition()
        ArticleNarrator.stop()
        currentSpoken = track
        startStream(track.asStation())
    }

    private fun playCurrent() {
        ArticleNarrator.stop()
        val state = RadioPlaybackController.state.value
        if (state.playing || state.buffering) return
        if (mediaPlayer != null) resumePlayback() else currentStation?.let { startStream(it) }
    }

    private fun advanceQueue(offset: Int): Boolean {
        val queue = RadioPlaybackController.queue.value
        val next = RadioPlaybackController.selectQueueIndex(queue.index + offset) ?: return false
        startSpoken(next)
        return true
    }

    private fun savePosition() {
        val track = currentSpoken?.takeUnless { it.briefing } ?: return
        val state = RadioPlaybackController.state.value
        if (state.spoken?.id == track.id && state.durationMs > 0) {
            val position = runCatching { mediaPlayer?.currentPosition?.toLong() }.getOrNull() ?: state.positionMs
            val edit = positions.edit().putLong(track.id, if (position >= state.durationMs - 2000) 0 else position)
            val keys = positions.all.keys
            if (keys.size >= 512 && track.id !in keys) keys.take(keys.size - 511).forEach(edit::remove)
            edit.apply()
        }
    }

    private fun seekSpoken(position: Long) {
        if (currentSpoken == null) return
        val player = mediaPlayer ?: return
        val duration = RadioPlaybackController.state.value.durationMs
        if (duration <= 0) return
        val target = position.coerceIn(0, duration)
        if (runCatching { player.seekTo(target.toInt()) }.isFailure) return
        RadioPlaybackController.updateState { it.copy(positionMs = target) }
        publishSessionState()
    }

    private fun applySpeed(speed: Float) {
        if (currentSpoken == null || speed !in 0.5f..2.5f) return
        requestedSpeed = speed
        if (RadioPlaybackController.state.value.playing) {
            runCatching { mediaPlayer?.let { it.playbackParams = it.playbackParams.setSpeed(speed) } }
        }
        RadioPlaybackController.updateState { it.copy(speed = speed) }
        publishSessionState()
    }

    private fun trackPosition(player: MediaPlayer) {
        positionUpdates?.cancel()
        if (currentSpoken == null) return
        positionUpdates = playbackScope.launch {
            var ticks = 0
            while (player === mediaPlayer) {
                delay(1000)
                val position = runCatching { player.currentPosition.toLong() }.getOrNull() ?: continue
                RadioPlaybackController.updateState { it.copy(positionMs = position) }
                if (++ticks % 10 == 0) savePosition()
            }
        }
    }

    private fun startStream(station: RadioStation, reconnecting: Boolean = false) {
        if (reconnecting) {
            if (!playbackRequested || currentStation !== station) return
        } else {
            playbackRequested = true
            reconnectAttempts = 0
            resumeAfterFocus = false
        }
        streamJob?.cancel()
        currentStation = station
        playId = Diagnostics.id()
        connectStarted = SystemClock.elapsedRealtime()
        radioLog("startStream", "station=${station.stationUuid} name=${station.name} stream=${Diagnostics.url(station.streamUrl)} codec=${station.codec} bitrate=${station.bitrate}", snapshot = true)
        releasePlayer()
        RadioPlaybackController.updateState {
            it.copy(
                activeStation = station,
                spoken = currentSpoken,
                positionMs = if (reconnecting) it.positionMs else 0,
                durationMs = currentSpoken?.durationMs ?: 0,
                speed = if (currentSpoken != null) requestedSpeed else 1f,
                playing = false,
                buffering = true,
                errorMessage = null
            )
        }

        if (!reconnecting) updateSessionMetadata(station)
        publishSessionState()
        startForegroundSafe(buildNotification(station.name, isPlaying = false, buffering = true))

        if (!requestAudioFocus()) {
            radioLog("startStream", "focus denied")
            reportFocusDenied(station)
            return
        }

        streamJob = playbackScope.launch {
            try {
                val candidates = station.streamCandidates()
                val candidate = candidates.getOrNull(reconnectAttempts) ?: candidates.lastOrNull() ?: station.streamUrl
                val url = resolveRadioStream(candidate, inspect = station.isManualRadioStation(), operationId = playId)
                ensureActive()
                prepareStream(station, url)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                handleUnavailableStream(station, failure)
            }
        }
    }

    private fun prepareStream(station: RadioStation, url: String) {
        if (!playbackRequested || currentStation !== station) return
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
                if (prepared === mediaPlayer && playbackRequested) {
                    try {
                        streamTimeout?.cancel()
                        val track = currentSpoken
                        if (track != null) {
                            val duration = prepared.duration.toLong().coerceAtLeast(0)
                            val saved = if (track.briefing) 0 else positions.getLong(track.id, 0)
                            val resume = if (reconnectAttempts > 0) RadioPlaybackController.state.value.positionMs else saved
                            if (resume in 1 until duration) prepared.seekTo(resume.toInt())
                            prepared.playbackParams = prepared.playbackParams.setSpeed(requestedSpeed)
                            RadioPlaybackController.updateState { it.copy(durationMs = duration, positionMs = resume) }
                            updateSessionMetadata(station, loadArtwork = false)
                            trackPosition(prepared)
                        }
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
                if (ended === mediaPlayer && playbackRequested) {
                    if (currentSpoken == null) handleUnavailableStream(station, java.io.EOFException("Audio stream ended"))
                    else {
                        currentSpoken?.takeIf { it.briefing }?.let {
                            (application as QuickiesApplication).audioDirectory.markBriefingPlayed(it.id)
                        }
                        if (!advanceQueue(1)) stopAndShutdown()
                    }
                }
            }
            player.setOnErrorListener { failed, what, extra ->
                if (failed === mediaPlayer) handleUnavailableStream(station, java.io.IOException("MediaPlayer $what/$extra"))
                true
            }
            player.setOnInfoListener { reporting, what, _ ->
                if (reporting === mediaPlayer && playbackRequested) {
                    when (what) {
                        MediaPlayer.MEDIA_INFO_BUFFERING_START -> {
                            watchStreamTimeout(player, station)
                            bufferStarted = SystemClock.elapsedRealtime()
                            radioLog("onBufferingStart", "buffering")
                            RadioPlaybackController.updateState { it.copy(buffering = true) }
                            publishSessionState()
                        }
                        MediaPlayer.MEDIA_INFO_BUFFERING_END -> {
                            radioLog("onBufferingEnd", "durationMs=${if (bufferStarted > 0) SystemClock.elapsedRealtime() - bufferStarted else "unavailable"}")
                            if (runCatching { reporting.isPlaying }.getOrDefault(false)) streamTimeout?.cancel()
                            bufferStarted = 0
                            RadioPlaybackController.updateState { it.copy(buffering = false) }
                            publishSessionState()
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
            if (player === mediaPlayer && playbackRequested) {
                handleUnavailableStream(station, java.io.IOException("Audio stream timed out"))
            }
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
        if (currentStation !== station) return
        radioLog("handleUnavailableStream", "station=${station.stationUuid} durationMs=${SystemClock.elapsedRealtime() - connectStarted} reason=${failure.message}", failure, true)
        savePosition()
        releasePlayer()
        if (!playbackRequested) {
            RadioPlaybackController.updateState { it.copy(playing = false, buffering = false) }
            updateNotification(station.name, isPlaying = false, buffering = false)
            return
        }
        abandonAudioFocus()
        if (currentSpoken?.briefing == true && advanceQueue(1)) return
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
        playbackRequested = false
        RadioPlaybackController.updateState {
            it.copy(activeStation = station, playing = false, buffering = false,
                errorMessage = "Could not connect to ${station.name}. Stream may be offline.")
        }
        updateNotification(station.name, isPlaying = false, buffering = false)
    }

    private fun pausePlayback() {
        playbackRequested = false
        resumeAfterFocus = false
        streamJob?.cancel()
        savePosition()
        positionUpdates?.cancel()
        streamTimeout?.cancel()
        radioLog("pausePlayback", "pause")
        val playback = RadioPlaybackController.state.value
        if (playback.buffering && !playback.playing) {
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
        val player = mediaPlayer ?: return startStream(station)
        playbackRequested = true
        resumeAfterFocus = false
        if (!requestAudioFocus()) {
            reportFocusDenied(station)
            return
        }
        try {
            player.start()
            if (currentSpoken != null) {
                player.playbackParams = player.playbackParams.setSpeed(requestedSpeed)
                trackPosition(player)
            }
            RadioPlaybackController.updateState { it.copy(playing = true, buffering = false, errorMessage = null) }
            updateNotification(station.name, isPlaying = true, buffering = false)
        } catch (_: Exception) {
            startStream(station)
        }
    }

    private fun reportFocusDenied(station: RadioStation) {
        playbackRequested = false
        resumeAfterFocus = false
        RadioPlaybackController.updateState {
            it.copy(playing = false, buffering = false, errorMessage = "Unable to obtain audio focus.")
        }
        updateNotification(station.name, isPlaying = false, buffering = false)
    }

    private fun stopAndShutdown() {
        playbackRequested = false
        resumeAfterFocus = false
        radioLog("stopAndShutdown", "stop")
        savePosition()
        sleepTimer?.cancel()
        artworkJob?.cancel()
        session.isActive = false
        currentSpoken = null
        RadioPlaybackController.clearQueue()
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
        positionUpdates?.cancel()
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
                "Quickies Audio",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Radio, podcast and news briefing playback controls"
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
        publishSessionState()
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

        session.setSessionActivity(openIntent)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID)
            else @Suppress("DEPRECATION") Notification.Builder(this)
        return builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(stationName.ifBlank { "Quickies Audio" })
            .setContentText(currentSpoken?.publisher ?: "Live Radio")
            .setContentIntent(openIntent)
            .setDeleteIntent(stopIntent)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(isPlaying || buffering)
            .setOnlyAlertOnce(true)
            .setLargeIcon(artwork)
            .addAction(Notification.Action.Builder(
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "Pause" else "Play", toggleIntent).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopIntent).build())
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0, 1))
            .build()
    }

    private fun publishSessionState() {
        val state = RadioPlaybackController.state.value
        val queue = RadioPlaybackController.queue.value
        var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP
        if (currentSpoken != null) {
            if (state.durationMs > 0 && !state.buffering) actions = actions or PlaybackState.ACTION_SEEK_TO or
                PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_REWIND or PlaybackState.ACTION_SET_PLAYBACK_SPEED
            if (queue.index > 0) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
            if (queue.index < queue.tracks.lastIndex) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        }
        val status = when {
            state.buffering -> PlaybackState.STATE_BUFFERING
            state.playing -> PlaybackState.STATE_PLAYING
            state.errorMessage != null -> PlaybackState.STATE_ERROR
            else -> PlaybackState.STATE_PAUSED
        }
        session.setPlaybackState(PlaybackState.Builder().setActions(actions)
            .setState(status, if (currentSpoken != null) state.positionMs else -1L, if (state.playing) state.speed else 0f).build())
        session.isActive = true
    }

    private fun updateSessionMetadata(station: RadioStation, loadArtwork: Boolean = true) {
        if (loadArtwork) {
            artworkJob?.cancel()
            artwork = null
        }
        val track = currentSpoken
        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, station.name)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, track?.publisher ?: listOf(station.state, station.country)
                .filter(String::isNotBlank).joinToString(", ").ifBlank { "Live Radio" })
        if (track != null) metadata.putLong(MediaMetadata.METADATA_KEY_DURATION, RadioPlaybackController.state.value.durationMs)
        artwork?.let { metadata.putBitmap(MediaMetadata.METADATA_KEY_ART, it) }
        session.setMetadata(metadata.build())
        if (!loadArtwork) return
        val url = validRadioUrl(station.favicon) ?: return
        artworkJob = playbackScope.launch {
            val logos = (application as QuickiesApplication).radioLogos
            val image = logos.loader.execute(logos.request(applicationContext, url))
            if (image is SuccessResult && currentStation?.stationUuid == station.stationUuid) {
                artwork = image.drawable.toBitmap()
                updateSessionMetadata(station, loadArtwork = false)
                val state = RadioPlaybackController.state.value
                updateNotification(station.name, state.playing, state.buffering)
            }
        }
    }

    override fun onDestroy() {
        playbackRequested = false
        resumeAfterFocus = false
        savePosition()
        unregisterReceiver(unplugged)
        session.release()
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
        const val ACTION_SPOKEN = "com.example.audio.SPOKEN"
        const val ACTION_QUEUE_INDEX = "com.example.audio.QUEUE_INDEX"
        const val ACTION_SEEK = "com.example.audio.SEEK"
        const val ACTION_SPEED = "com.example.audio.SPEED"
        const val ACTION_SLEEP = "com.example.audio.SLEEP"
        const val EXTRA_NUMBER = "audio_number"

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
