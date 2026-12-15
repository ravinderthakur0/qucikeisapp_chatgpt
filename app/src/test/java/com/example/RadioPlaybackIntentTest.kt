package com.example

import android.app.Application
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import com.example.audio.SpokenTrack
import com.example.model.RadioStation
import com.example.radio.RadioPlaybackController
import com.example.radio.RadioPlaybackService
import com.example.radio.RadioPlaybackState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowMediaPlayer
import org.robolectric.shadows.util.DataSource
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter

@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class RadioPlaybackIntentTest {
    private val scheduler = TestCoroutineScheduler()
    private val station = RadioStation("test", "Test audio", "https://audio.example/live", "CA")
    private lateinit var controller: ServiceController<RadioPlaybackService>
    private lateinit var service: RadioPlaybackService

    @Before
    fun setUp() {
        Dispatchers.setMain(StandardTestDispatcher(scheduler))
        RadioPlaybackController.clearQueue()
        RadioPlaybackController.updateState { RadioPlaybackState() }
        controller = Robolectric.buildService(RadioPlaybackService::class.java).create()
        service = controller.get()
    }

    @After
    fun tearDown() {
        controller.destroy()
        RadioPlaybackController.clearQueue()
        RadioPlaybackController.updateState { RadioPlaybackState() }
        Dispatchers.resetMain()
    }

    @Test
    fun pausedPodcastErrorKeepsPositionAndQueueWithoutRetrying() {
        val player = playingPlayer()
        val track = attachQueue(briefing = false)
        shadowOf(player).setCurrentPosition(12_000)
        call("pausePlayback")

        shadowOf(player).invokeErrorListener(MediaPlayer.MEDIA_ERROR_UNKNOWN, 0)

        assertQuiet()
        assertEquals(0, field<Int>("reconnectAttempts"))
        assertEquals(0, RadioPlaybackController.queue.value.index)
        assertEquals(track.id, RadioPlaybackController.queue.value.current?.id)
        assertEquals(12_000L, RadioPlaybackController.state.value.positionMs)
        assertEquals(12_000L, service.getSharedPreferences("quickies_audio_positions", Context.MODE_PRIVATE)
            .getLong(track.id, -1))
        assertNull(field<MediaPlayer?>("mediaPlayer"))
    }

    @Test
    fun pausedBriefingCompletionDoesNotAdvanceOrMarkItPlayed() {
        val player = playingPlayer()
        val track = attachQueue(briefing = true)
        call("pausePlayback")

        shadowOf(player).invokeCompletionListener()

        assertQuiet()
        assertEquals(0, RadioPlaybackController.queue.value.index)
        assertEquals(track.id, RadioPlaybackController.queue.value.current?.id)
        assertEquals(track, field<SpokenTrack?>("currentSpoken"))
    }

    @Test
    fun latePreparedAndBufferingCallbacksCannotResumePausedAudio() {
        val player = playingPlayer()
        call("pausePlayback")

        shadowOf(player).invokePreparedListener()
        shadowOf(player).invokeInfoListener(MediaPlayer.MEDIA_INFO_BUFFERING_START, 0)

        assertQuiet()
        assertFalse(player.isPlaying)
        assertEquals(PlaybackState.STATE_PAUSED, publishedPlaybackState())
    }

    @Test
    fun focusLossAndHeadphoneUnplugPreventErrorRecovery() {
        for (unplug in listOf(false, true)) {
            val player = playingPlayer()
            if (unplug) {
                field<BroadcastReceiver>("unplugged").onReceive(service,
                    Intent(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
            } else {
                field<AudioManager.OnAudioFocusChangeListener>("focusChangeListener")
                    .onAudioFocusChange(AudioManager.AUDIOFOCUS_LOSS)
            }
            shadowOf(player).invokeErrorListener(MediaPlayer.MEDIA_ERROR_UNKNOWN, 0)
            assertQuiet()
            assertEquals(0, field<Int>("reconnectAttempts"))
        }
    }

    @Test
    fun explicitPauseDuringTransientFocusLossCancelsAutomaticResume() {
        playingPlayer()
        val focus = field<AudioManager.OnAudioFocusChangeListener>("focusChangeListener")
        focus.onAudioFocusChange(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        assertTrue(field<Boolean>("resumeAfterFocus"))
        focus.onAudioFocusChange(AudioManager.AUDIOFOCUS_GAIN)
        assertTrue(RadioPlaybackController.state.value.playing)
        focus.onAudioFocusChange(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)

        call("pausePlayback")
        focus.onAudioFocusChange(AudioManager.AUDIOFOCUS_GAIN)

        assertQuiet()
        assertFalse(field<Boolean>("resumeAfterFocus"))
    }

    @Test
    fun retryWhilePlayingIsCancelledByPauseAndCannotRestartLater() {
        val player = playingPlayer()
        shadowOf(player).invokeErrorListener(MediaPlayer.MEDIA_ERROR_UNKNOWN, 0)
        assertTrue(RadioPlaybackController.state.value.buffering)
        assertTrue(field<Boolean>("playbackRequested"))
        assertEquals(1, field<Int>("reconnectAttempts"))
        val retry = field<Job>("streamJob")
        scheduler.runCurrent()

        call("pausePlayback")
        scheduler.advanceTimeBy(5_000)
        scheduler.runCurrent()
        call("startStream", ClassParameter.from(RadioStation::class.java, station),
            ClassParameter.from(Boolean::class.javaPrimitiveType!!, true))

        assertQuiet()
        assertTrue(retry.isCancelled)
        assertNull(field<MediaPlayer?>("mediaPlayer"))
        assertEquals(1, field<Int>("reconnectAttempts"))
    }

    @Test
    fun naturalPodcastCompletionStillAdvancesTheQueue() {
        val player = playingPlayer()
        attachQueue(briefing = false)

        shadowOf(player).invokeCompletionListener()

        assertEquals(1, RadioPlaybackController.queue.value.index)
        assertEquals("next", RadioPlaybackController.queue.value.current?.id)
        assertTrue(field<Boolean>("playbackRequested"))
        assertTrue(RadioPlaybackController.state.value.buffering)
    }

    @Test
    fun stoppedPlayerCannotRestartFromLateCallbacks() {
        val player = playingPlayer()
        attachQueue(briefing = true)
        call("stopAndShutdown")

        shadowOf(player).invokePreparedListener()
        shadowOf(player).invokeErrorListener(MediaPlayer.MEDIA_ERROR_UNKNOWN, 0)
        shadowOf(player).invokeCompletionListener()

        assertQuiet()
        assertNull(field<RadioStation?>("currentStation"))
        assertNull(field<MediaPlayer?>("mediaPlayer"))
        assertTrue(RadioPlaybackController.queue.value.tracks.isEmpty())
    }

    @Test
    fun deniedFocusClearsBufferingAndPublishesAnOsErrorState() {
        val audioManager = shadowOf(service.getSystemService(Context.AUDIO_SERVICE) as AudioManager)
        audioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_FAILED)

        call("startStream", ClassParameter.from(RadioStation::class.java, station),
            ClassParameter.from(Boolean::class.javaPrimitiveType!!, false))

        assertQuiet()
        assertNotNull(RadioPlaybackController.state.value.errorMessage)
        assertEquals(PlaybackState.STATE_ERROR, publishedPlaybackState())

        playingPlayer()
        call("pausePlayback")
        audioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_FAILED)
        call("resumePlayback")

        assertQuiet()
        assertNotNull(RadioPlaybackController.state.value.errorMessage)
        assertEquals(PlaybackState.STATE_ERROR, publishedPlaybackState())
    }

    private fun playingPlayer(): MediaPlayer {
        ReflectionHelpers.setField(service, "currentStation", station)
        ReflectionHelpers.setField(service, "playbackRequested", true)
        RadioPlaybackController.updateState { RadioPlaybackState(activeStation = station, buffering = true) }
        ShadowMediaPlayer.addMediaInfo(DataSource.toDataSource(station.streamUrl), ShadowMediaPlayer.MediaInfo(60_000, -1))
        call("prepareStream", ClassParameter.from(RadioStation::class.java, station),
            ClassParameter.from(String::class.java, station.streamUrl))
        return field<MediaPlayer>("mediaPlayer").also { shadowOf(it).invokePreparedListener() }
    }

    private fun attachQueue(briefing: Boolean): SpokenTrack {
        val track = SpokenTrack("first", "First", "Publisher", station.streamUrl,
            durationMs = 60_000, briefing = briefing)
        RadioPlaybackController.startQueue(service, listOf(track, track.copy(id = "next", title = "Next")), 0)
        ReflectionHelpers.setField(service, "currentSpoken", track)
        RadioPlaybackController.updateState { it.copy(spoken = track, positionMs = 12_000, durationMs = 60_000) }
        return track
    }

    // Robolectric does not propagate MediaSession updates to its shadow MediaController.
    private fun publishedPlaybackState(): Int? =
        ReflectionHelpers.getField<PlaybackState?>(field<MediaSession>("session"), "mPlaybackState")?.state

    private fun assertQuiet() {
        assertFalse(field<Boolean>("playbackRequested"))
        assertFalse(RadioPlaybackController.state.value.playing)
        assertFalse(RadioPlaybackController.state.value.buffering)
    }

    private fun <T> field(name: String): T = ReflectionHelpers.getField(service, name)

    private fun call(name: String, vararg parameters: ClassParameter<*>) {
        ReflectionHelpers.callInstanceMethod<Any?>(service, name, *parameters)
    }
}
