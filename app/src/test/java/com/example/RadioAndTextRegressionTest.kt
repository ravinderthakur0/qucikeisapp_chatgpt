package com.example

import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.toArticle
import com.example.data.local.toCachedEntity
import com.example.data.radio.LocalRadioStations
import com.example.data.radio.RadioCategory
import com.example.data.radio.RadioFilters
import com.example.data.radio.matches
import com.example.data.radio.matchesRadio
import com.example.data.radio.mergeRadioStations
import com.example.data.radio.parseIcecastDirectory
import com.example.data.radio.parseOnlineRadios
import com.example.data.radio.radioSecondaryText
import com.example.data.radio.playlistStream
import com.example.data.radio.radioSearchFields
import com.example.data.radio.validRadioUrl
import com.example.data.rss.RssFeedParser
import com.example.model.Article
import com.example.model.RadioStation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class RadioAndTextRegressionTest {
    @Test
    fun rssAndOldCachePreserveWordingWhileDecodingEntities() {
        val rss = """
            <rss><channel><title>Arts &amp; Culture</title>
              <item><title>Q&amp;A &mdash; 3 &lt; 5</title><link>https://news.example/one</link>
                <description><![CDATA[<p>Bob &amp; Alice &#x2014; réunis.</p>]]></description>
                <enclosure url="https://news.example/photo.jpg" type="image/jpeg" />
              </item>
            </channel></rss>
        """.trimIndent()
        val result = RssFeedParser().parseXml(rss)
        assertEquals("Arts & Culture", result.feedTitle)
        assertEquals("Q&A — 3 < 5", result.items.single().headline)
        assertEquals("Bob & Alice — réunis.", result.items.single().summary)

        val article = Article(id = "existing", headline = "L’actualité\uFFFC &amp; news",
            publisher = "D'Arcy &amp;amp; Co.", summary = "Keep A < B and &#8212; accents.")
        val restored = article.toCachedEntity().toArticle()
        assertEquals("existing", restored.id)
        assertEquals("L’actualité & news", restored.headline)
        assertEquals("D'Arcy & Co.", restored.publisher)
        assertEquals("Keep A < B and — accents.", restored.summary)
    }

    @Test
    fun radioSearchUsesDirectoryFieldsAndKeepsDifferentRegions() {
        assertTrue(mapOf("language" to "punjabi") in radioSearchFields("Punjabi", RadioCategory.POPULAR))
        assertTrue(mapOf("name" to "REDFM") in radioSearchFields("RED FM", RadioCategory.POPULAR))
        assertTrue(mapOf("countrycode" to "US") in radioSearchFields("USA", RadioCategory.COUNTRIES))
        assertTrue(mapOf("state" to "Toronto") in radioSearchFields("Toronto", RadioCategory.POPULAR))
        val first = RadioStation("1", "RED FM", "https://one.example/live", "Canada", language = "Punjabi")
        val duplicate = first.copy(stationUuid = "2", reliability = 2)
        val another = first.copy(stationUuid = "3", streamUrl = "https://two.example/live", country = "India")
        assertEquals(listOf(duplicate, another), mergeRadioStations("redfm", listOf(first, duplicate, another)))
        assertTrue(matchesRadio(another, "Punjabi", RadioCategory.POPULAR))
        assertTrue(matchesRadio(first.copy(country = "The United States of America"), "USA", RadioCategory.POPULAR))
    }

    @Test
    fun radioProvidersMergeMetadataAndKeepBackupStreams() {
        val page = parseOnlineRadios("""
            {"stations":[{"id":17,"name":"Halifax One","country":"CA","city":"Halifax",
            "stream_url":"https://live.example/second","logo_url":"https://img.example/logo.png",
            "tags":["Nova Scotia","News","English","N/A"]}],"next_offset":40}
        """)
        val online = page.stations.single()
        val browser = RadioStation("known", "Halifax One", "https://LIVE.example:443/first#anchor",
            "Canada", city = "Halifax", tags = "news", language = "english,Unknown", reliability = 2)
        val merged = mergeRadioStations("", listOf(online, browser)).single()
        assertEquals("known", merged.stationUuid)
        assertEquals("https://img.example/logo.png", merged.favicon)
        assertEquals(listOf("https://live.example/second"), merged.alternativeStreams)
        assertEquals("Halifax CA | News | English", merged.radioSecondaryText())
        assertEquals("Ontario CA | Music | English", merged.copy(city = "", state = "Ontario", tags = "rock").radioSecondaryText())
        assertEquals("India | Hindi", merged.copy(country = "India", countryCode = "IN", city = "",
            state = "N/A", tags = "India,Unknown", language = "hindi").radioSecondaryText())
        assertEquals("40", page.next)
    }

    @Test
    fun unfilteredRadioIncludesEnglishNewsFromCanadaAndTheUnitedStates() {
        val requests = radioSearchFields("", RadioCategory.NEWS)
        assertEquals(setOf("CA", "US"), requests.filter { it["language"] == "english" }.mapNotNull { it["countrycode"] }.toSet())
        assertTrue(requests.all { it["tag"] == "news" })
        val ca = RadioStation("ca", "CBC Radio One", "https://ca.example/live", "Canada", language = "English")
        val us = RadioStation("us", "NPR", "https://us.example/live", "United States", language = "english")
        val world = RadioStation("world", "BBC", "https://uk.example/live", "United Kingdom", language = "English", reliability = 2)
        assertEquals(listOf(ca, us, world), mergeRadioStations("", listOf(world, ca, us), preferNorthAmericanEnglish = true))
    }

    @Test
    fun radioLanguageCountryAndGenreFiltersCanBeCombined() {
        val filters = RadioFilters(language = "English", country = "Canada")
        assertEquals(
            listOf(mapOf("tag" to "news", "language" to "english", "countrycode" to "CA")),
            radioSearchFields("", RadioCategory.NEWS, filters)
        )
        val search = radioSearchFields("Toronto", RadioCategory.NEWS, filters)
        assertTrue(search.any { it["state"] == "Toronto" })
        assertTrue(search.all { it["language"] == "english" && it["countrycode"] == "CA" })
        val filipino = RadioStation("1", "Example", "https://example.com/live", "Canada", language = "French,Filipino")
        val filipinoFilter = filters.copy(language = "Filipino / Tagalog")
        assertTrue(filipinoFilter.matches(filipino))
        assertFalse(filipinoFilter.matches(filipino.copy(country = "Philippines")))
        assertFalse(filipinoFilter.matches(filipino.copy(language = "French")))
    }

    @Test
    fun parsesIndependentDirectoryAndCommonPlaylists() {
        val html = """
            <div class="card">
              <div class="card-title">Example Jazz</div>
              <div class="card-footer">
                <a href="/genres/Jazz">Jazz</a><a href="/codecs/MP3">MP3</a>
                <a href="https://live.example/jazz" class="btn-primary">Play</a>
              </div>
            </div>
            <a class="page-link" href="?cursor=next">Next</a>
        """.trimIndent()
        val page = parseIcecastDirectory(html, "https://dir.xiph.org/search")
        val station = page.stations.single()
        assertEquals("Example Jazz", station.name)
        assertEquals("MP3", station.codec)
        assertEquals("next", page.next)
        assertEquals("https://live.example/radio/live.mp3?key=value",
            playlistStream("#EXTM3U\nlive.mp3?key=value", "https://live.example/radio/list.m3u"))
        assertEquals("https://live.example/stream",
            playlistStream("[playlist]\nTitle1=Example\nFile1=https://live.example/stream", "https://live.example/list.pls"))
        val hls = "https://live.example/master.m3u8"
        assertEquals(hls, playlistStream("#EXTM3U\n#EXT-X-VERSION:3\nvariant.m3u8", hls))
        assertEquals("https://stream.radioparadise.com/aac-128",
            playlistStream("http://stream.radioparadise.com:8000/aac-128", "https://stream.radioparadise.com/aac-128.m3u"))
        assertNull(validRadioUrl("https://user:password@live.example/stream"))
        assertNull(playlistStream("http://live.example/stream", "https://live.example/list.m3u"))
    }

    @Test
    fun manualStationsSurviveEditsAndRemoveOnlyTheirOwnLocalData() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val prefs = context.getSharedPreferences("test_radio", Context.MODE_PRIVATE)
        val local = LocalRadioStations(prefs)
        val station = RadioStation("manual_one", "Example", "https://live.example/one", "Canada", language = "French")
        val other = station.copy(stationUuid = "manual_two", name = "Second", streamUrl = "https://live.example/two")
        local.save(station)
        local.save(other)
        local.toggleFavorite(station.stationUuid)
        local.toggleFavorite(other.stationUuid)
        local.recordPlayback(station)
        val changed = station.copy(name = "Edited")
        local.save(changed)
        assertEquals(listOf(changed, other), LocalRadioStations(prefs).stations())
        assertEquals(listOf(changed), local.recent())
        local.delete(station.stationUuid)
        assertEquals(listOf(other), local.stations())
        assertFalse(station.stationUuid in local.favorites())
        assertTrue(other.stationUuid in local.favorites())
        assertTrue(local.recent().isEmpty())
    }
}
