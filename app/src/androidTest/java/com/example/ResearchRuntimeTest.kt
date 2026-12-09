package com.example

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.example.data.research.ResearchAnalysis
import com.example.data.research.ResearchDiscovery
import com.example.data.research.ResearchInference
import com.example.data.research.ResearchMode
import com.example.data.research.ResearchModelStore
import com.example.data.research.ResearchSettings
import com.example.data.research.ResearchStore
import com.example.data.research.researchModels
import com.example.data.research.samplePrompts
import com.example.model.Article
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ResearchRuntimeTest {
    @Test
    fun verifiedModelResearchesCachedEvidenceAndKeepsAConversation() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val model = researchModels.single()
        val files = ResearchModelStore(context)
        files.download(model, canContinue = { true }) {}
        assertTrue(files.downloaded(model))

        val article = Article(id = "offline-smoke", headline = "Halifax library opens with 80 seats",
            summary = "The Halifax North Library opened on May 3. It has 80 seats and stays open until 7 p.m.",
            originalUrl = "https://example.com/halifax-library", publisher = "Example Local")
        val engine = ResearchAnalysis(ResearchDiscovery(context), ResearchInference(context, files))
        val report = engine.research(model, article.headline, article, listOf(article),
            ResearchSettings(mode = ResearchMode.CUSTOM, count = 3, seconds = 180, length = "Short", offline = true),
            samplePrompts[1], null, {}, {})
        assertFalse(report.report.isBlank())
        assertEquals("https://example.com/halifax-library", report.evidence.sources.single().url)
        assertEquals(setOf(1), report.usedSources)

        val withChat = engine.followUp(report, model, "How many seats does it have?") {}
        assertTrue(withChat.turns.single().answer.contains("80"))
        val local = ResearchStore(context)
        local.save(withChat)
        assertEquals(withChat.id, local.records().first().id)
        assertTrue(withChat.turns.single().answer.isNotBlank())
        local.clear()
        files.delete(model)
        Unit
    }
}
