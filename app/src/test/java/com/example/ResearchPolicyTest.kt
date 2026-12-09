package com.example

import com.example.data.research.ResearchMode
import com.example.data.research.ResearchSettings
import com.example.data.research.budget
import com.example.data.research.canonicalEvidenceUrl
import com.example.data.research.permitsResearchFetch
import com.example.data.research.stripUnsupportedCitations
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ResearchPolicyTest {
    @Test
    fun evidenceLinksAndCitationsAreBounded() {
        assertEquals("https://example.org/news?id=12", canonicalEvidenceUrl("https://example.org/news?utm_source=test&id=12#intro"))
        assertNull(canonicalEvidenceUrl("https://127.0.0.1/report"))
        assertNull(canonicalEvidenceUrl("https://reader@example.org/"))
        assertEquals("One [S1] and . ", stripUnsupportedCitations("One [S1] and [S7]. https://invented.example", 2))
    }

    @Test
    fun robotsRulesUseMostSpecificPermission() {
        val robots = "User-agent: *\nDisallow: /hidden/\nAllow: /hidden/public$"
        assertFalse(permitsResearchFetch(robots, "/hidden/private"))
        assertTrue(permitsResearchFetch(robots, "/hidden/public"))
        assertFalse(permitsResearchFetch(robots, "/hidden/public/more"))
    }

    @Test
    fun batterySaverLowersWorkWithoutChangingSavedLimits() {
        val settings = ResearchSettings(mode = ResearchMode.CUSTOM, count = 50, seconds = 0, batterySaver = true)
        val budget = settings.budget("Canadian housing", lowPower = false)
        assertEquals(5, budget.count)
        assertEquals(1, budget.concurrency)
        assertEquals(240, budget.seconds)
        assertEquals(50, settings.count)
    }
}
