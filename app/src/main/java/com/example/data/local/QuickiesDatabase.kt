package com.example.data.local

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.Index
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import com.example.data.rss.articleIdentity
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import com.example.data.rss.cleanArticleText
import com.example.model.Article
import com.example.model.RadioStation
import com.example.model.SavedArticle
import kotlinx.coroutines.flow.Flow

@Entity(tableName = "cached_articles", indices = [Index("publishedAtMs")])
data class CachedArticleEntity(
    @PrimaryKey val id: String,
    val headline: String,
    val summary: String,
    val category: String,
    val publisher: String,
    val author: String?,
    val creditText: String?,
    val originalUrl: String,
    val canonicalHash: String,
    val imageUrl: String?,
    val showImage: Boolean,
    val feedId: String?,
    val sponsored: Boolean,
    val publishedAtIso: String,
    val publishedAtMs: Long
)

@Entity(tableName = "local_saved_articles")
data class LocalSavedArticleEntity(
    @PrimaryKey val articleId: String,
    val headline: String,
    val summary: String,
    val category: String,
    val publisher: String,
    val author: String?,
    val creditText: String?,
    val originalUrl: String,
    val imageUrl: String?,
    val showImage: Boolean,
    val publishedAtIso: String,
    val publishedAtMs: Long,
    val savedAtMs: Long
)

@Entity(tableName = "local_favorite_stations")
data class LocalFavoriteStationEntity(
    @PrimaryKey val stationUuid: String,
    val name: String,
    val streamUrl: String,
    val country: String,
    val state: String,
    val tags: String,
    val favicon: String,
    val codec: String,
    val bitrate: Int,
    val savedAtMs: Long
)

data class CachedArticleKey(val id: String, val category: String, val feedId: String?, val publishedAtMs: Long)

@Dao
interface QuickiesCacheDao {
    @Query("SELECT * FROM cached_articles ORDER BY publishedAtMs DESC")
    fun observeCachedArticles(): Flow<List<CachedArticleEntity>>

    @Query("SELECT * FROM cached_articles ORDER BY publishedAtMs DESC")
    suspend fun getCachedArticlesOnce(): List<CachedArticleEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertCachedArticles(items: List<CachedArticleEntity>)

    @Query("DELETE FROM cached_articles WHERE publishedAtMs < :cutoff")
    suspend fun expireArticles(cutoff: Long)

    @Query("SELECT id, category, feedId, publishedAtMs FROM cached_articles ORDER BY publishedAtMs DESC, id")
    suspend fun cachedArticleKeys(): List<CachedArticleKey>

    @Query("DELETE FROM cached_articles WHERE id IN (:ids)")
    suspend fun deleteCachedArticles(ids: List<String>)

    @Query("DELETE FROM cached_articles")
    suspend fun clearCachedArticles()

    @Query("SELECT * FROM local_saved_articles ORDER BY savedAtMs DESC")
    fun observeSavedArticles(): Flow<List<LocalSavedArticleEntity>>

    @Query("SELECT articleId FROM local_saved_articles")
    suspend fun savedIds(): List<String>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertSavedArticles(items: List<LocalSavedArticleEntity>)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertSavedArticle(item: LocalSavedArticleEntity)

    @Query("SELECT EXISTS(SELECT 1 FROM local_saved_articles WHERE articleId = :articleId)")
    suspend fun isSaved(articleId: String): Boolean

    @Query("DELETE FROM local_saved_articles WHERE articleId = :articleId")
    suspend fun deleteSavedArticle(articleId: String)

    @Query("SELECT * FROM local_favorite_stations ORDER BY savedAtMs DESC")
    fun observeFavoriteStations(): Flow<List<LocalFavoriteStationEntity>>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertFavoriteStations(items: List<LocalFavoriteStationEntity>)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertFavoriteStation(item: LocalFavoriteStationEntity)

    @Query("DELETE FROM local_favorite_stations WHERE stationUuid = :stationUuid")
    suspend fun deleteFavoriteStation(stationUuid: String)
}

