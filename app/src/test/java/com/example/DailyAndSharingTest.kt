package com.example

import android.net.Uri
import com.example.daily.activeWeatherAlerts
import com.example.daily.parseDailyRates
import com.example.daily.weatherIconHasRain
import org.json.JSONArray
import java.time.Instant
import com.example.model.Article
import com.example.sharing.quickiesArticleLink
import com.example.sharing.readSharedArticle
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class DailyAndSharingTest {
    @Test fun articleShareDropsTrackingAndRejectsTamperedUrls() {
        val article = Article(headline = "Weather & transit", publisher = "Example",
            originalUrl = "https://example.com/news?utm_source=app&edition=local")
        val link = Uri.parse(quickiesArticleLink(article)!!)
        val decoded = readSharedArticle(link)
        assertEquals(article.headline, decoded?.headline)
        assertEquals("https://example.com/news?edition=local", decoded?.originalUrl)
        assertNull(readSharedArticle(Uri.parse(link.toString().replace("edition%3Dlocal", "edition%3Dother"))))
        assertNull(quickiesArticleLink(Article(originalUrl = "http://127.0.0.1/private")))
    }

    @Test fun onlyActiveOfficialWeatherAlertsAppearFromCachedForecasts() {
        val rows = JSONArray("""
            [
              {"description":{"en":"Rainfall warning"},"expiryTime":{"en":"2026-12-16T12:00:00Z"},"url":{"en":"https://weather.gc.ca/warnings/report_e.html?active"}},
              {"description":{"en":"Expired warning"},"expiryTime":{"en":"2026-12-15T10:00:00Z"},"url":{"en":"https://weather.gc.ca/warnings/report_e.html?expired"}},
              {"description":{"en":"Invalid link"},"expiryTime":{"en":"2026-12-16T12:00:00Z"},"url":{"en":"https://example.com/inactive"}}
            ]
        """)
        val active = activeWeatherAlerts(rows, Instant.parse("2026-12-15T18:00:00Z"))
        assertEquals(listOf("Rainfall warning"), active.map { it.title })
        assertTrue(activeWeatherAlerts(rows, Instant.parse("2026-12-16T12:00:00Z")).isEmpty())
    }

    @Test fun currentAndHourlyWeatherArtDistinguishClearSkiesFromDrizzle() {
        assertFalse(weatherIconHasRain(0))
        assertFalse(weatherIconHasRain(30))
        assertTrue(weatherIconHasRain(28))
    }

    @Test fun liveRainAndNightDescriptionsTakePriorityOverTheProviderIcon() {
        val now = Instant.parse("2026-12-16T22:00:00Z")
        val rise = Instant.parse("2026-12-16T11:41:00Z")
        val set = Instant.parse("2026-12-16T20:24:00Z")
        assertEquals(12, com.example.daily.weatherIllustration("Light rain", 0, now, rise, set))
        assertEquals(30, com.example.daily.weatherIllustration("Clear", 0, now, rise, set))
        assertEquals(24, com.example.daily.weatherIllustration("Fog", null, now, rise, set))
        assertNull(com.example.daily.weatherIllustration(null, null, now, rise, set))
    }

    @Test fun currencyParserUsesOnlyValidPairedReferenceRates() {
        val xml = """<Cube><Cube time="2026-12-15"><Cube currency="USD" rate="1.2"/>
            <Cube currency="CAD" rate="1.6"/></Cube><Cube time="2026-12-14">
            <Cube currency="USD" rate="1.2"/><Cube currency="CAD" rate="0"/></Cube></Cube>"""
        val rows = parseDailyRates(xml)!!.getJSONArray("quotes")
        assertEquals(1, rows.length())
        assertEquals(.75, rows.getJSONObject(0).getDouble("value"), .0001)
        assertNull(parseDailyRates("<Cube />"))
    }
}
