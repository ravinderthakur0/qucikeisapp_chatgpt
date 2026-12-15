package quickies.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ReaderCoreTest {
    @Test fun datesAndGreetings() {
        assertEquals("02-29", ReaderCore.dayKey(2, 29))
        assertEquals("Good morning.", ReaderCore.greeting(4))
        assertEquals("Good afternoon.", ReaderCore.greeting(12))
        assertEquals("Good evening.", ReaderCore.greeting(18))
    }

    @Test fun regionHolidaysAndMovableDates() {
        val novaScotia = DailyHoliday.forYear(2026, "NS")
        assertTrue(novaScotia.any { it.title == "Heritage Day" && it.day == 16 })
        assertTrue(novaScotia.any { it.title == "Good Friday" && it.month == 4 && it.day == 3 })
        assertTrue(DailyHoliday.forYear(2026, "QC").any { it.month == 6 && it.day == 24 })
        assertFalse(DailyHoliday.forYear(2026, "US-CA").any { it.title == "Canada Day" })
    }

    @Test fun linkIdentitiesDoNotAcceptPathsOrShortTokens() {
        assertTrue(ArticleLink.acceptsIdentity("a".repeat(43)))
        assertFalse(ArticleLink.acceptsIdentity("../" + "a".repeat(40)))
        assertFalse(ArticleLink.acceptsIdentity("a".repeat(42)))
    }
}
