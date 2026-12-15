package com.example

import androidx.activity.ComponentActivity
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.espresso.Espresso.onView
import androidx.test.espresso.assertion.ViewAssertions.matches
import androidx.test.espresso.matcher.ViewMatchers.isDisplayed
import androidx.test.espresso.matcher.ViewMatchers.withText
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.example.ui.components.NativeAdvertisementCard
import com.example.ui.components.loadNativeFeedAd
import com.google.android.gms.ads.MobileAds
import com.google.android.gms.ads.nativead.NativeAd
import kotlinx.coroutines.suspendCancellableCoroutine
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.coroutines.resume

@RunWith(AndroidJUnit4::class)
class NativeFeedAdSmokeTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun googleDemoAdLoadsAndRendersInTheExistingCard() {
        assertTrue("Use only the debug manifest and Google demo ad unit", BuildConfig.DEBUG)
        val activity = compose.activity
        val ad = mutableStateOf<NativeAd?>(null)
        compose.setContent {
            LaunchedEffect(Unit) {
                suspendCancellableCoroutine { ready ->
                    MobileAds.initialize(activity) {
                        if (ready.isActive) ready.resume(Unit)
                    }
                }
                ad.value = loadNativeFeedAd(activity)
            }
            ad.value?.let { nativeAd ->
                DisposableEffect(nativeAd) { onDispose { nativeAd.destroy() } }
                NativeAdvertisementCard(nativeAd, dark = true)
            }
        }
        compose.waitUntil(timeoutMillis = 60_000) { ad.value != null }
        onView(withText("Advertisement")).check(matches(isDisplayed()))
        onView(withText(ad.value!!.headline)).check(matches(isDisplayed()))
    }
}
