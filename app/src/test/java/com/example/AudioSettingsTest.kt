package com.example

import com.example.audio.AudioSettings
import com.example.audio.AudioShow
import com.example.audio.parseAudioProviderSettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

class AudioSettingsTest {
    private val source = AudioShow("https://publisher.example/feed", "Existing source")
    private val hash = "a".repeat(43)
    private val previous = AudioSettings(sources = listOf(source), apple = false, blocked = setOf(hash))

    @Test
    fun malformedProviderConfigKeepsTheLastKnownControlsAndSources() {
        assertSame(previous, parseAudioProviderSettings(mapOf("apple" to "false"), previous))
        assertSame(previous, parseAudioProviderSettings(mapOf("blocked" to listOf("bad hash")), previous))
        assertSame(previous, parseAudioProviderSettings(mapOf("blocked" to List(151) { hash }), previous))
    }

    @Test
    fun validUpdatesAndAuthoritativeDeletionPreserveLoadedSources() {
        val updated = parseAudioProviderSettings(mapOf("radioBrowser" to false, "blocked" to listOf(hash)), previous)
        assertEquals(previous.sources, updated.sources)
        assertEquals(true, updated.apple)
        assertEquals(false, updated.radioBrowser)
        assertEquals(setOf(hash), updated.blocked)
        assertEquals(AudioSettings(sources = listOf(source)), parseAudioProviderSettings(null, previous))
    }
}
