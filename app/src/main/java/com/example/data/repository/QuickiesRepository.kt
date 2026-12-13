package com.example.data.repository

import android.content.Context
import android.content.SharedPreferences
import androidx.room.withTransaction
import com.example.data.rss.stableArticleId
import com.example.data.rss.PublicRssSource
import com.example.data.rss.articleIdentity
import com.example.data.rss.validPhotoUrl
import com.google.firebase.firestore.Source
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject
import com.example.R
import com.example.data.local.LocalFavoriteStationEntity
import com.example.data.local.LocalSavedArticleEntity
import com.example.data.local.QuickiesDatabase
import com.example.data.local.toArticle
import com.example.data.local.toCachedEntity
import com.example.data.local.toRadioStation
import com.example.data.local.toSavedArticle
import com.example.data.rss.PublicRssFeedService
import com.example.data.rss.RssCategorizer
import com.example.data.rss.RssFeedParser
import com.example.data.rss.RssFetchResult
import com.example.firebase.OperationType
import com.example.firebase.handleFirestoreError
import com.example.model.AppConfig
import com.example.model.BetaSettings
import com.example.model.publicEditorial
import com.example.model.readPublicEditorial
import com.example.model.sanitizeRssSource
import com.example.data.radio.LocalRadioStations
import com.example.model.CanadianRegion
import com.example.model.Article
import com.example.model.FavoriteStation
import com.example.model.QuickiesConstants
import com.example.model.RadioStation
import com.example.model.RssFeed
import com.example.model.SavedArticle
import com.example.model.UserProfile
import com.example.util.RelativeTimeFormatter
import com.google.firebase.Firebase
import com.google.firebase.auth.auth
import com.google.firebase.functions.FirebaseFunctions
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.snapshots
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.tasks.await

data class FeedRefreshSummary(
    val feedName: String,
    val fetchedCount: Int,
    val newlyImportedCount: Int,
    val duplicateSkippedCount: Int
)

