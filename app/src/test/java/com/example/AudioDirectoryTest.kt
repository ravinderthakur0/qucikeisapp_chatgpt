package com.example

import com.example.audio.AudioQueue
import com.example.audio.AudioSearch
import com.example.audio.AudioShow
import com.example.audio.SpokenTrack
import com.example.audio.canonicalAudioFeed
import com.example.audio.combineShows
import com.example.audio.latestBulletins
import com.example.audio.matchesAudio
import com.example.audio.parseAudioFeed
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioDirectoryTest {
    private val feed = "https://publisher.example/podcast.xml"

    @Test
    fun extractsOnlyUniquePlayableShortBulletins() {
        val show = AudioShow(feed, "Daily news", "Publisher", briefing = true)
        val document = """
            <rss xmlns:itunes="urn:itunes" xmlns:atom="urn:atom">
              <channel><title>Daily news</title><language>en</language>
              <atom:link rel="next" href="older.xml"/>
              <item><title>New bulletin</title><guid>a</guid><pubDate>Mon, 14 Dec 2026 17:00:00 GMT</pubDate>
                <itunes:duration>4:58</itunes:duration><enclosure url="https://publisher.example/new.mp3" type="audio/mpeg"/></item>
              <item><title>Duplicate</title><guid>a</guid><enclosure url="https://publisher.example/copy.mp3" type="audio/mpeg"/></item>
              <item><title>Older bulletin</title><guid>b</guid><pubDate>Mon, 07 Dec 2026 17:00:00 GMT</pubDate>
                <enclosure url="https://publisher.example/old.mp3" type="audio/mpeg"/></item>
              <item><title>Long interview</title><guid>c</guid><itunes:duration>38:00</itunes:duration>
                <enclosure url="https://publisher.example/interview.mp3" type="audio/mpeg"/></item>
              <item><title>Video only</title><enclosure url="https://publisher.example/clip.mp4" type="video/mp4"/></item>
              </channel>
            </rss>
        """.trimIndent()
        val parsed = parseAudioFeed(document, show)
        assertEquals(listOf("New bulletin", "Older bulletin"), parsed.episodes.map { it.track.title })
        assertEquals("en", parsed.show.language)
        assertEquals("https://publisher.example/older.xml", parsed.next)
        assertEquals(298_000L, parsed.episodes.first().track.durationMs)
        assertEquals("New bulletin", latestBulletins(parsed.episodes, 1797271200000L).single().track.title)
    }

    @Test
    fun mergesDirectoryRecordsAndRespectsCountryAndLanguage() {
        val show = AudioShow(feed, "A show", "Publisher", "fr", "CA")
        assertEquals(feed, canonicalAudioFeed(feed + "?utm_source=example#listen"))
        assertNull(canonicalAudioFeed("https://127.0.0.1/feed"))
        val logo = "https://publisher.example/logo.png"
        val matched = combineShows(listOf(show, show.copy(artwork = logo), show.copy(feed = feed + "?edition=fr", country = "FR")))
        assertEquals(2, matched.size)
        assertEquals(logo, matched.first().artwork)
        assertTrue(matchesAudio(matched.first(), AudioSearch("", language = "fr", country = "CA")))
        assertFalse(matchesAudio(matched.first(), AudioSearch("", language = "en", country = "CA")))
    }

    @Test
    fun reorderingPreservesCurrentlyPlayingEpisode() {
        val tracks = listOf("a", "b", "c").map { SpokenTrack(it, it, "Publisher", "https://publisher.example/" + it) }
        val queue = AudioQueue(tracks, 1).move(1, 2)
        assertEquals("b", queue.current?.id)
        assertEquals(listOf("a", "c", "b"), queue.tracks.map { it.id })
    }
}
