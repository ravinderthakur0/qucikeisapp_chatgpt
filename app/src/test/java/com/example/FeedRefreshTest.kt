package com.example

import android.app.Application
import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.QuickiesDatabase
import com.example.data.repository.QuickiesRepository
import com.example.data.rss.FeedRefreshProgress
import com.example.data.rss.RssFeedParser
import kotlinx.coroutines.runBlocking
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class FeedRefreshTest {
    @Test
    fun progressCountsCompletedFeedsFailuresAndUniqueNewArticles() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val db = Room.inMemoryDatabaseBuilder(context, QuickiesDatabase::class.java).build()
        try {
            val date = SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss Z", Locale.US).format(Date())
            val feed = """
                <rss><channel><title>Test Feed</title><item>
                <title>A new article from a publisher</title><link>https://example.com/story</link>
                <description>A short description of a new report.</description><pubDate>$date</pubDate>
                <enclosure url="https://example.com/story.jpg" type="image/jpeg" />
                </item><item>
                <title>An article without an image</title><link>https://example.com/missing</link><pubDate>$date</pubDate>
                </item><item>
                <title>An article with invalid image bytes</title><link>https://example.com/broken</link><pubDate>$date</pubDate>
                <enclosure url="https://example.com/broken.jpg" type="image/jpeg" />
                </item></channel></rss>
            """.trimIndent()
            val image = java.io.ByteArrayOutputStream().also { output ->
                val bitmap = java.awt.image.BufferedImage(320, 180, java.awt.image.BufferedImage.TYPE_INT_RGB)
                check(javax.imageio.ImageIO.write(bitmap, "png", output))
            }.toByteArray()
            val client = OkHttpClient.Builder().addInterceptor { chain ->
                val request = chain.request()
                val isImage = request.url.encodedPath.endsWith(".jpg")
                val unavailable = request.url.host == "globalnews.ca" && request.url.encodedPath == "/canada/feed/"
                Response.Builder().request(request).protocol(Protocol.HTTP_1_1)
                    .code(if (unavailable) 503 else 200).message(if (unavailable) "Unavailable" else "OK")
                    .apply { if (isImage) header("Content-Type", "image/png") }
                    .body(when (request.url.encodedPath) {
                        "/broken.jpg" -> "invalid image".toResponseBody("image/png".toMediaType())
                        "/story.jpg" -> image.toResponseBody("image/png".toMediaType())
                        else -> feed.toResponseBody("application/rss+xml".toMediaType())
                    }).build()
            }.build()
            val repository = QuickiesRepository(null, db, RssFeedParser(client))
            val first = mutableListOf<FeedRefreshProgress>()
            val stored = repository.fetchLivePublicRssAndCache { first.add(it) }
            val total = first.first().total
            assertTrue(total > 1)
            assertEquals((0..total).toList(), first.map { it.completed })
            assertEquals(1f, first.last().fraction, 0f)
            assertEquals(1, first.last().failed)
            assertEquals(1, first.last().newArticles)
            assertEquals(1, stored.size)
            val next = mutableListOf<FeedRefreshProgress>()
            repository.fetchLivePublicRssAndCache { next.add(it) }
            assertEquals(0, next.last().newArticles)
        } finally {
            db.close()
        }
    }
}
