package com.example

import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.audio.AudioFavorites
import com.example.audio.AudioShow
import com.example.audio.pageAudioShows
import com.example.audio.parseAppleShows
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class AudioDirectoryStorageTest {
    @Test
    fun directorySearchIsFiniteAndDoesNotTreatStorefrontAsOriginMetadata() {
        val entries = (1..205).joinToString(",") { index ->
            """{"feedUrl":"https://publisher.example/$index.xml","collectionId":$index,
              "collectionName":"News $index","artistName":"Publisher","primaryGenreName":"News",
              "country":"US","language":"en"}"""
        }
        val shows = parseAppleShows("""{"results":[$entries]}""")
        assertEquals(200, shows.size)
        assertEquals("", shows.first().country)
        assertEquals("", shows.first().language)
        assertEquals("apple:1", shows.first().directoryId)
        assertFalse(pageAudioShows(shows, 10).hasMore)
    }

    @Test
    fun favouritesRetainAliasesWithoutChangingTheirSavedIdentity() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val storage = AudioFavorites(context)
        val show = AudioShow("https://publisher.example/original.xml", "Saved show", "Publisher", "en", "CA",
            aliases = setOf("https://publisher.example/current.xml"))
        storage.write(listOf(show))
        val restored = storage.read().single()
        assertEquals(show.id, restored.id)
        assertEquals(show.aliases, restored.aliases)
        assertEquals(show.country, restored.country)
    }
}
