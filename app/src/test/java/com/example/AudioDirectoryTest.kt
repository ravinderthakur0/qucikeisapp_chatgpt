package com.example

import com.example.audio.AudioQueue
import com.example.audio.AudioEpisode
import com.example.audio.AudioSearch
import com.example.audio.AudioShow
import com.example.audio.SpokenTrack
import com.example.audio.audioSearchResults
import com.example.audio.canonicalAudioFeed
import com.example.audio.combineShows
import com.example.audio.expandedAudioBlocks
import com.example.audio.latestBulletins
import com.example.audio.matchesAudio
import com.example.audio.parseAudioFeed
import com.example.audio.pageAudioShows
import com.example.audio.playableAudioUrl
import com.example.audio.sameAudioShow
import com.example.data.rss.stableArticleId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioDirectoryTest {
    private val feed = "https://publisher.example/podcast.xml"

    @Test
    fun podcastSearchRanksHostAliasesAndTyposWithinSelectedFilters() {
        val india = AudioShow("https://example.com/raj", "Figuring Out with Raj Shamani", "Raj Shamani", "hi", "IN",
            "Business", keywords = "entrepreneurship interviews")
        val english = AudioShow("https://example.com/beer", "The Ranveer Show", "BeerBiceps", "en", "IN",
            "Culture", keywords = "Ranveer Allahbadia Beer Biceps")
        val huberman = AudioShow("https://example.com/huberman", "Huberman Lab", "Scicomm Media", "en", "US",
            "Health", keywords = "Andrew Huberman")
        val shows = listOf(huberman, english, india)
        assertEquals(india.id, com.example.audio.audioSearchResults(shows, emptyList(),
            AudioSearch("Raj Shmani", "Business", "hi", "IN")).first().id)
        assertEquals(english.id, com.example.audio.audioSearchResults(shows, emptyList(),
            AudioSearch("Beer Biceps")).first().id)
        assertEquals(english.id, com.example.audio.audioSearchResults(shows, emptyList(),
            AudioSearch("Ranver Allahbadia")).first().id)
        assertEquals(huberman.id, com.example.audio.audioSearchResults(shows, emptyList(),
            AudioSearch("Andrw Huberman")).first().id)
        assertTrue(com.example.audio.audioSearchResults(shows, emptyList(),
            AudioSearch("Raj Shamani", country = "US")).isEmpty())
    }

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
                <itunes:duration>4:00</itunes:duration>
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

    @Test
    fun localPaginationContinuesPastEightyAndEndsWithTheActualResults() {
        val local = (1..265).map { AudioShow("https://publisher.example/$it.xml", "Show $it") }
        val remote = listOf(local.first(), AudioShow("https://another.example/show.xml", "One more"))
        val all = audioSearchResults(local, remote, AudioSearch(""))
        val fourth = pageAudioShows(all, 4)
        val fifth = pageAudioShows(all, 5)
        assertEquals(80, fourth.shows.size)
        assertTrue(fourth.hasMore)
        assertEquals(100, fifth.shows.size)
        assertEquals(fourth.shows, fifth.shows.take(80))
        val last = pageAudioShows(all, 14)
        assertEquals(266, last.shows.size)
        assertFalse(last.hasMore)
        assertEquals(last, pageAudioShows(all, Int.MAX_VALUE))
        assertFalse(pageAudioShows(emptyList(), 1).hasMore)
    }

    @Test
    fun filteringRetainsKnownMetadataAndDoesNotAssignAnOriginToUnknownShows() {
        val known = AudioShow(feed, "Actualités", "Publisher", "fr-CA", "CA", "News")
        val discovered = listOf(known.copy(language = "", country = "", directoryId = "apple:123"),
            AudioShow("https://another.example/feed", "Actualités", "Other publisher", category = "News"))
        val filtered = audioSearchResults(listOf(known), discovered,
            AudioSearch("actualites", language = "fr", country = "ca", category = "News"))
        assertEquals(1, filtered.size)
        assertEquals("CA", filtered.single().country)
        assertEquals("fr-CA", filtered.single().language)
        assertEquals("apple:123", filtered.single().directoryId)
        assertFalse(matchesAudio(discovered.last(), AudioSearch("", country = "not a country")))
    }

    @Test
    fun providerTopicMatchesSurviveWithoutInventingStructuredMetadata() {
        val radiolab = AudioShow("https://publisher.example/radiolab.xml", "Radiolab", "Publisher", "en", "US", "Education")
        val direct = AudioShow(feed, "Science daily", "Publisher", "en", "US", "Education")
        val online = listOf(radiolab.copy(language = "", country = "", category = "", directoryId = "apple:1"),
            AudioShow("https://unknown.example/feed.xml", "Another topic match", category = "Education"))
        val query = AudioSearch("science", category = "Education", language = "en", country = "US")
        val results = audioSearchResults(listOf(radiolab, direct), online, query)
        assertEquals(listOf("Science daily", "Radiolab"), results.map { it.title })
        assertEquals(radiolab.id, results.last().id)
        assertEquals("apple:1", results.last().directoryId)
        assertTrue(audioSearchResults(emptyList(), online, query).isEmpty())
    }

    @Test
    fun aSharedTitleIsNotAFeedIdentityAndSelfLinksCannotMoveFavourites() {
        val first = AudioShow(feed, "Daily News", "Same publisher", "en", "US")
        val second = first.copy(feed = "https://publisher.example/regional.xml")
        assertEquals(2, combineShows(listOf(first, second)).size)
        assertEquals(1, combineShows(listOf(first.copy(guid = "show-guid"), second.copy(guid = "show-guid"))).size)
        val xml = """
          <rss xmlns:atom="urn:atom" xmlns:podcast="urn:podcast"><channel>
            <atom:link rel="self" href="https://unrelated.example/claimed.xml"/>
            <item><title>Episode</title><guid>episode-1</guid><podcast:guid>not-a-show-guid</podcast:guid>
              <enclosure url="https://publisher.example/audio.mp3" type="audio/mpeg"/></item>
          </channel></rss>
        """.trimIndent()
        val parsed = parseAudioFeed(xml, first)
        assertEquals(first.id, parsed.show.id)
        assertEquals(feed, parsed.show.feed)
        assertEquals("", parsed.show.guid)
        assertFalse(parsed.episodes.single().track.id == parseAudioFeed(xml, second).episodes.single().track.id)
    }

    @Test
    fun verifiedFeedAliasesKeepTheOriginalIdentityAndRemainBlocked() {
        val migrated = "https://publisher.example/new-feed.xml"
        val original = AudioShow(feed, "Original title", "Publisher", "en", "CA", aliases = setOf(migrated))
        val apple = AudioShow(migrated, "Directory title", directoryId = "apple:123")
        val merged = combineShows(listOf(original, apple)).single()
        assertEquals(original.id, merged.id)
        assertEquals("Original title", merged.title)
        assertEquals("apple:123", merged.directoryId)
        assertTrue(migrated in merged.aliases)
        val bridged = combineShows(listOf(original.copy(aliases = emptySet()), apple, original)).single()
        assertEquals(original.id, bridged.id)
        assertTrue(migrated in bridged.aliases)
        val fromOld = expandedAudioBlocks(listOf(merged), setOf(stableArticleId(feed)))
        val fromNew = expandedAudioBlocks(listOf(merged), setOf(stableArticleId(migrated)))
        assertTrue(stableArticleId(migrated) in fromOld)
        assertTrue(stableArticleId(feed) in fromNew)
        assertFalse(stableArticleId("https://unrelated.example/feed") in fromOld)
    }

    @Test
    fun favouriteMatchingUsesVerifiedIdentityAndKeepsDifferentKindsSeparate() {
        val migrated = "https://publisher.example/new.xml"
        val saved = AudioShow(feed, "Daily news", "Publisher", guid = "channel-guid", directoryId = "apple:9",
            aliases = setOf(migrated))
        assertTrue(sameAudioShow(saved, AudioShow(migrated, "Renamed show")))
        assertTrue(sameAudioShow(saved, AudioShow("https://other.example/feed", "Different display title", guid = "channel-guid")))
        assertTrue(sameAudioShow(saved, AudioShow("https://other.example/feed", "Different display title", directoryId = "apple:9")))
        assertFalse(sameAudioShow(saved, AudioShow("https://unrelated.example/feed", "Daily news", "Publisher")))
        assertFalse(sameAudioShow(saved, saved.copy(briefing = true)))
        assertEquals(saved.id, combineShows(listOf(saved, AudioShow(migrated, "Renamed show"))).single().id)
    }

    @Test
    fun bbcDownloadResolverOnlyUpgradesTheVerifiedPublisherRoute() {
        val path = "/mediaselector/6/redir/version/2.0/mediaset/audio-nondrm-download-rss-low/proto/http/vpid/p0pt6pnc.mp3"
        val expected = "https://open.live.bbc.co.uk" + path.replace("/proto/http/", "/proto/https/")
        assertEquals(expected, playableAudioUrl("http://open.live.bbc.co.uk$path"))
        assertEquals(expected + "?token=keep", playableAudioUrl("https://open.live.bbc.co.uk$path?token=keep"))
        assertNull(playableAudioUrl("http://open.live.bbc.co.uk.evil.example$path"))
        assertNull(playableAudioUrl("http://publisher.example$path"))
        assertNull(playableAudioUrl("http://open.live.bbc.co.uk/other.mp3"))
        assertNull(playableAudioUrl("http://user:pass@open.live.bbc.co.uk$path"))
        assertEquals("https://publisher.example/episode.mp3", playableAudioUrl("https://publisher.example/episode.mp3"))
    }

    @Test
    fun briefingsRequireKnownShortDurationsAndSkipNarrowTrailerMarkers() {
        val xml = """
          <rss xmlns:itunes="urn:itunes"><channel>
            <item><title>Headlines</title><itunes:duration>20:00</itunes:duration><enclosure url="https://publisher.example/a.mp3"/></item>
            <item><title>Unknown duration</title><enclosure url="https://publisher.example/b.mp3"/></item>
            <item><title>Too long</title><itunes:duration>20:01</itunes:duration><enclosure url="https://publisher.example/c.mp3"/></item>
            <item><title>Next season</title><itunes:episodeType>trailer</itunes:episodeType><itunes:duration>0:30</itunes:duration><enclosure url="https://publisher.example/d.mp3"/></item>
            <item><title>Trailer: Our news show</title><itunes:duration>0:30</itunes:duration><enclosure url="https://publisher.example/e.mp3"/></item>
            <item><title>New film trailer sparks debate</title><itunes:duration>2:00</itunes:duration><enclosure url="https://publisher.example/f.mp3"/></item>
            <item><title>Invalid duration</title><itunes:duration>3:99</itunes:duration><enclosure url="https://publisher.example/g.mp3"/></item>
          </channel></rss>
        """.trimIndent()
        val brief = parseAudioFeed(xml, AudioShow(feed, "News", briefing = true))
        assertEquals(listOf("Headlines", "New film trailer sparks debate"), brief.episodes.map { it.track.title })
        val podcast = parseAudioFeed(xml, AudioShow(feed, "Podcast"))
        assertTrue(podcast.episodes.any { it.track.title == "Unknown duration" && it.track.durationMs == 0L })
    }

    @Test
    fun currentTimestampsCannotMakeAppPromotionsOrFutureNewsEligible() {
        val xml = """
          <rss xmlns:itunes="urn:itunes"><channel><item>
            <title>Retrouvez tous les épisodes sur l’appli Radio France</title>
            <itunes:duration>00:00:12</itunes:duration><enclosure url="https://publisher.example/promo.mp3"/>
          </item></channel></rss>
        """.trimIndent()
        assertTrue(parseAudioFeed(xml, AudioShow("https://radiofrance-podcast.net/rss.xml", "France Info", briefing = true)).episodes.isEmpty())
        val now = 1_797_271_200_000L
        fun episode(id: String, date: Long, duration: Long = 120_000L) = AudioEpisode(
            SpokenTrack(id, "News $id", "Publisher", "https://publisher.example/$id.mp3", durationMs = duration, briefing = true), date, "")
        val rows = listOf(episode("current", now - 1000), episode("missing", 0), episode("future", now + 60_000),
            episode("old", now - 4 * 24 * 60 * 60_000L), episode("unknown", now, 0))
        assertEquals(listOf("current"), latestBulletins(rows, now).map { it.track.id })
    }
}
