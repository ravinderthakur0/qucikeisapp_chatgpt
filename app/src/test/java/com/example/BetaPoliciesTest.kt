package com.example

import com.example.data.repository.articleRetentionCutoff
import com.example.data.repository.recommendationScore
import com.example.data.rss.StoryClusterEngine
import com.example.data.rss.articleIdentity
import com.example.data.rss.canonicalArticleUrl
import com.example.data.rss.stableArticleId
import com.example.model.Article
import com.example.ui.components.adInsertionAnchors
import org.junit.Assert.*
import org.junit.Test

class BetaPoliciesTest {
    @Test fun trackingParametersAreRemovedWithoutMergingArticleUrls() {
        assertEquals("https://news.example/Stories/Canada?id=1&id=2&cmp=story",
            canonicalArticleUrl("HTTPS://NEWS.EXAMPLE:443/Stories/Canada?id=1&utm_source=rss&id=2&cmp=story#header"))
        assertNotEquals(canonicalArticleUrl("https://news.example/Canada"), canonicalArticleUrl("https://news.example/canada"))
        assertNotEquals(canonicalArticleUrl("https://news.example/story?id=1"), canonicalArticleUrl("https://news.example/story?id=2"))
        assertEquals("", canonicalArticleUrl("file:///private"))
    }

    @Test fun articleIdentityUsesFullSha256() {
        assertEquals("ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0", stableArticleId("abc"))
        assertEquals(43, articleIdentity("HTTPS://NEWS.EXAMPLE/story#part", "legacy1").length)
        assertEquals(articleIdentity("HTTPS://NEWS.EXAMPLE/story#part", "legacy1"),
            articleIdentity("https://news.example/story?utm_source=rss", "legacy2"))
    }

    @Test fun duplicatesDoNotMergeDifferentDevelopments() {
        val coverage = listOf(
            story("cbc", "Modi announces official visit to Canada"),
            story("global", "Modi announces official visit to Canada"),
            story("trade", "Modi signs trade agreement during official visit to Canada"),
            story("dinner", "State dinner menu announced for Modi visit to Canada"),
            story("protest", "Protest organized during Modi's official Canada visit")
        )
        assertEquals(4, StoryClusterEngine.clusterArticles(coverage).size)
        assertEquals(2, StoryClusterEngine.clusterArticles(coverage).maxOf { it.totalSources })
    }

    @Test fun rankingUsesRecencyInterestsAndBoundedPopularity() {
        val now = 1_000_000_000L
        val new = story("new", "New report").copy(publishedAtMs = now)
        val old = new.copy(publishedAtMs = now - 7 * 86_400_000)
        val base = recommendationScore(new, now, 0.0, false, 0.0)
        assertTrue(base > recommendationScore(old, now, 0.0, false, 0.0))
        assertTrue(recommendationScore(new, now, 16.0, true, .5) > base)
        assertEquals(recommendationScore(new, now, 0.0, false, 1.0), recommendationScore(new, now, 0.0, false, 999.0), 0.0)
    }

    @Test fun retentionAndNativeAdAnchorsRespectBoundaries() {
        val now = 1_000_000_000L
        assertEquals(now - 259_200_000, articleRetentionCutoff(now))
        val keys = (1..15).map(Int::toString)
        assertEquals(listOf("6", "12"), adInsertionAnchors(keys, 6))
        assertTrue(adInsertionAnchors(keys.take(6), 6).isEmpty())
        assertEquals(listOf("3", "6", "9", "12"), adInsertionAnchors(keys, 3))
    }

    private fun story(id: String, title: String) = Article(
        id = id, headline = title, originalUrl = "https://news.example/$id", category = "Canada",
        imageUrl = "https://news.example/$id.jpg", publishedAtMs = 1_000_000_000L
    )
}
