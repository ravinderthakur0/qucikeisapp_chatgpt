package com.example.ui.components

import android.app.Activity
import android.content.Context
import android.graphics.Typeface
import android.os.SystemClock
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import com.example.BuildConfig
import com.example.data.rss.StoryCluster
import com.example.diagnostics.DiagnosticChannel
import com.example.diagnostics.Diagnostics
import com.example.ui.theme.DarkReadingCardPalette
import com.example.ui.theme.LightReadingCardPalette
import com.google.android.gms.ads.AdListener
import com.google.android.gms.ads.AdLoader
import com.google.android.gms.ads.AdRequest
import com.google.android.gms.ads.MobileAds
import com.google.android.gms.ads.initialization.AdapterStatus
import com.google.android.gms.ads.nativead.AdChoicesView
import com.google.android.gms.ads.nativead.MediaView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdOptions
import com.google.android.gms.ads.nativead.NativeAdView
import com.google.android.gms.ads.VideoOptions
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

sealed interface NewsFeedItem {
    val key: String

    data object Daily : NewsFeedItem { override val key = "quickies_daily" }

    data class Editorial(val story: StoryCluster) : NewsFeedItem {
        override val key = story.clusterId
    }

    data class Sponsored(val afterStory: String, val article: com.example.model.Article) : NewsFeedItem {
        override val key = "sponsored_$afterStory"
    }

    data class Advertisement(val afterStory: String, val ad: NativeAd) : NewsFeedItem {
        override val key = "advertisement_$afterStory"
    }
}

internal fun adInsertionAnchors(storyKeys: List<String>, frequency: Int): List<String> =
    storyKeys.filterIndexed { index, _ -> (index + 1) % frequency.coerceIn(3, 30) == 0 && index + 1 < storyKeys.size }

private fun adEvent(message: String, requestId: String = "-") {
    Diagnostics.event(DiagnosticChannel.APP, "NativeFeedAds", message, requestId)
}

@Composable
fun rememberAdConsent(enabled: Boolean): State<Boolean> {
    val activity = LocalContext.current as? Activity
    val allowed = remember(activity, enabled) { mutableStateOf(false) }
    LaunchedEffect(activity, enabled) {
        if (activity == null || !enabled) {
            adEvent("Ads skipped enabled=$enabled hasActivity=${activity != null}")
            return@LaunchedEffect
        }
        if (BuildConfig.GOOGLE_DEMO_ADS) {
            adEvent("SDK initialization started with Google's demo configuration")
            MobileAds.initialize(activity) { status ->
                adEvent("Demo SDK initialized adapters=${status.adapterStatusMap.size}")
                allowed.value = true
            }
            return@LaunchedEffect
        }
        val info = UserMessagingPlatform.getConsentInformation(activity)
        var initializing = false
        fun initializeIfAllowed(stage: String) {
            val canRequest = info.canRequestAds()
            adEvent("Consent stage=$stage status=${info.consentStatus} canRequest=$canRequest privacyOptions=${info.privacyOptionsRequirementStatus}")
            if (!canRequest || initializing) return
            initializing = true
            adEvent("SDK initialization started")
            MobileAds.initialize(activity) { status ->
                val adapters = status.adapterStatusMap.values
                adEvent("SDK initialized ready=${adapters.count { it.initializationState == AdapterStatus.State.READY }} total=${adapters.size}")
                allowed.value = info.canRequestAds()
            }
        }
        adEvent("Consent update requested")
        info.requestConsentInfoUpdate(
            activity, ConsentRequestParameters.Builder().build(),
            {
                adEvent("Consent update succeeded")
                UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) { error ->
                    if (error != null) adEvent("Consent form failed code=${error.errorCode}")
                    initializeIfAllowed("form_finished")
                }
            },
            { error ->
                adEvent("Consent update failed code=${error.errorCode}")
                initializeIfAllowed("update_failed")
            }
        )
    }
    return allowed
}

fun showAdPrivacyOptions(activity: Activity) {
    val info = UserMessagingPlatform.getConsentInformation(activity)
    if (info.privacyOptionsRequirementStatus ==
        com.google.android.ump.ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
        UserMessagingPlatform.showPrivacyOptionsForm(activity) { error ->
            if (error != null) adEvent("Privacy options failed code=${error.errorCode}")
            else adEvent("Privacy options completed canRequest=${info.canRequestAds()}")
        }
    }
}

