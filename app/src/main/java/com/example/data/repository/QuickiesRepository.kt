package com.example.data.repository

import android.content.Context
import android.content.SharedPreferences
import androidx.room.withTransaction
import com.example.data.rss.FeedRefreshProgress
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
import com.example.firebase.OperationType
import com.example.firebase.handleFirestoreError
import com.example.model.AppConfig
import com.example.model.publicEditorial
import com.example.model.readPublicEditorial
import com.example.data.radio.LocalRadioStations
import com.example.model.NewsRegion
import com.example.model.Article
import com.example.model.FavoriteStation
import com.example.model.QuickiesConstants
import com.example.model.RadioStation
import com.example.model.SavedArticle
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
        publicRssService = PublicRssFeedService(bundledCatalogue = com.example.data.rss.loadNewsCatalogue(context)),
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

    fun selectedRegion(): NewsRegion? = NewsRegion.fromSaved(preferences?.getString("local_region", null))

    fun saveRegion(region: NewsRegion) {
        preferences?.edit()?.putString("local_region", region.key)?.apply()
    }

    fun additionalRegions(): List<NewsRegion> =
        preferences?.getStringSet("additional_news_regions", emptySet()).orEmpty()
            .mapNotNull(NewsRegion::fromSaved).filterNot { it == selectedRegion() }.sortedBy { it.key }

    fun setAdditionalRegions(regions: Collection<NewsRegion>) {
        preferences?.edit()?.putStringSet("additional_news_regions", regions.map { it.key }.toSet())?.apply()
    }

    fun selectedNewsRegions(): List<NewsRegion> = listOfNotNull(selectedRegion()) + additionalRegions()

    fun activeRssSourceIds(region: NewsRegion?): Set<String> =
        (cachedRssSources(null) + cachedRssSources(NewsRegion.US_NATIONAL) +
            (listOfNotNull(region) + additionalRegions()).distinct().flatMap(::cachedRssSources))
            .filter { it.enabled }.map { it.id }.toSet()

    fun observeCachedArticles(): Flow<List<Article>> =
        cacheDao.observeCachedArticles().map { list -> list.map { it.toArticle() } }

    suspend fun getCachedArticlesOnce(): List<Article> =
        cacheDao.getCachedArticlesOnce().map { it.toArticle() }

    fun feedCategories(): List<String> =
        (QuickiesConstants.ARTICLE_CATEGORIES + listOf("US") + cachedRssSources(null).filter { it.enabled }.map { it.defaultCategory })
            .distinctBy { it.lowercase(java.util.Locale.ROOT) }

    fun newsPublishers(region: NewsRegion?): List<String> =
        (cachedRssSources(null) + cachedRssSources(NewsRegion.US_NATIONAL) +
            (listOfNotNull(region) + additionalRegions()).distinct().flatMap(::cachedRssSources))
            .filter { it.enabled }.map { it.publisher }.distinct().sorted()

    suspend fun fetchLivePublicRssAndCache(
        force: Boolean = true,
        region: NewsRegion? = null,
        onProgress: ((FeedRefreshProgress) -> Unit)? = null
    ): List<Article> = refreshMutex.withLock {
        val op = com.example.diagnostics.Diagnostics.id()
        val start = android.os.SystemClock.elapsedRealtime()
        fun log(message: String) = com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "QuickiesRepository.fetchLivePublicRssAndCache", message, op)
        log("start force=$force")
        val now = System.currentTimeMillis()
        val config = cachedEditorial()
        val cached = getCachedArticlesOnce()
        val scopes = if (onProgress == null) listOf(region) else listOf(null, NewsRegion.US_NATIONAL) + (listOfNotNull(region) + additionalRegions()).distinct()
        val sourcesByRefreshKey = scopes.associate { scope ->
            val key = if (scope == null) "rss_refresh" else "rss_refresh_" + scope.key
            val available = cached.any {
                if (scope == null) it.feedId?.startsWith("local-") != true
                else it.feedId?.startsWith(scope.feedPrefix) == true
            }
            val previous = cachedRssSources(scope)
            val sources = publicRssSources(now, force = force, region = scope)
            val age = now - (preferences?.getLong(key, 0L) ?: 0L)
            val enabled = sources.filter { it.enabled }.sortedByDescending { it.priority }
            val pending = preferences?.getStringSet(key + "_pending", emptySet()).orEmpty()
            val due = when {
                onProgress != null || sources != previous -> enabled
                age < 60_000L -> emptyList()
                !force && available && age < config.activeRefreshMinutes * 60_000L -> enabled.filter { it.id in pending }
                else -> enabled
            }
            key to due
        }
        val sources = sourcesByRefreshKey.values.flatten().distinct()
        var progress = FeedRefreshProgress(total = sources.size)
        onProgress?.invoke(progress)
        if (sources.isEmpty()) return@withLock cached
        val known = cached.mapTo(mutableSetOf()) { it.canonicalHash }
        val successful = mutableSetOf<PublicRssSource>()
        val cutoff = articleRetentionCutoff(now, config.retentionHours)
        val sourceKey = { source: PublicRssSource -> "rss_validator_${articleIdentity(source.url, source.id)}" }
        val succeeded = publicRssService.fetchLiveMultiSourceFeed(
            sources,
            knownImages = cached.mapNotNull { it.imageUrl }.toSet(),
            onSourceComplete = { source, succeeded, articles ->
                if (succeeded) successful.add(source)
                if (onProgress != null) {
                    progress = progress.copy(
                        completed = progress.completed + 1,
                        newArticles = progress.newArticles + articles.count { it.publishedAtMs >= cutoff && known.add(it.canonicalHash) },
                        failed = progress.failed + if (succeeded) 0 else 1
                    )
                    onProgress(progress)
                }
            },
            validators = { source ->
                val key = sourceKey(source)
                preferences?.getString("${key}_etag", null) to preferences?.getString("${key}_modified", null)
            },
            storeResponse = { source, result, articles ->
                if (!result.unchanged && articles.isNotEmpty()) {
                    val before = android.os.SystemClock.elapsedRealtime()
                    cacheDao.upsertCachedArticles(articles.map { it.toCachedEntity() })
                    log("database upsert source=${source.id} rows=${articles.size} durationMs=${android.os.SystemClock.elapsedRealtime() - before}")
                }
                if (!result.unchanged && !result.retryPending) {
                    val key = sourceKey(source)
                    preferences?.edit()?.putString("${key}_etag", result.etag)
                        ?.putString("${key}_modified", result.lastModified)?.apply()
                }
            }
        )
        preferences?.edit()?.apply {
            sourcesByRefreshKey.forEach { (key, feeds) ->
                if (feeds.isNotEmpty()) {
                    putLong(key, now)
                    putStringSet(key + "_pending", feeds.filterNot(successful::contains).map { it.id }.toSet())
                }
            }
        }?.apply()
        if (!succeeded) { log("no sources succeeded"); return@withLock emptyList() }
        localDb.withTransaction {
            cacheDao.expireArticles(cutoff)
            val keys = cacheDao.cachedArticleKeys()
            val budget = config.articleLimit.coerceIn(1000L, 8000L).toInt()
            if (keys.size > budget) {
                val sections = (listOf(NewsRegion.US_NATIONAL) + selectedNewsRegions()).distinct()
                val ranked = keys.groupBy { row ->
                    val scope = sections.firstOrNull { row.feedId?.startsWith(it.feedPrefix) == true }?.key
                    scope to row.category
                }.values.flatMap { group -> group.mapIndexed { index, key -> index to key } }
                    .sortedWith(compareBy<Pair<Int, com.example.data.local.CachedArticleKey>> { it.first }
                        .thenByDescending { it.second.publishedAtMs }).drop(budget)
                for (batch in ranked.chunked(400)) cacheDao.deleteCachedArticles(batch.map { it.second.id })
            }
        }
        getCachedArticlesOnce().also { log("complete cached=${it.size} retentionHours=${config.retentionHours} durationMs=${android.os.SystemClock.elapsedRealtime() - start}") }
    }

    fun sourcePriorities(): Map<String, Int> =
        cachedRssSources(null).associate { it.id to it.priority }

    private fun sourceKey(region: NewsRegion?) = if (region == null) "public_rss_sources" else "public_rss_sources_" + region.key

    private suspend fun publicRssSources(now: Long, force: Boolean = false, region: NewsRegion? = null): List<PublicRssSource> {
        val key = sourceKey(region)
        if (firestore != null && (force || now - (preferences?.getLong(key + "_checked", 0) ?: 0) >= 15 * 60_000L)) {
            try {
                val id = if (region == null) "rss" else "local-" + region.key
                val snapshot = withTimeoutOrNull(2_500) { db.collection("public_config").document(id).get(Source.SERVER).await() }
                if (snapshot != null) {
                    val sources = snapshot.get("sources") as? List<*>
                    if (!snapshot.exists() || (sources != null && sources.size <= 400 && sources.all { it is Map<*, *> })) {
                        preferences?.edit()?.putString(key, sources?.let { JSONArray(it).toString() })
                            ?.putLong(key + "_checked", now)?.apply()
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // Keep the last approved catalogue while offline.
            }
        }
        return cachedRssSources(region)
    }

    private fun cachedRssSources(region: NewsRegion?): List<PublicRssSource> {
        val cached = preferences?.getString(sourceKey(region), null)
        val items = cached?.let { runCatching { JSONArray(it) }.getOrNull() }
            ?: return publicRssService.bundledSources(region)
        val configured = (0 until items.length().coerceAtMost(400)).mapNotNull { index ->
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
                enabled = item.optBoolean("enabled", true),
                city = item.optString("city").trim().take(100).ifBlank { null }
            )
        }
        return (configured + publicRssService.bundledSources(region)).distinctBy {
            com.example.data.rss.canonicalArticleUrl(it.url).trimEnd('/')
        }
    }

    fun observeLocalSavedArticles(): Flow<List<SavedArticle>> =
        cacheDao.observeSavedArticles().map { list -> list.map { it.toSavedArticle() } }

    // --- USER PROFILE ---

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


}

internal fun articleRetentionCutoff(now: Long, hours: Long = 72): Long = now - hours * 3_600_000L
