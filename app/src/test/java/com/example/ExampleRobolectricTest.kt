package com.example

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Test
import android.app.Application
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class ExampleRobolectricTest {

  @Test
  fun `read string from context`() {
    val context = ApplicationProvider.getApplicationContext<Context>()
    val appName = context.getString(R.string.app_name)
    assertEquals("Quickies", appName)
  }

  @Test
  fun feedsKeepOnlyArticlesWithPhotosAndPreservePublisherText() {
    val result = com.example.data.rss.RssFeedParser().parseXml(
      """
      <rss xmlns:media="http://search.yahoo.com/mrss/">
        <channel><title>Canada</title>
          <item><title>One &amp; two</title><link>https://news.example/One</link>
            <description><![CDATA[<p>Original &amp; original</p>]]></description>
            <media:content url="https://news.example/movie.mp4" type="video/mp4" />
            <media:thumbnail url="https://news.example/photo.jpg" width="640" />
          </item>
          <item><title>Missing photo</title><link>https://news.example/two</link></item>
        </channel>
      </rss>
      """.trimIndent()
    )
    val story = result.items.single()
    assertEquals("One & two", story.headline)
    assertEquals("Original & original", story.summary)
    assertEquals("https://news.example/photo.jpg", story.imageUrl)
  }

  @Test
  fun migratingArticleIdsPreservesSavedArticlesAndRadioFavorites() {
    val context = ApplicationProvider.getApplicationContext<Context>()
    val configuration = androidx.sqlite.db.SupportSQLiteOpenHelper.Configuration.builder(context)
      .callback(object : androidx.sqlite.db.SupportSQLiteOpenHelper.Callback(1) {
        override fun onCreate(db: androidx.sqlite.db.SupportSQLiteDatabase) {
          db.execSQL("CREATE TABLE cached_articles (id TEXT PRIMARY KEY, originalUrl TEXT NOT NULL, canonicalHash TEXT NOT NULL, publishedAtMs INTEGER NOT NULL)")
          db.execSQL("CREATE TABLE local_saved_articles (articleId TEXT PRIMARY KEY, originalUrl TEXT NOT NULL)")
          db.execSQL("CREATE TABLE local_favorite_stations (stationUuid TEXT PRIMARY KEY)")
          db.execSQL("INSERT INTO cached_articles VALUES ('art_old', 'https://news.example/bookmarked', 'art_old', 1)")
          db.execSQL("INSERT INTO local_saved_articles VALUES ('art_old', 'https://news.example/bookmarked?utm_source=rss')")
          db.execSQL("INSERT INTO local_favorite_stations VALUES ('favorite-station')")
        }
        override fun onUpgrade(db: androidx.sqlite.db.SupportSQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit
      }).build()
    androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory().create(configuration).use { helper ->
      val db = helper.writableDatabase
      com.example.data.local.QuickiesDatabase.migrate1To2.migrate(db)
      val expected = com.example.data.rss.articleIdentity("https://news.example/bookmarked", "unused")
      db.query("SELECT articleId FROM local_saved_articles").use {
        it.moveToFirst()
        assertEquals(expected, it.getString(0))
      }
      db.query("SELECT canonicalHash FROM cached_articles").use {
        it.moveToFirst()
        assertEquals(expected, it.getString(0))
      }
      db.query("SELECT stationUuid FROM local_favorite_stations").use {
        it.moveToFirst()
        assertEquals("favorite-station", it.getString(0))
      }
    }
  }
}
