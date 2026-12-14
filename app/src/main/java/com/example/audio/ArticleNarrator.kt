package com.example.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.example.model.Article
import com.example.radio.RadioPlaybackController
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.Locale

internal object ArticleNarrator {
    private val _active = MutableStateFlow<String?>(null)
    val active = _active.asStateFlow()
    private var tts: TextToSpeech? = null
    private var ticket = 0
    private var audio: AudioManager? = null
    private var focus: AudioFocusRequest? = null
    private val focusListener = AudioManager.OnAudioFocusChangeListener { if (it < 0) stop() }
    private val main = Handler(Looper.getMainLooper())
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()

    fun toggle(context: Context, article: Article, onUnavailable: () -> Unit) {
        if (_active.value == article.id) {
            stop()
            return
        }
        stop()
        if (RadioPlaybackController.state.value.activeStation != null) RadioPlaybackController.stop(context)
        val session = ++ticket
        _active.value = article.id
        val app = context.applicationContext
        tts = TextToSpeech(app) { status ->
            main.post {
                if (session != ticket) return@post
                val engine = tts ?: return@post
                val language = when {
                    article.originalUrl.contains("/fr/") || article.publisher.startsWith("Radio-Canada", true) -> Locale.CANADA_FRENCH
                    else -> Locale.getDefault()
                }
                if (status != TextToSpeech.SUCCESS || engine.setLanguage(language) < 0 || !requestFocus(app)) {
                    stop()
                    onUnavailable()
                    return@post
                }
                engine.setAudioAttributes(attributes)
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) = Unit
                    override fun onDone(utteranceId: String?) { finish() }
                    @Deprecated("Platform callback")
                    override fun onError(utteranceId: String?) { finish() }
                    private fun finish() { main.post { if (ticket == session) stop() } }
                })
                val text = listOf(article.headline, article.summary).filter(String::isNotBlank).joinToString(". ")
                if (engine.speak(text.take(TextToSpeech.getMaxSpeechInputLength()), TextToSpeech.QUEUE_FLUSH, null,
                        session.toString()) != TextToSpeech.SUCCESS) {
                    stop()
                    onUnavailable()
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun requestFocus(context: Context): Boolean {
        val manager = context.getSystemService(AudioManager::class.java) ?: return false
        audio = manager
        val result = if (Build.VERSION.SDK_INT >= 26) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT).setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener(focusListener, main).build()
            focus = request
            manager.requestAudioFocus(request)
        } else manager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        return result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    @Suppress("DEPRECATION")
    fun stop(id: String? = null) {
        if (id != null && _active.value != id) return
        ticket++
        tts?.stop()
        tts?.shutdown()
        tts = null
        if (Build.VERSION.SDK_INT >= 26) focus?.let { audio?.abandonAudioFocusRequest(it) }
        else audio?.abandonAudioFocus(focusListener)
        focus = null
        audio = null
        _active.value = null
    }
}
