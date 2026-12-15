package com.example

import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.audio.audioRelevance
import com.example.audio.builtInAudio
import com.example.audio.loadPopularPodcasts
import com.example.audio.parseBundledAudioJson
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class AudioSourcesTest {
    private fun record(feed: String = "https://publisher.example/daily.xml") = JSONObject()
        .put("feed", feed).put("title", "Daily bulletin").put("publisher", "Publisher")
        .put("language", "fr-CA").put("country", "ca").put("category", "News")
        .put("site", "https://publisher.example/").put("briefing", true)
        .put("featured", false).put("priority", 40).put("terms", "Publisher terms")

    private fun asset(vararg rows: JSONObject) = JSONObject().put("schemaVersion", 1)
        .put("sources", JSONArray(rows.toList())).toString()

    @Test
    fun packagedCatalogueLoadsWithLegacyIdentityAndRequiredCoverage() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val text = context.assets.open("audio/catalogue-v1.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
        val sources = parseBundledAudioJson(text)
        assertEquals(466, sources.size)
        assertEquals(130, sources.count { it.briefing })
        assertEquals(336, sources.count { !it.briefing })
        builtInAudio.forEachIndexed { index, original ->
            assertEquals(original.id, sources[index].id)
            assertEquals(original.terms, sources[index].terms)
        }
        org.junit.Assert.assertTrue(sources.any { it.briefing && it.country == "CA" && it.language == "en" })
        org.junit.Assert.assertTrue(sources.any { it.briefing && it.country == "IN" && it.language == "en" })
        org.junit.Assert.assertTrue(sources.any { it.language.substringBefore('-') == "pa" })
    }

    @Test
    fun popularPodcastsAreSearchableOfflineByHostAliasAndMisspelling() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val text = context.assets.open("audio/catalogue-v1.json").bufferedReader().use { it.readText() }
        val shows = loadPopularPodcasts(context, parseBundledAudioJson(text)).filterNot { it.briefing }
        val expected = mapOf(
            "Raj Shamanee" to "Figuring Out with Raj Shamani",
            "Beer Biceps" to "The Ranveer Show",
            "Ranvir Allahbadia" to "The Ranveer Show",
            "Prakar" to "The Prakhar Gupta Xperience",
            "Andrew Hubreman" to "Huberman Lab",
            "Jay Shety" to "On Purpose with Jay Shetty",
            "Joe Rogen" to "The Joe Rogan Experience",
            "Lex Friedman" to "Lex Fridman Podcast"
        )
        expected.forEach { (query, title) ->
            assertTrue("Expected $title for $query",
                shows.any { it.title.startsWith(title) && audioRelevance(it, query) > 0 })
        }
    }

    @Test
    fun rejectsInvalidRowsWithoutLosingValidNeighbours() {
        val text = asset(
            record("http://publisher.example/http.xml"),
            record("https://127.0.0.1/private.xml"),
            record("https://user:password@publisher.example/secret.xml"),
            record().put("title", "  "),
            record().put("title", 42),
            record().put("category", "Invented category"),
            record().put("country", "XX"),
            record().put("briefing", "true"),
            record().put("site", "https://localhost/"),
            record().put("aliases", JSONArray(listOf("http://publisher.example/old.xml"))),
            record()
        )
        val sources = parseBundledAudioJson(text)
        assertEquals(builtInAudio.size + 1, sources.size)
        assertEquals("Daily bulletin", sources.last().title)
        assertEquals("CA", sources.last().country)
        assertEquals("fr-CA", sources.last().language)
    }

    @Test
    fun malformedUnsupportedAndOversizedAssetsKeepOriginalSources() {
        assertSame(builtInAudio, parseBundledAudioJson("{broken"))
        assertSame(builtInAudio, parseBundledAudioJson("""{"schemaVersion":2,"sources":[]}"""))
        assertSame(builtInAudio, parseBundledAudioJson("""{"schemaVersion":1,"sources":{}}"""))
        assertSame(builtInAudio, parseBundledAudioJson(" ".repeat(500_001)))
        val tooMany = JSONObject().put("schemaVersion", 1)
            .put("sources", JSONArray(List(1501) { JSONObject() })).toString()
        assertSame(builtInAudio, parseBundledAudioJson(tooMany))
        val deeplyNested = "[".repeat(1000) + "0" + "]".repeat(1000)
        assertSame(builtInAudio, parseBundledAudioJson(deeplyNested))
    }

    @Test
    fun mergesCanonicalFeedsWithoutChangingLegacyIdsOrTerms() {
        val legacy = builtInAudio.first()
        val changedLegacy = record(legacy.feed + "?utm_source=catalogue")
            .put("title", "Changed title").put("terms", "Changed terms").put("briefing", false)
        val sources = parseBundledAudioJson(asset(
            changedLegacy,
            record("https://publisher.example/new-legacy.xml").put("aliases", JSONArray(listOf(legacy.feed))),
            record().put("aliases", JSONArray(listOf("https://publisher.example/previous.xml"))),
            record("https://publisher.example/previous.xml"),
            record("https://publisher.example/daily.xml?utm_source=duplicate")
        ))
        assertEquals(builtInAudio.size + 1, sources.size)
        builtInAudio.forEachIndexed { index, original ->
            assertEquals(original.copy(aliases = sources[index].aliases), sources[index])
            assertEquals(original.id, sources[index].id)
            assertEquals(original.terms, sources[index].terms)
        }
        assertEquals(setOf("https://publisher.example/new-legacy.xml"), sources.first().aliases)
        assertEquals("https://publisher.example/daily.xml", sources.last().feed)
        assertEquals(setOf("https://publisher.example/previous.xml"), sources.last().aliases)
    }
}
