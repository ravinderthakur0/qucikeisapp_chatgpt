package com.example

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollToIndex
import androidx.test.espresso.Espresso.onView
import androidx.test.espresso.assertion.ViewAssertions.matches
import androidx.test.espresso.matcher.ViewMatchers.isDisplayed
import androidx.test.espresso.matcher.ViewMatchers.withText
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.example.data.rss.StoryCluster
import com.example.diagnostics.DiagnosticChannel
import com.example.diagnostics.Diagnostics
import com.example.model.Article
import com.example.model.UiState
import com.example.ui.components.rememberAdConsent
import com.example.ui.screens.NewsFeedScreen
import com.example.ui.theme.DarkReadingCardPalette
import com.example.ui.theme.LightReadingCardPalette
import com.example.ui.theme.QuickiesTheme
import com.google.android.gms.ads.nativead.NativeAdView
import kotlinx.coroutines.runBlocking
import org.hamcrest.Matchers.instanceOf
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class NativeFeedAdSmokeTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun googleDemoAdRendersWhenFilledAndSkipsTheSlotWhenUnavailable() {
        assertTrue("Use only Google's demo app and native ad unit", BuildConfig.GOOGLE_DEMO_ADS)
        val photo = File(compose.activity.cacheDir, "demo-feed-test-photo.png")
        val bitmap = Bitmap.createBitmap(320, 180, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.LTGRAY)
        photo.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()

        val stories = (1..4).map { index ->
            val id = "story-$index"
            StoryCluster(id, Article(id = id, headline = "Editorial story $index", publisher = "Test publisher",
                originalUrl = "https://example.com/$id", imageUrl = photo.toURI().toString()))
        }
        val dark = mutableStateOf(true)
        compose.setContent {
            QuickiesTheme {
                val adReady by rememberAdConsent(true)
                NewsFeedScreen(
                    clustersByCategoryState = UiState.Success(mapOf("Canada" to stories)),
                    topics = listOf("Canada"), selectedCategory = "Canada", localRegionName = null,
                    onChooseRegion = {}, darkCardTheme = dark.value, savedArticleIds = emptySet(),
                    offlineMode = false, adEnabled = adReady, adFrequency = 3, customPrompt = "",
                    masterPrompt = "", providers = emptyList(), hiddenArticles = emptySet(),
                    onSignal = { _, _ -> }, onSelectCategory = {}, onRefreshFeed = {},
                    onOpenRefreshEntry = {}, onNearEnd = {}, onToggleSave = {}, onOpenDetails = { _, _ -> },
                )
            }
        }
        val pager = compose.onNodeWithTag("news_vertical_pager")
        // Leave the first story settled while Google's ad loads. A result arriving after the
        // reader reaches the anchor must never insert a page in place of the visible card.
        fun adEvents() = runBlocking { Diagnostics.read(DiagnosticChannel.APP) }
        compose.waitUntil(timeoutMillis = 52_000) {
            val events = adEvents()
            events.contains("NativeFeedAds Ad loaded") ||
                events.lineSequence().count {
                    it.contains("NativeFeedAds Ad load failed") || it.contains("NativeFeedAds Request canceled")
                } >= 2
        }
        if (!adEvents().contains("NativeFeedAds Ad loaded")) {
            pager.performScrollToIndex(2)
            compose.onNodeWithText("Editorial story 3").assertIsDisplayed()
            pager.performScrollToIndex(3)
            compose.onNodeWithText("Editorial story 4").assertIsDisplayed()
            compose.onNodeWithTag("news_native_ad").assertDoesNotExist()
            return
        }
        pager.performScrollToIndex(2)
        compose.waitUntil(timeoutMillis = 5_000) {
            compose.onAllNodesWithTag("news_native_ad").fetchSemanticsNodes().isNotEmpty()
        }
        pager.performScrollToIndex(3)
        onView(withText("Advertisement")).check(matches(isDisplayed()))
        val card = onView(instanceOf(NativeAdView::class.java))
        card.check { view, error ->
            if (error != null) throw error
            val layout = (view as NativeAdView).getChildAt(0)
            assertEquals(DarkReadingCardPalette.surface.toArgb(), (layout.background as ColorDrawable).color)
            assertTrue(view.mediaView!!.height > 0)
        }
        compose.runOnIdle { dark.value = false }
        card.check { view, error ->
            if (error != null) throw error
            assertEquals(LightReadingCardPalette.surface.toArgb(),
                ((view as NativeAdView).getChildAt(0).background as ColorDrawable).color)
        }
        pager.performScrollToIndex(4)
        compose.onNodeWithText("Editorial story 4").assertIsDisplayed()
    }
}
