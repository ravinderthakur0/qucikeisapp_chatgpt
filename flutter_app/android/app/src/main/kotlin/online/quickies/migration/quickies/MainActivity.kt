package online.quickies.migration.quickies

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        GoogleMobileAdsPlugin.registerNativeAdFactory(flutterEngine, "quickiesNews", NewsAdFactory(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "online.quickies/platform")
            .setMethodCallHandler { call, result ->
                if (call.method != "legacySnapshot") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val data = legacySnapshot()
                        runOnUiThread { result.success(data) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("legacy_read", error.javaClass.simpleName, null) }
                    }
                }.start()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "online.quickies/artwork")
            .setMethodCallHandler { call, result ->
                if (call.method != "compressWebp64") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val contain = call.argument<Boolean>("contain") ?: false
                if (bytes == null || bytes.isEmpty()) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                Thread {
                    val compressed = compressWebp64(bytes, contain)
                    runOnUiThread { result.success(compressed) }
                }.start()
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        GoogleMobileAdsPlugin.unregisterNativeAdFactory(flutterEngine, "quickiesNews")
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun compressWebp64(raw: ByteArray, contain: Boolean): ByteArray? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(raw, 0, raw.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            while (bounds.outWidth / sample > 192 && bounds.outHeight / sample > 192) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val decoded = BitmapFactory.decodeByteArray(raw, 0, raw.size, opts) ?: return null
            val target = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(target)
            canvas.drawColor(Color.TRANSPARENT)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val w = decoded.width
            val h = decoded.height
            if (contain) {
                val scale = min(64f / w, 64f / h)
                val dw = (w * scale).roundToInt()
                val dh = (h * scale).roundToInt()
                val left = (64 - dw) / 2
                val top = (64 - dh) / 2
                canvas.drawBitmap(decoded, null, Rect(left, top, left + dw, top + dh), paint)
            } else {
                val scale = max(64f / w, 64f / h)
                val sw = (64f / scale).roundToInt().coerceIn(1, w)
                val sh = (64f / scale).roundToInt().coerceIn(1, h)
                val sx = (w - sw) / 2
                val sy = (h - sh) / 2
                canvas.drawBitmap(decoded, Rect(sx, sy, sx + sw, sy + sh), Rect(0, 0, 64, 64), paint)
            }
            if (decoded !== target) decoded.recycle()
            @Suppress("DEPRECATION")
            val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Bitmap.CompressFormat.WEBP_LOSSY
            } else {
                Bitmap.CompressFormat.WEBP
            }
            val out = ByteArrayOutputStream()
            for (quality in intArrayOf(80, 65, 50)) {
                out.reset()
                target.compress(format, quality, out)
                if (out.size() <= 5120 || quality == 50) break
            }
            target.recycle()
            out.toByteArray()
        } catch (_: Throwable) {
            null
        }
    }

    private fun legacySnapshot(): Map<String, Any?>? {
        val reader = getSharedPreferences("quickies_beta", Context.MODE_PRIVATE)
        val daily = getSharedPreferences("quickies_daily", Context.MODE_PRIVATE)
        val file = getDatabasePath("quickies_offline_cache.db")
        if (reader.all.isEmpty() && daily.all.isEmpty() && !file.isFile) return null
        val readerKeys = setOf(
            "local_region", "additional_news_regions", "feed_category_order", "feed_category_hidden",
            "custom_ai_prompt", "dark_reading", "manual_radio_stations", "recent_radio_stations",
            "manual_radio_favorites", "reading_history", "reader_interests", "reactions"
        )
        val preferences = reader.all.filterKeys { it in readerKeys }.mapValues { (_, value) ->
            if (value is Set<*>) value.filterIsInstance<String>() else value
        }
        val dailyPreferences = daily.all.filterKeys { it.startsWith("section_") || it == "automatic_weather" }
        val rows = if (file.isFile) {
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                mapOf(
                    "bookmarks" to readRows(db, "local_saved_articles"),
                    "stations" to readRows(db, "local_favorite_stations"),
                    "articles" to readRows(db, "cached_articles"),
                )
            }
        } else emptyMap()
        return rows + mapOf(
            "preferences" to preferences,
            "daily" to dailyPreferences,
            "audioPositions" to getSharedPreferences("quickies_audio_positions", Context.MODE_PRIVATE).all,
            "spokenFavorites" to getSharedPreferences("quickies_audio_favorites", Context.MODE_PRIVATE).all,
        )
    }

    private fun readRows(db: SQLiteDatabase, table: String): List<Map<String, Any?>> =
        db.query(table, null, null, null, null, null, null, "4000").use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(cursor.columnNames.mapIndexed { column, key ->
                        val value = when (cursor.getType(column)) {
                            Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(column)
                            Cursor.FIELD_TYPE_FLOAT -> cursor.getDouble(column)
                            Cursor.FIELD_TYPE_STRING -> cursor.getString(column)
                            else -> null
                        }
                        key to value
                    }.toMap())
                }
            }
        }
}
