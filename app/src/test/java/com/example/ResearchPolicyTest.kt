package com.example

import com.example.data.research.ResearchMode
import com.example.data.research.ResearchSettings
import com.example.data.research.budget
import com.example.data.research.canonicalEvidenceUrl
import com.example.data.research.modelRangeMatches
import com.example.data.research.researchModels
import com.example.data.research.permitsResearchFetch
import com.example.data.research.stripUnsupportedCitations
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ResearchPolicyTest {
    @Test
    fun downloadOnlyAppendsTheExactRequestedRange() {
        assertTrue(modelRangeMatches("bytes 1024-2047/5000", 1024, 2047, 5000))
        assertFalse(modelRangeMatches("bytes 0-1023/5000", 1024, 2047, 5000))
        assertFalse(modelRangeMatches("bytes 1024-2047/8000", 1024, 2047, 5000))
        assertFalse(modelRangeMatches(null, 1024, 2047, 5000))
        assertEquals(20, researchModels.map { it.id }.distinct().size)
        assertTrue(researchModels.all { it.bytes > 0 && it.sha256.matches(Regex("[0-9a-f]{64}")) })
    }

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