suspend fun loadNativeFeedAd(context: Context): NativeAd? = suspendCancellableCoroutine { continuation ->
    val adUnit = if (BuildConfig.GOOGLE_DEMO_ADS) "ca-app-pub-3940256099942544/2247696110"
        else "ca-app-pub-7539401624128726/4267008795"
    val requestId = Diagnostics.id()
    val started = SystemClock.elapsedRealtime()
    continuation.invokeOnCancellation { adEvent("Request canceled", requestId) }
    adEvent("Request started test=${BuildConfig.GOOGLE_DEMO_ADS}", requestId)
    AdLoader.Builder(context, adUnit)
        .forNativeAd { ad ->
            val rejected = when {
                !continuation.isActive -> "canceled"
                ad.mediaContent == null -> "missing_media"
                ad.headline.isNullOrBlank() -> "missing_headline"
                else -> null
            }
            if (rejected != null) {
                adEvent("Loaded creative discarded reason=$rejected", requestId)
                ad.destroy()
                if (continuation.isActive) continuation.resume(null)
            } else {
                adEvent("Ad loaded elapsedMs=${SystemClock.elapsedRealtime() - started} adapter=${ad.responseInfo?.mediationAdapterClassName}", requestId)
                continuation.resume(ad) { _, value, _ -> value.destroy() }
            }
        }
        .withNativeAdOptions(NativeAdOptions.Builder()
            .setVideoOptions(VideoOptions.Builder().setStartMuted(true).build())
            .build())
        .withAdListener(object : AdListener() {
            override fun onAdFailedToLoad(error: com.google.android.gms.ads.LoadAdError) {
                val adapterErrors = error.responseInfo?.adapterResponses.orEmpty().take(3)
                    .mapNotNull { it.adError }
                    .joinToString(" | ") { "${it.domain}/${it.code}: ${it.message.take(180)}" }
                adEvent("Ad load failed code=${error.code} domain=${error.domain} elapsedMs=${SystemClock.elapsedRealtime() - started} message=${error.message.take(240)} adapterErrors=$adapterErrors", requestId)
                if (continuation.isActive) continuation.resume(null)
            }

            override fun onAdImpression() {
                adEvent("Impression recorded", requestId)
            }
        })
        .build().loadAd(AdRequest.Builder().build())
}

@Composable
fun NativeAdvertisementCard(ad: NativeAd, dark: Boolean, modifier: Modifier = Modifier) {
    val palette = if (dark) DarkReadingCardPalette else LightReadingCardPalette
    AndroidView(
        modifier = modifier.fillMaxSize(),
        factory = { context ->
            val density = context.resources.displayMetrics.density
            fun dp(amount: Int) = (amount * density).toInt()
            val view = NativeAdView(context)
            val layout = LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setBackgroundColor(palette.surface.toArgb())
            }
            val hero = FrameLayout(context)
            val media = MediaView(context)
            hero.addView(media, FrameLayout.LayoutParams(-1, -1))
            view.mediaView = media
            val attribution = TextView(context).apply {
                text = "Advertisement"
                setTextColor(android.graphics.Color.WHITE)
                setBackgroundColor(android.graphics.Color.BLACK)
                setPadding(dp(8), dp(4), dp(8), dp(4))
            }
            hero.addView(attribution, FrameLayout.LayoutParams(-2, -2, android.view.Gravity.TOP or android.view.Gravity.START))
            val choices = AdChoicesView(context)
            hero.addView(choices, FrameLayout.LayoutParams(-2, -2, android.view.Gravity.TOP or android.view.Gravity.END))
            view.adChoicesView = choices
            layout.addView(hero, LinearLayout.LayoutParams(-1, 0, .41f))
            val textPanel = LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(16), dp(12), dp(16), dp(8))
            }
            fun asset(size: Float) = TextView(context).apply {
                textSize = size
                setTextColor(palette.headline.toArgb())
                setPadding(0, 0, 0, dp(8))
            }
            val headline = asset(22f).apply { setTypeface(null, Typeface.BOLD); maxLines = 2 }
            val body = asset(15f).apply { maxLines = 3 }
            val advertiser = asset(13f).apply { setTextColor(palette.meta.toArgb()); maxLines = 1 }
            textPanel.addView(headline)
            textPanel.addView(body)
            textPanel.addView(advertiser)
            layout.addView(textPanel, LinearLayout.LayoutParams(-1, 0, .59f))
            val cta = Button(context).apply { minHeight = dp(48); isAllCaps = false }
            layout.addView(cta, LinearLayout.LayoutParams(-1, -2))
            view.headlineView = headline
            view.bodyView = body
            view.advertiserView = advertiser
            view.callToActionView = cta
            view.addView(layout, FrameLayout.LayoutParams(-1, -1))
            view
        },
        onRelease = NativeAdView::destroy,
        update = { view ->
            view.getChildAt(0).setBackgroundColor(palette.surface.toArgb())
            (view.headlineView as TextView).setTextColor(palette.headline.toArgb())
            (view.bodyView as TextView).setTextColor(palette.body.toArgb())
            (view.advertiserView as TextView).setTextColor(palette.meta.toArgb())
            if (view.tag === ad) return@AndroidView
            (view.headlineView as TextView).text = ad.headline
            (view.bodyView as TextView).apply { text = ad.body; visibility = if (ad.body.isNullOrBlank()) View.GONE else View.VISIBLE }
            (view.advertiserView as TextView).apply { text = ad.advertiser; visibility = if (ad.advertiser.isNullOrBlank()) View.GONE else View.VISIBLE }
            (view.callToActionView as Button).apply { text = ad.callToAction; visibility = if (ad.callToAction.isNullOrBlank()) View.GONE else View.VISIBLE }
            ad.mediaContent?.let { view.mediaView?.setMediaContent(it) }
            view.setNativeAd(ad)
            view.tag = ad
            adEvent("Native ad card bound media=${ad.mediaContent != null} cta=${!ad.callToAction.isNullOrBlank()}")
        }
    )
}
