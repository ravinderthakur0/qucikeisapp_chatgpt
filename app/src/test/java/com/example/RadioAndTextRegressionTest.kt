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
        val xml = """
            <directory>
              <entry><server_name>Example Jazz</server_name><server_type>audio/mpeg</server_type>
                <listen_url>https://live.example/jazz</listen_url><genre>Jazz</genre><bitrate>128</bitrate>
              </entry>
              <entry><server_name>Insecure</server_name><server_type>audio/mpeg</server_type>
                <listen_url>http://live.example/plain</listen_url>
              </entry>
            </directory>
        """.trimIndent()
        val station = parseIcecastDirectory(xml).single()
        assertEquals("Example Jazz", station.name)
        assertEquals(128, station.bitrate)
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