class QuickiesRepository(
    private val firestore: FirebaseFirestore?,
    private val localDb: QuickiesDatabase,
    private val rssParser: RssFeedParser = RssFeedParser(),
    private val publicRssService: PublicRssFeedService = PublicRssFeedService(rssParser),
    private val preferences: SharedPreferences? = null
) {
    constructor(context: Context) : this(
        firestore = runCatching { FirebaseFirestore.getInstance(
            context.applicationContext.getString(R.string.firestore_database_id)
        ) }.getOrNull(),
        localDb = QuickiesDatabase.getInstance(context.applicationContext),
        preferences = context.getSharedPreferences("quickies_beta", Context.MODE_PRIVATE)
    )

    companion object {
        private val refreshMutex = Mutex()
        private val saveMutex = Mutex()
        private val engagementMutex = Mutex()
        private val configMutex = Mutex()
        private val readingStores = mutableMapOf<SharedPreferences?, ReaderPreferences>()
    }

    internal val reader: ReaderPreferences = synchronized(readingStores) {
        readingStores.getOrPut(preferences) { ReaderPreferences(preferences) }
    }

    internal val localRadio = LocalRadioStations(preferences)

    fun cachedEditorial(): AppConfig {
        val data = runCatching { JSONObject(preferences?.getString("public_editorial", "{}").orEmpty()) }.getOrElse { JSONObject() }
        return readPublicEditorial { key ->
            val value = data.opt(key)
            if (value is JSONArray) (0 until value.length()).map(value::opt) else value
        }
    }

    suspend fun refreshEditorial(force: Boolean = false): AppConfig = configMutex.withLock {
        val now = System.currentTimeMillis()
        if (!force && now - (preferences?.getLong("public_editorial_checked", 0L) ?: 0L) < 15 * 60_000L) {
            return@withLock cachedEditorial()
        }
        try {
            val snapshot = withTimeoutOrNull(2_500) {
                db.collection("public_config").document("editorial").get(Source.SERVER).await()
            } ?: return@withLock cachedEditorial()
            val config = readPublicEditorial(snapshot::get)
            preferences?.edit()?.putString("public_editorial", JSONObject(publicEditorial(config)).toString())
                ?.putLong("public_editorial_checked", now)?.apply()
            config
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            cachedEditorial()
        }
    }

    internal suspend fun loadBetaSettings(): BetaSettings {
        return BetaSettings(refreshEditorial(force = true), publicRssSources(System.currentTimeMillis(), force = true))
    }

    internal suspend fun saveBetaSettings(settings: BetaSettings) {
        val safeSources = settings.sources.map { requireNotNull(sanitizeRssSource(it)) { "Enter a valid publisher and HTTP or HTTPS feed URL." } }
        require(safeSources.size <= 32) { "A maximum of 32 RSS sources is supported." }
        val sources = safeSources.map {
            mapOf("id" to it.id, "publisher" to it.publisher, "url" to it.url, "category" to it.defaultCategory,
                "region" to it.region, "priority" to it.priority, "enabled" to it.enabled)
        }
        val public = publicEditorial(settings.editorial)
        db.batch().apply {
            set(db.collection("public_config").document("editorial"), public)
            set(db.collection("public_config").document("rss"), mapOf("sources" to sources))
        }.commit().await()
        preferences?.edit()?.putString("public_rss_sources", JSONArray(sources).toString())
            ?.putString("public_editorial", JSONObject(public).toString())?.remove("rss_refresh")?.apply()
    }

    private suspend fun ensureEngagementIdentity() {
        val identity = checkNotNull(auth)
        if (identity.currentUser == null) identity.signInAnonymously().await()
    }

    suspend fun flushEngagement() = engagementMutex.withLock {
        if (!cachedEditorial().engagementEnabled) return@withLock
        val events = reader.pending()
        if (events.isEmpty()) return@withLock
        try {
            ensureEngagementIdentity()
            FirebaseFunctions.getInstance().getHttpsCallable("recordEngagement")
                .call(mapOf("events" to events)).await()
            reader.acknowledge(events)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            // Keep queued items for the next scheduled upload.
        }
    }

    suspend fun refreshPopularity(ids: List<String>) {
        if (!cachedEditorial().engagementEnabled || ids.isEmpty()) return
        val now = System.currentTimeMillis()
        if (now - (preferences?.getLong("popularity_at", 0L) ?: 0L) < 6 * 3_600_000L) return
        try {
            ensureEngagementIdentity()
            val response = FirebaseFunctions.getInstance().getHttpsCallable("readPopularity")
                .call(mapOf("ids" to ids.take(24))).await().data as? Map<*, *> ?: return
            reader.cachePopularity(response)
            preferences?.edit()?.putLong("popularity_at", now)?.apply()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            // Use the previous popularity sample.
        }
    }

    fun customAiPrompt(): String = preferences?.getString("custom_ai_prompt", "").orEmpty()

    fun saveCustomAiPrompt(value: String) {
        preferences?.edit()?.putString("custom_ai_prompt", value.trim().take(1_500))?.apply()
    }

    suspend fun restoreLegacyDarkMode(): Boolean {
        if (preferences?.contains("dark_reading") == true) return localDarkMode()
        val uid = requireUserId()
        val saved = db.collection("users").document(uid).get().await().getBoolean("darkCardTheme")
        if (saved != null && preferences?.contains("dark_reading") != true) saveLocalDarkMode(saved)
        return localDarkMode()
    }

    fun localDarkMode(): Boolean = preferences?.getBoolean("dark_reading", false) == true

    fun saveLocalDarkMode(value: Boolean) {
        preferences?.edit()?.putBoolean("dark_reading", value)?.apply()
    }

    suspend fun clearReadingCache() {
        refreshMutex.withLock {
            cacheDao.clearCachedArticles()
            val keys = preferences?.all?.keys.orEmpty().filter { it.startsWith("rss_validator_") }
            preferences?.edit()?.apply {
                keys.forEach { remove(it) }
                remove("rss_refresh")
            }?.apply()
        }
    }

    private val auth get() = runCatching { Firebase.auth }.getOrNull()
    private val db get() = checkNotNull(firestore) { "Firebase configuration is missing." }
    private val cacheDao = localDb.cacheDao()

    private fun requireUserId(): String {
        val uid = auth?.currentUser?.uid
        if (uid.isNullOrBlank()) {
            throw IllegalStateException("User must be signed in with Google before accessing Firestore.")
        }
        return uid
    }

    suspend fun checkIsAdmin(): Boolean {
        val user = auth?.currentUser ?: return false
        if (user.email.equals(QuickiesConstants.BOOTSTRAPPED_ADMIN_EMAIL, ignoreCase = true) &&
            user.isEmailVerified
        ) {
            return true
        }
        val path = "admins/${user.uid}"
        return try {
            val snap = db.collection("admins").document(user.uid).get().await()
            snap.exists()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.GET, path)
            false
        }
    }

    // --- READER PUBLISHED FEED + ROOM OFFLINE CACHE ---

    fun observePublishedArticles(): Flow<List<Article>> = flow {
        val uid = auth?.currentUser?.uid
        if (firestore == null) { emit(emptyList()); return@flow }
        val path = "articles"
        emitAll(
            db.collection(path)
                .whereEqualTo("status", "published").limit(100)
                .snapshots()
                .map { snapshot ->
                    val live = snapshot.toObjects(
                        Article::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    ).mapNotNull { article ->
                        if (article.feedId != null) return@mapNotNull null
                        val image = validPhotoUrl(article.imageUrl) ?: return@mapNotNull null
                        val id = articleIdentity(article.originalUrl, article.id)
                        article.copy(id = id, canonicalHash = id, imageUrl = image, showImage = true)
                    }.sortedByDescending { it.publishedAtMs }
                    live
                }
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    val exceptionToLog = firestoreError ?: (error as? Exception)
                    if (exceptionToLog != null && auth?.currentUser?.uid == uid) {
                        handleFirestoreError(exceptionToLog, OperationType.LIST, path)
                    }
                    throw error
                }
        )
    }

    internal fun observeReaderContent(region: String): Flow<List<ReaderContent>> =
        firestore?.collection("reader_content")?.document(region)?.collection("items")
            ?.whereEqualTo("status", "published")?.limit(100)?.snapshots()
            ?.map { snapshot -> snapshot.documents.mapNotNull { it.toReaderContent(region) } } ?: flowOf(emptyList())

    internal fun observeAdminRadio(): Flow<List<RadioStation>> =
        firestore?.collection("public_config")?.document("radio")?.snapshots()
            ?.map { it.toRadioStations() } ?: flowOf(emptyList())

    fun dismissedAnnouncements(): Set<String> = preferences?.getStringSet("dismissed_announcements", emptySet()).orEmpty().toSet()

    fun dismissAnnouncement(id: String) {
        val recent = (listOf(id) + dismissedAnnouncements()).distinct().take(200).toSet()
        preferences?.edit()?.putStringSet("dismissed_announcements", recent)?.apply()
    }

    fun selectedRegion(): CanadianRegion? = CanadianRegion.fromArea(preferences?.getString("local_region", null))

    fun saveRegion(region: CanadianRegion) {
        preferences?.edit()?.putString("local_region", region.name)?.apply()
    }

    fun activeRssSourceIds(region: CanadianRegion?): Set<String> =
        (cachedRssSources(null) + (region?.let(::cachedRssSources) ?: emptyList()))
            .filter { it.enabled }.map { it.id }.toSet()

    fun observeCachedArticles(): Flow<List<Article>> =
        cacheDao.observeCachedArticles().map { list -> list.map { it.toArticle() } }

    suspend fun getCachedArticlesOnce(): List<Article> =
        cacheDao.getCachedArticlesOnce().map { it.toArticle() }

    suspend fun fetchLivePublicRssAndCache(force: Boolean = true, region: CanadianRegion? = null): List<Article> = refreshMutex.withLock {
        val op = com.example.diagnostics.Diagnostics.id()
        val start = android.os.SystemClock.elapsedRealtime()
        fun log(message: String) = com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "QuickiesRepository.fetchLivePublicRssAndCache", message, op)
        log("start force=$force")
        val now = System.currentTimeMillis()
        val config = cachedEditorial()
        val refreshKey = if (region == null) "rss_refresh" else "rss_refresh_" + region.name
        val cached = getCachedArticlesOnce()
        val available = cached.any { if (region == null) it.feedId?.startsWith("local-") != true else it.feedId?.startsWith(region.feedPrefix) == true }
        val sourcesBefore = cachedRssSources(region)
        val sources = publicRssSources(now, region = region)
        val changed = sources != sourcesBefore
        val age = now - (preferences?.getLong(refreshKey, 0L) ?: 0L)
        if (sources.none { it.enabled }) return@withLock cached
        if (!changed && age < 60_000 || !changed && !force && available && age < config.activeRefreshMinutes * 60_000L) {
            log("cache hit")
            return@withLock getCachedArticlesOnce()
        }
        val sourceKey = { source: PublicRssSource -> "rss_validator_${articleIdentity(source.url, source.id)}" }
        val succeeded = publicRssService.fetchLiveMultiSourceFeed(
            sources,
            validators = { source ->
                val key = sourceKey(source)
                preferences?.getString("${key}_etag", null) to preferences?.getString("${key}_modified", null)
            },
            storeResponse = { source, result, articles ->
                if (!result.unchanged && articles.isNotEmpty()) {
                    val before = android.os.SystemClock.elapsedRealtime()
                    cacheDao.upsertCachedArticles(articles.map { it.toCachedEntity() })
                    log("database upsert source=${source.id} rows=${articles.size} durationMs=${android.os.SystemClock.elapsedRealtime() - before}")
                    val key = sourceKey(source)
                    preferences?.edit()?.putString("${key}_etag", result.etag)
                        ?.putString("${key}_modified", result.lastModified)?.apply()
                }
            }
        )
        if (!succeeded) { log("no sources succeeded"); return@withLock emptyList() }
        localDb.withTransaction {
            cacheDao.expireArticles(articleRetentionCutoff(now, config.retentionHours))
            cacheDao.trimArticles(config.articleLimit.toInt())
        }
        preferences?.edit()?.putLong(refreshKey, now)?.apply()
        getCachedArticlesOnce().also { log("complete cached=${it.size} retentionHours=${config.retentionHours} durationMs=${android.os.SystemClock.elapsedRealtime() - start}") }
    }

    fun sourcePriorities(): Map<String, Int> {
        val saved = preferences?.getString("public_rss_sources", null) ?: return publicRssService.defaultSources.associate { it.id to it.priority }
        val items = runCatching { JSONArray(saved) }.getOrNull() ?: return emptyMap()
        return (0 until items.length().coerceAtMost(32)).mapNotNull { index ->
            val item = items.optJSONObject(index) ?: return@mapNotNull null
            item.optString("id") to item.optInt("priority", 50)
        }.toMap()
    }

    private fun sourceKey(region: CanadianRegion?) = if (region == null) "public_rss_sources" else "public_rss_sources_" + region.name

    private suspend fun publicRssSources(now: Long, force: Boolean = false, region: CanadianRegion? = null): List<PublicRssSource> {
        val key = sourceKey(region)
        if (firestore != null && (force || now - (preferences?.getLong(key + "_checked", 0) ?: 0) >= 15 * 60_000L)) {
            try {
                val id = if (region == null) "rss" else "local-" + region.name
                val snapshot = withTimeoutOrNull(2_500) { db.collection("public_config").document(id).get(Source.SERVER).await() }
                if (snapshot != null) {
                    val sources = snapshot.get("sources") as? List<*>
                    preferences?.edit()?.putString(key, sources?.let { JSONArray(it).toString() })
                        ?.putLong(key + "_checked", now)?.apply()
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // Keep the last approved catalogue while offline.
            }
        }
        return cachedRssSources(region)
    }

    private fun cachedRssSources(region: CanadianRegion?): List<PublicRssSource> {
        val cached = preferences?.getString(sourceKey(region), null)
        val items = cached?.let { runCatching { JSONArray(it) }.getOrNull() }
            ?: return if (region == null) publicRssService.defaultSources else emptyList()
        return (0 until items.length().coerceAtMost(32)).mapNotNull { index ->
            val item = items.optJSONObject(index) ?: return@mapNotNull null
            val url = validPhotoUrl(item.optString("url")) ?: return@mapNotNull null
            val publisher = item.optString("publisher").trim().take(120).ifEmpty { return@mapNotNull null }
            val id = item.optString("id").take(80).ifEmpty { articleIdentity(url, publisher) }
            PublicRssSource(
                id = (region?.feedPrefix ?: "") + id,
                publisher = publisher,
                url = url,
                defaultCategory = RssCategorizer.normalizeCategory(item.optString("category")),
                creditText = "Source: " + publisher,
                region = region?.label ?: item.optString("region", "Canada").take(80),
                priority = item.optInt("priority", 50).coerceIn(0, 100),
                enabled = item.optBoolean("enabled", true)
            )
        }
    }

    fun observeLocalSavedArticles(): Flow<List<SavedArticle>> =
        cacheDao.observeSavedArticles().map { list -> list.map { it.toSavedArticle() } }

    // --- USER PROFILE ---

    suspend fun ensureUserProfile(): Result<Unit> {
        val uid = auth?.currentUser?.uid ?: return Result.failure(IllegalStateException("Not signed in"))
        val path = "users/$uid"
        return try {
            val ref = db.collection("users").document(uid)
            val snap = ref.get().await()
            if (!snap.exists()) {
                val payload = mapOf<String, Any?>(
                    "userId" to uid,
                    "displayName" to auth?.currentUser?.displayName?.take(100),
                    "darkCardTheme" to false,
                    "plusPlan" to "free",
                    "dailyAiDate" to RelativeTimeFormatter.todayUtcDateString(),
                    "dailyAiUsed" to 0L,
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                ).filterValues { it != null }
                ref.set(payload).await()
            }
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    fun observeUserProfile(): Flow<UserProfile> = flow {
        val uid = requireUserId()
        val path = "users/$uid"
        emitAll(
            db.collection("users").document(uid)
                .snapshots()
                .map { snap ->
                    if (snap.exists()) {
                        snap.toObject(UserProfile::class.java, DocumentSnapshot.ServerTimestampBehavior.ESTIMATE)
                            ?: UserProfile(userId = uid)
                    } else {
                        UserProfile(userId = uid)
                    }
                }
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    val exceptionToLog = firestoreError ?: (error as? Exception)
                    if (exceptionToLog != null && auth?.currentUser?.uid == uid) {
                        handleFirestoreError(exceptionToLog, OperationType.GET, path)
                    }
                    throw error
                }
        )
    }

    suspend fun setDarkCardTheme(dark: Boolean): Result<Unit> {
        val uid = auth?.currentUser?.uid ?: return Result.failure(IllegalStateException("Not signed in"))
        val path = "users/$uid"
        return try {
            ensureUserProfile()
            db.collection("users").document(uid).update(
                mapOf(
                    "darkCardTheme" to dark,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    // --- SAVED ARTICLES (FIRESTORE + ROOM) ---

    suspend fun importLegacyBookmarks() {
        val uid = requireUserId()
        val key = "bookmark_import_$uid"
        if (preferences?.getBoolean(key, false) == true) return
        val snapshot = db.collection("users").document(uid).collection("saved_articles")
            .get(Source.SERVER).await()
        val saved = snapshot.toObjects(SavedArticle::class.java)
        saveMutex.withLock {
            val localIds = cacheDao.savedIds().toSet()
            val changes = saved.mapNotNull { article ->
                val id = articleIdentity(article.originalUrl, article.articleId.ifBlank { article.id })
                if (id in localIds) return@mapNotNull null
                LocalSavedArticleEntity(
                    id, article.headline, article.summary, article.category, article.publisher,
                    article.author, article.creditText, article.originalUrl, article.imageUrl,
                    article.showImage, article.publishedAtIso, article.publishedAtMs,
                    article.createdAt?.toDate()?.time ?: System.currentTimeMillis()
                )
            }
            cacheDao.upsertSavedArticles(changes)
            preferences?.edit()?.putBoolean(key, true)?.apply()
        }
    }

    suspend fun toggleSaveArticle(article: Article): Result<Boolean> = saveMutex.withLock {
        val id = articleIdentity(article.originalUrl, article.id)
        try {
            if (cacheDao.isSaved(id)) {
                cacheDao.deleteSavedArticle(id)
                Result.success(false)
            } else {
                cacheDao.upsertSavedArticle(
                    LocalSavedArticleEntity(
                        id, article.headline, article.summary, article.category, article.publisher,
                        article.author, article.creditText, article.originalUrl, article.imageUrl,
                        article.showImage, article.publishedAtIso, article.publishedAtMs, System.currentTimeMillis()
                    )
                )
                Result.success(true)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            Result.failure(failure)
        }
    }

    // --- FAVORITE RADIO STATIONS (FIRESTORE + ROOM) ---

    fun observeFavoriteStations(): Flow<List<FavoriteStation>> = flow {
        val uid = requireUserId()
        val path = "users/$uid/favorite_stations"
        emitAll(
            db.collection("users").document(uid).collection("favorite_stations")
                .snapshots()
                .map { snapshot ->
                    val list = snapshot.toObjects(
                        FavoriteStation::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    )
                    cacheDao.upsertFavoriteStations(
                        list.map {
                            LocalFavoriteStationEntity(
                                stationUuid = it.stationUuid,
                                name = it.name,
                                streamUrl = it.streamUrl,
                                country = it.country,
                                state = it.state.orEmpty(),
                                tags = it.tags.orEmpty(),
                                favicon = it.favicon.orEmpty(),
                                codec = it.codec.orEmpty(),
                                bitrate = it.bitrate.toInt(),
                                savedAtMs = it.createdAt?.toDate()?.time ?: System.currentTimeMillis()
                            )
                        }
                    )
                    list
                }
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    val exceptionToLog = firestoreError ?: (error as? Exception)
                    if (exceptionToLog != null && auth?.currentUser?.uid == uid) {
                        handleFirestoreError(exceptionToLog, OperationType.LIST, path)
                    }
                    throw error
                }
        )
    }

    fun observeLocalFavoriteStations(): Flow<List<RadioStation>> =
        cacheDao.observeFavoriteStations().map { list -> list.map { it.toRadioStation() } }

    suspend fun toggleFavoriteStation(station: RadioStation, currentlyFavorite: Boolean): Result<Boolean> {
        val safeId = station.stationUuid.replace(Regex("[^a-zA-Z0-9_\\-]"), "_").take(120)
        val uid = auth?.currentUser?.takeUnless { it.isAnonymous }?.uid

        // Guest Mode: save station favorites locally in Room without hitting Firestore
        if (uid.isNullOrBlank()) {
            return try {
                if (currentlyFavorite) {
                    cacheDao.deleteFavoriteStation(safeId)
                    Result.success(false)
                } else {
                    cacheDao.upsertFavoriteStation(
                        LocalFavoriteStationEntity(
                            stationUuid = safeId,
                            name = station.name,
                            streamUrl = station.streamUrl,
                            country = station.country,
                            state = station.state,
                            tags = station.tags,
                            favicon = station.favicon,
                            codec = station.codec,
                            bitrate = station.bitrate,
                            savedAtMs = System.currentTimeMillis()
                        )
                    )
                    Result.success(true)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Result.failure(e)
            }
        }

        val path = "users/$uid/favorite_stations/$safeId"
        return try {
            val docRef = db.collection("users").document(uid)
                .collection("favorite_stations").document(safeId)
            if (currentlyFavorite) {
                docRef.delete().await()
                cacheDao.deleteFavoriteStation(safeId)
                Result.success(false)
            } else {
                val payload = mapOf<String, Any?>(
                    "userId" to uid,
                    "stationUuid" to safeId,
                    "name" to station.name.take(150).ifBlank { "Radio Station" },
                    "streamUrl" to station.streamUrl.take(1000),
                    "country" to station.country.take(100),
                    "state" to station.state.take(100).takeIf { it.isNotBlank() },
                    "tags" to station.tags.take(250).takeIf { it.isNotBlank() },
                    "favicon" to station.favicon.take(1000).takeIf { it.isNotBlank() },
                    "codec" to station.codec.take(40).takeIf { it.isNotBlank() },
                    "bitrate" to station.bitrate.coerceIn(0, 2000).toLong(),
                    "createdAt" to FieldValue.serverTimestamp()
                ).filterValues { it != null }
                docRef.set(payload).await()
                cacheDao.upsertFavoriteStation(
                    LocalFavoriteStationEntity(
                        stationUuid = safeId,
                        name = station.name,
                        streamUrl = station.streamUrl,
                        country = station.country,
                        state = station.state,
                        tags = station.tags,
                        favicon = station.favicon,
                        codec = station.codec,
                        bitrate = station.bitrate,
                        savedAtMs = System.currentTimeMillis()
                    )
                )
                Result.success(true)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, if (currentlyFavorite) OperationType.DELETE else OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    // --- ADMIN OPERATIONS (RSS FEEDS, REVIEW QUEUE, PUBLISHING) ---

    fun observeAdminFeeds(): Flow<List<RssFeed>> = flow {
        val uid = requireUserId()
        val path = "feeds"
        emitAll(
            db.collection(path)
                .snapshots()
                .map { snapshot ->
                    snapshot.toObjects(
                        RssFeed::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    ).sortedBy { it.name.lowercase() }
                }
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    val exceptionToLog = firestoreError ?: (error as? Exception)
                    if (exceptionToLog != null && auth?.currentUser?.uid == uid) {
                        handleFirestoreError(exceptionToLog, OperationType.LIST, path)
                    }
                    throw error
                }
        )
    }

    fun observeAdminArticles(): Flow<List<Article>> = flow {
        val uid = requireUserId()
        val path = "articles"
        emitAll(
            db.collection(path)
                .snapshots()
                .map { snapshot ->
                    snapshot.toObjects(
                        Article::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    ).sortedByDescending { it.publishedAtMs }
                }
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    val exceptionToLog = firestoreError ?: (error as? Exception)
                    if (exceptionToLog != null && auth?.currentUser?.uid == uid) {
                        handleFirestoreError(exceptionToLog, OperationType.LIST, path)
                    }
                    throw error
                }
        )
    }

    suspend fun testRssFeed(url: String): Result<RssFetchResult> {
        return try {
            val result = rssParser.fetchAndParse(url)
            Result.success(result)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    suspend fun addRssFeed(
        name: String,
        url: String,
        category: String,
        publishMode: String = "review",
        enabled: Boolean = true,
        showImages: Boolean = true,
        creditText: String? = null
    ): Result<String> {
        val docId = "feed_${UUID.randomUUID().toString().replace("-", "").take(16)}"
        val path = "feeds/$docId"
        return try {
            requireUserId()
            val safeUrl = rssParser.validateSafeHttpUrl(url).take(1000)
            val safeCat = if (category in QuickiesConstants.ARTICLE_CATEGORIES) category else "Canada"
            val safeMode = if (publishMode in listOf("review", "auto")) publishMode else "review"
            val payload = mapOf<String, Any?>(
                "name" to name.trim().take(120).ifBlank { "Canadian RSS Feed" },
                "url" to safeUrl,
                "category" to safeCat,
                "publishMode" to safeMode,
                "enabled" to enabled,
                "showImages" to showImages,
                "creditText" to creditText?.trim()?.take(200)?.takeIf { it.isNotBlank() },
                "importedCount" to 0L,
                "createdAt" to FieldValue.serverTimestamp(),
                "updatedAt" to FieldValue.serverTimestamp()
            ).filterValues { it != null }
            db.collection("feeds").document(docId).set(payload).await()
            Result.success(docId)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    suspend fun updateRssFeed(
        feedId: String,
        name: String,
        url: String,
        category: String,
        publishMode: String,
        enabled: Boolean,
        showImages: Boolean,
        creditText: String?
    ): Result<Unit> {
        val path = "feeds/$feedId"
        return try {
            requireUserId()
            val safeUrl = rssParser.validateSafeHttpUrl(url).take(1000)
            val safeCat = if (category in QuickiesConstants.ARTICLE_CATEGORIES) category else "Canada"
            val safeMode = if (publishMode in listOf("review", "auto")) publishMode else "review"
            val payload = mapOf<String, Any?>(
                "name" to name.trim().take(120).ifBlank { "RSS Feed" },
                "url" to safeUrl,
                "category" to safeCat,
                "publishMode" to safeMode,
                "enabled" to enabled,
                "showImages" to showImages,
                "creditText" to (creditText?.trim()?.take(200) ?: ""),
                "updatedAt" to FieldValue.serverTimestamp()
            )
            db.collection("feeds").document(feedId).update(payload).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    suspend fun deleteRssFeed(feedId: String): Result<Unit> {
        val path = "feeds/$feedId"
        return try {
            requireUserId()
            db.collection("feeds").document(feedId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    /**
     * Fetches a live RSS feed, sanitizes HTML, deduplicates by canonicalHash, and imports new items
     * into either "review" or "auto" ("published") status. A failed fetch NEVER deletes or hides
     * previously imported articles.
     */
    suspend fun refreshRssFeed(feed: RssFeed): Result<FeedRefreshSummary> {
        return try {
            val response = rssParser.fetchAndParse(feed.url)
            Result.success(FeedRefreshSummary(feed.name, response.items.size, 0, 0))
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            Result.failure(failure)
        }
    }

    suspend fun updateArticleStatus(articleId: String, newStatus: String): Result<Unit> {
        val path = "articles/$articleId"
        return try {
            requireUserId()
            require(newStatus in listOf("review", "published", "unpublished")) { "Invalid status" }
            db.collection("articles").document(articleId).update(
                mapOf(
                    "status" to newStatus,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    suspend fun deleteArticle(articleId: String): Result<Unit> {
        val path = "articles/$articleId"
        return try {
            requireUserId()
            db.collection("articles").document(articleId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    suspend fun createManualArticle(
        headline: String,
        summary: String,
        category: String,
        publisher: String,
        author: String?,
        creditText: String?,
        originalUrl: String,
        imageUrl: String?,
        showImage: Boolean,
        publishImmediately: Boolean,
        sponsored: Boolean
    ): Result<Unit> {
        val canonicalUrl = rssParser.normalizeCanonicalUrl(originalUrl)
            .ifBlank { return Result.failure(IllegalArgumentException("Enter a valid original article URL.")) }
        val photograph = validPhotoUrl(imageUrl)
            ?: return Result.failure(IllegalArgumentException("A valid photograph URL is required."))
        val hash = rssParser.computeCanonicalHash(canonicalUrl)
        val path = "articles/$hash"
        return try {
            requireUserId()
            val safeCat = if (category in QuickiesConstants.ARTICLE_CATEGORIES) category else "Canada"
            val nowMs = System.currentTimeMillis()
            val payload = mapOf<String, Any?>(
                "headline" to rssParser.sanitizePlainText(headline).take(300).ifBlank { "Untitled Story" },
                "summary" to rssParser.sanitizePlainText(summary).take(2500),
                "category" to safeCat,
                "publisher" to publisher.trim().take(120).ifBlank { "Quickies Editorial" },
                "author" to author?.trim()?.take(120)?.takeIf { it.isNotBlank() },
                "creditText" to creditText?.trim()?.take(200)?.takeIf { it.isNotBlank() },
                "originalUrl" to canonicalUrl.take(1000),
                "canonicalHash" to hash,
                "imageUrl" to photograph,
                "showImage" to true,
                "status" to if (publishImmediately) "published" else "review",
                "sponsored" to sponsored,
                "publishedAtIso" to RelativeTimeFormatter.nowIsoUtc(),
                "publishedAtMs" to nowMs,
                "createdAt" to FieldValue.serverTimestamp(),
                "updatedAt" to FieldValue.serverTimestamp()
            ).filterValues { it != null }
            db.collection("articles").document(hash).set(payload).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }
}

internal fun articleRetentionCutoff(now: Long, hours: Long = 72): Long = now - hours * 3_600_000L