@Database(
    entities = [
        CachedArticleEntity::class,
        LocalSavedArticleEntity::class,
        LocalFavoriteStationEntity::class
    ],
    version = 2,
    exportSchema = false
)
abstract class QuickiesDatabase : RoomDatabase() {
    abstract fun cacheDao(): QuickiesCacheDao

    companion object {
        @Volatile
        private var instance: QuickiesDatabase? = null

        internal val migrate1To2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                for ((table, key) in listOf("cached_articles" to "id", "local_saved_articles" to "articleId")) {
                    val rows = db.query("SELECT $key, originalUrl FROM $table").use { cursor ->
                        buildList {
                            while (cursor.moveToNext()) add(cursor.getString(0) to cursor.getString(1))
                        }
                    }
                    for ((oldId, url) in rows) {
                        val id = articleIdentity(url, oldId)
                        if (id == oldId) continue
                        val existing = db.query("SELECT 1 FROM $table WHERE $key = ?", arrayOf(id)).use { it.moveToFirst() }
                        if (existing) {
                            db.execSQL("DELETE FROM $table WHERE $key = ?", arrayOf(oldId))
                        } else {
                            db.execSQL("UPDATE $table SET $key = ? WHERE $key = ?", arrayOf(id, oldId))
                        }
                    }
                }
                db.execSQL("UPDATE cached_articles SET canonicalHash = id")
                db.execSQL("CREATE INDEX IF NOT EXISTS index_cached_articles_publishedAtMs ON cached_articles (publishedAtMs)")
            }
        }

        fun getInstance(context: Context): QuickiesDatabase {
            return instance ?: synchronized(this) {
                instance ?: Room.databaseBuilder(
                    context.applicationContext,
                    QuickiesDatabase::class.java,
                    "quickies_offline_cache.db"
                ).addMigrations(migrate1To2).build().also { instance = it }
            }
        }
    }
}

fun CachedArticleEntity.toArticle(): Article = Article(
    id = id,
    headline = cleanArticleText(headline),
    summary = cleanArticleText(summary),
    category = category,
    publisher = cleanArticleText(publisher),
    author = cleanArticleText(author).ifBlank { null },
    creditText = cleanArticleText(creditText).ifBlank { null },
    originalUrl = originalUrl,
    canonicalHash = canonicalHash,
    imageUrl = imageUrl,
    showImage = showImage,
    feedId = feedId,
    status = "published",
    sponsored = sponsored,
    publishedAtIso = publishedAtIso,
    publishedAtMs = publishedAtMs
)

fun Article.toCachedEntity(): CachedArticleEntity = CachedArticleEntity(
    id = id,
    headline = headline,
    summary = summary,
    category = category,
    publisher = publisher,
    author = author,
    creditText = creditText,
    originalUrl = originalUrl,
    canonicalHash = canonicalHash,
    imageUrl = imageUrl,
    showImage = showImage,
    feedId = feedId,
    sponsored = sponsored,
    publishedAtIso = publishedAtIso,
    publishedAtMs = publishedAtMs
)

fun LocalFavoriteStationEntity.toRadioStation(): RadioStation = RadioStation(
    stationUuid = stationUuid,
    name = name,
    streamUrl = streamUrl,
    country = country,
    state = state,
    tags = tags,
    favicon = favicon,
    codec = codec,
    bitrate = bitrate
)

fun LocalSavedArticleEntity.toSavedArticle(): SavedArticle = SavedArticle(
    id = articleId,
    userId = "guest",
    articleId = articleId,
    headline = cleanArticleText(headline),
    summary = cleanArticleText(summary),
    category = category,
    publisher = cleanArticleText(publisher),
    author = cleanArticleText(author).ifBlank { null },
    creditText = cleanArticleText(creditText).ifBlank { null },
    originalUrl = originalUrl,
    imageUrl = imageUrl,
    showImage = showImage,
    publishedAtIso = publishedAtIso,
    publishedAtMs = publishedAtMs
)
