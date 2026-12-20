package online.quickies.migration.quickies

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.google.android.gms.ads.nativead.MediaView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdView
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin

class NewsAdFactory(private val context: Context) : GoogleMobileAdsPlugin.NativeAdFactory {
    override fun createNativeAd(ad: NativeAd, options: MutableMap<String, Any>?): NativeAdView {
        val dark = options?.get("dark") == true
        val surface = Color.parseColor(if (dark) "#151515" else "#FFFFFF")
        val ink = Color.parseColor(if (dark) "#FAFAFA" else "#181818")
        val muted = Color.parseColor(if (dark) "#C7C7C7" else "#505050")
        val red = Color.rgb(184, 0, 0)
        fun dp(value: Int) = (value * context.resources.displayMetrics.density + .5f).toInt()
        fun surfaceShape(color: Int, radius: Int) = GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radius).toFloat()
        }
        fun text(value: String?, color: Int, size: Float, bold: Boolean = false) =
            TextView(context).apply {
                text = value
                setTextColor(color)
                textSize = size
                if (bold) typeface = Typeface.create("sans-serif", Typeface.BOLD)
                if (value.isNullOrBlank()) visibility = View.GONE
            }

        val native = NativeAdView(context).apply {
            background = surfaceShape(surface, 18)
            clipToOutline = true
        }
        val column = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
        val hero = FrameLayout(context)
        val media = MediaView(context)
        hero.addView(media, FrameLayout.LayoutParams(-1, -1))
        val attribution = text("Ad", Color.WHITE, 12f, true).apply {
            background = surfaceShape(Color.BLACK, 5)
            setPadding(dp(7), dp(3), dp(7), dp(3))
        }
        hero.addView(attribution, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.START).apply {
            setMargins(dp(10), dp(9), dp(10), 0)
        })
        column.addView(hero, LinearLayout.LayoutParams(-1, 0, 41f))

        val copy = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(12), dp(16), dp(14))
        }
        val headline = text(ad.headline, ink, 23f, true).apply {
            maxLines = 3
            ellipsize = TextUtils.TruncateAt.END
        }
        val advertiser = text(ad.advertiser, muted, 13f)
        val body = text(ad.body, ink, 16f).apply {
            maxLines = 3
            ellipsize = TextUtils.TruncateAt.END
        }
        val button = text(ad.callToAction, Color.WHITE, 14f, true).apply {
            setPadding(dp(16), dp(10), dp(16), dp(10))
            background = surfaceShape(red, 9)
        }
        copy.addView(advertiser, LinearLayout.LayoutParams(-1, -2))
        copy.addView(headline, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(5) })
        copy.addView(body, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        copy.addView(button, LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(12) })
        column.addView(copy, LinearLayout.LayoutParams(-1, 0, 59f))
        native.addView(column, FrameLayout.LayoutParams(-1, -1))
        native.mediaView = media
        ad.mediaContent?.let { media.setMediaContent(it) }
        native.headlineView = headline
        native.advertiserView = advertiser
        native.bodyView = body
        native.callToActionView = button
        // The SDK inserts and manages AdChoices.
        native.setNativeAd(ad)
        return native
    }
}
