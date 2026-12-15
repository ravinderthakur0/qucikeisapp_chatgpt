package com.example

import android.net.Uri
import com.example.daily.parseDailyRates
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
