package com.example

import com.example.audio.AudioShow
import com.example.audio.AudioSourcePagePublication
import com.example.audio.AudioSourcePageState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioSourcePaginationTest {
    private fun rows(range: IntRange) = range.map { number ->
        AudioShow("https://publisher.example/$number.xml", "Source $number")
    }

    private fun accept(page: AudioSourcePageState, range: IntRange, cached: Boolean): Boolean =
        page.accept(range.map { it.toString().padStart(4, '0') }, rows(range), cached)

    @Test
    fun initialCachedSourcesAppearAndOnlyServerCanConfirmAnEmptyPage() {
        val page = AudioSourcePageState()
        val publication = AudioSourcePagePublication()
        assertTrue(accept(page, 1..3, cached = true))
        assertEquals(rows(1..3), publication.next(listOf(page)))
        assertFalse(page.accept(emptyList(), emptyList(), fromCache = true))
        assertEquals(rows(1..3), page.rows)
        assertNull(publication.next(listOf(page)))
        assertTrue(accept(page, 1..3, cached = false))
        assertTrue(page.serverConfirmed)
        assertNull(publication.next(listOf(page)))
        assertFalse(page.accept(emptyList(), emptyList(), fromCache = true))
        assertNull(publication.next(listOf(page)))
        assertTrue(page.accept(emptyList(), emptyList(), fromCache = false))
        assertEquals(emptyList<AudioShow>(), publication.next(listOf(page)))
    }

    @Test
    fun replacementFailureAndCachedTailDoNotDiscardTheCompletePublishedList() {
        val first = AudioSourcePageState()
        val oldTail = AudioSourcePageState()
        val publication = AudioSourcePagePublication()
        accept(first, 1..150, cached = false)
        accept(oldTail, 151..180, cached = false)
        val original = publication.next(listOf(first, oldTail))
        assertEquals(rows(1..180), original)

        accept(first, 0..149, cached = false)
        val replacement = AudioSourcePageState()
        assertNull(publication.next(listOf(first, replacement)))
        assertFalse(replacement.accept(emptyList(), emptyList(), fromCache = true))
        assertNull(publication.next(listOf(first, replacement)))
        accept(replacement, 150..180, cached = true)
        assertNull(publication.next(listOf(first, replacement)))
        assertEquals(rows(1..180), original)

        accept(replacement, 150..180, cached = false)
        assertEquals(rows(0..180), publication.next(listOf(first, replacement)))
        assertNull(publication.next(listOf(first, replacement)))
    }

    @Test
    fun initialCacheCanGrowButCannotLoseItsTailDuringACursorReplacement() {
        val first = AudioSourcePageState()
        val tail = AudioSourcePageState()
        val publication = AudioSourcePagePublication()
        accept(first, 1..150, cached = true)
        assertEquals(rows(1..150), publication.next(listOf(first, tail)))
        accept(tail, 151..175, cached = true)
        assertEquals(rows(1..175), publication.next(listOf(first, tail)))

        accept(first, 0..149, cached = false)
        val replacement = AudioSourcePageState()
        assertNull(publication.next(listOf(first, replacement)))
        accept(replacement, 150..175, cached = true)
        assertEquals(rows(0..175), publication.next(listOf(first, replacement)))
        accept(replacement, 150..175, cached = false)
        assertNull(publication.next(listOf(first, replacement)))
        assertEquals("0149", first.boundary)
    }
}
