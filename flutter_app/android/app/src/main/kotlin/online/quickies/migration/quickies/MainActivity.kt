package online.quickies.migration.quickies

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
