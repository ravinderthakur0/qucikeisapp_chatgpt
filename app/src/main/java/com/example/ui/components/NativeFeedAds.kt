package com.example.ui.components

import android.app.Activity
import android.content.Context
import android.graphics.Typeface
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
import com.example.ui.theme.DarkReadingCardPalette
import com.example.ui.theme.LightReadingCardPalette
import com.google.android.gms.ads.AdListener
import com.google.android.gms.ads.AdLoader
import com.google.android.gms.ads.AdRequest
import com.google.android.gms.ads.MobileAds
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

@Composable
fun rememberAdConsent(enabled: Boolean): State<Boolean> {
    val activity = LocalContext.current as? Activity
    val allowed = remember(activity, enabled) { mutableStateOf(false) }
    LaunchedEffect(activity, enabled) {
        if (activity == null || !enabled || !BuildConfig.DEBUG) return@LaunchedEffect
        val info = UserMessagingPlatform.getConsentInformation(activity)
        info.requestConsentInfoUpdate(
            activity, ConsentRequestParameters.Builder().build(),
            {
                UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) {
                    if (info.canRequestAds()) MobileAds.initialize(activity) { allowed.value = true }
                }
            },
            { if (info.canRequestAds()) MobileAds.initialize(activity) { allowed.value = true } }
        )
    }
    return allowed
}

fun showAdPrivacyOptions(activity: Activity) {
    val info = UserMessagingPlatform.getConsentInformation(activity)
    if (info.privacyOptionsRequirementStatus ==
        com.google.android.ump.ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
        UserMessagingPlatform.showPrivacyOptionsForm(activity) {}
    }
}

suspend fun loadTestNativeAd(context: Context): NativeAd? = suspendCancellableCoroutine { continuation ->
    if (!BuildConfig.DEBUG) {
        continuation.resume(null)
        return@suspendCancellableCoroutine
    }
    AdLoader.Builder(context, "ca-app-pub-3940256099942544/2247696110")
        .forNativeAd { ad ->
            if (!continuation.isActive || ad.mediaContent == null || ad.mediaContent?.hasVideoContent() == true || ad.headline.isNullOrBlank()) {
                ad.destroy()
                if (continuation.isActive) continuation.resume(null)
            } else {
                continuation.resume(ad) { _, value, _ -> value.destroy() }
            }
        }
        .withNativeAdOptions(NativeAdOptions.Builder()
            .setVideoOptions(VideoOptions.Builder().setStartMuted(true).build())
            .build())
        .withAdListener(object : AdListener() {
            override fun onAdFailedToLoad(error: com.google.android.gms.ads.LoadAdError) {
                if (continuation.isActive) continuation.resume(null)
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
        update = { view ->
            (view.headlineView as TextView).text = ad.headline
            (view.bodyView as TextView).apply { text = ad.body; visibility = if (ad.body.isNullOrBlank()) View.GONE else View.VISIBLE }
            (view.advertiserView as TextView).apply { text = ad.advertiser; visibility = if (ad.advertiser.isNullOrBlank()) View.GONE else View.VISIBLE }
            (view.callToActionView as Button).apply { text = ad.callToAction; visibility = if (ad.callToAction.isNullOrBlank()) View.GONE else View.VISIBLE }
            ad.mediaContent?.let { view.mediaView?.setMediaContent(it) }
            view.setNativeAd(ad)
        }
    )
}
