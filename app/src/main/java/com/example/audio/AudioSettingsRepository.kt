package com.example.audio

import android.content.Context
import android.util.Log
import com.example.R
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldPath
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.firestore.MetadataChanges
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow

private const val remoteAudioPageSize = 150L
private const val remoteAudioMaxPages = 20
private val blockedAudioHash = Regex("[A-Za-z0-9_-]{43}")

internal fun observePagedAudioSettings(context: Context): Flow<AudioSettings> = callbackFlow {
    val preferences = context.getSharedPreferences("quickies_audio_directory_settings", Context.MODE_PRIVATE)
    val stateLock = Any()
    var state = runCatching {
        AudioSettings(
            apple = preferences.getBoolean("apple", true),
            radioBrowser = preferences.getBoolean("radioBrowser", true),
            onlineRadios = preferences.getBoolean("onlineRadios", true),
            icecast = preferences.getBoolean("icecast", true),
            blocked = preferences.getStringSet("blocked", emptySet()).orEmpty()
                .filter { it.matches(blockedAudioHash) }.take(150).toSet()
        )
    }.getOrDefault(AudioSettings())
    trySend(state)
    val database = runCatching {
        FirebaseFirestore.getInstance(context.getString(R.string.firestore_database_id))
    }.getOrNull()
    if (database == null) {
        awaitClose()
    } else {
        val pages = RemoteAudioPages(database) { sources ->
            synchronized(stateLock) {
                if (state.sources != sources) {
                    state = state.copy(sources = sources)
                    trySend(state)
                }
            }
        }
        val providers = database.collection("public_config").document("audio_directory")
            .addSnapshotListener(MetadataChanges.INCLUDE) { document, error ->
                if (error != null) {
                    Log.w("AudioDirectory", "Provider settings unavailable; retaining cached settings.")
                }
                // An empty local cache is not an authoritative deletion of the remote config.
                if (document != null && (document.exists() || !document.metadata.isFromCache)) {
                    synchronized(stateLock) {
                        val updated = parseAudioProviderSettings(document.data, state)
                        if (updated != state) {
                            state = updated
                            preferences.edit().putBoolean("apple", state.apple)
                                .putBoolean("radioBrowser", state.radioBrowser)
                                .putBoolean("onlineRadios", state.onlineRadios)
                                .putBoolean("icecast", state.icecast)
                                .putStringSet("blocked", state.blocked).apply()
                            trySend(state)
                        }
                    }
                }
            }
        pages.start()
        awaitClose { pages.close(); providers.remove() }
    }
}

internal fun parseAudioProviderSettings(data: Map<String, Any>?, previous: AudioSettings): AudioSettings {
    if (data == null) return previous.copy(apple = true, radioBrowser = true,
        onlineRadios = true, icecast = true, blocked = emptySet())
    val flags = listOf("apple", "radioBrowser", "onlineRadios", "icecast")
    if (flags.any { data.containsKey(it) && data[it] !is Boolean }) return previous
    val blocked = data["blocked"] ?: emptyList<String>()
    if (blocked !is List<*> || blocked.size > 150 || blocked.any { it !is String || !it.matches(blockedAudioHash) }) {
        return previous
    }
    return previous.copy(apple = data["apple"] != false, radioBrowser = data["radioBrowser"] != false,
        onlineRadios = data["onlineRadios"] != false, icecast = data["icecast"] != false,
        blocked = blocked.filterIsInstance<String>().toSet())
}

private fun remoteAudioShow(document: DocumentSnapshot): AudioShow? = runCatching {
    val data = document.data ?: return@runCatching null
    val url = canonicalAudioFeed(data["url"] as? String ?: "") ?: return@runCatching null
    val title = (data["name"] as? String)?.trim()?.takeIf { it.isNotEmpty() && it.length <= 256 } ?: return@runCatching null
    val kind = data["kind"] as? String
    if (kind !in setOf("briefs", "podcasts") || data["enabled"] != true) return@runCatching null
    AudioShow(url, title,
        publisher = (data["publisher"] as? String).orEmpty(),
        language = (data["language"] as? String).orEmpty(),
        country = (data["country"] as? String).orEmpty(),
        category = (data["category"] as? String).orEmpty(),
        artwork = publicAudioUrl((data["artwork"] as? String).orEmpty()).orEmpty(),
        site = publicAudioUrl((data["site"] as? String).orEmpty()).orEmpty(),
        briefing = kind == "briefs", featured = data["featured"] == true,
        priority = (data["priority"] as? Number)?.toInt()?.coerceIn(0, 100) ?: 50,
        terms = (data["terms"] as? String).orEmpty())
}.getOrNull()

internal class AudioSourcePageState {
    var rows: List<AudioShow> = emptyList()
        private set
    private var documentIds: List<String> = emptyList()
    var serverConfirmed = false
        private set
    val boundary: String?
        get() = documentIds.lastOrNull().takeIf { documentIds.size.toLong() == remoteAudioPageSize }

    fun accept(ids: List<String>, sources: List<AudioShow>, fromCache: Boolean): Boolean {
        if (fromCache && ids.isEmpty()) return false
        val unchanged = documentIds == ids && rows == sources
        serverConfirmed = !fromCache || (serverConfirmed && unchanged)
        documentIds = ids.toList()
        rows = sources.toList()
        return true
    }
}

internal class AudioSourcePagePublication {
    private var lastPublished: List<AudioShow>? = null
    private var lastKeys = emptySet<String>()
    private var hasCompletePublication = false

    fun next(pages: List<AudioSourcePageState>): List<AudioShow>? {
        if (pages.isEmpty()) return null
        val complete = pages.all { it.serverConfirmed } &&
            (pages.last().boundary == null || pages.size == remoteAudioMaxPages)
        if (hasCompletePublication && !complete) return null
        val keyed = linkedMapOf<String, AudioShow>()
        pages.forEach { page -> page.rows.forEach { show -> keyed.putIfAbsent(show.id, show) } }
        if (!complete && !keyed.keys.containsAll(lastKeys)) return null
        if (complete) hasCompletePublication = true
        val sources = keyed.values.toList()
        if (sources == lastPublished) return null
        lastPublished = sources
        lastKeys = keyed.keys.toSet()
        return sources
    }
}

private class RemoteAudioPages(
    private val database: FirebaseFirestore,
    private val publish: (List<AudioShow>) -> Unit
) {
    private class Page(val cursor: String?) {
        var listener: ListenerRegistration? = null
        val state = AudioSourcePageState()
    }
    private val lock = Any()
    private val pages = mutableListOf<Page>()
    private val publication = AudioSourcePagePublication()
    private var closed = false

    fun start() = synchronized(lock) {
        if (!closed && pages.isEmpty()) attachPage(0, null)
    }

    fun close() = synchronized(lock) {
        closed = true
        removePagesFrom(0)
    }

    private fun removePagesFrom(index: Int) {
        while (pages.size > index) pages.removeAt(pages.lastIndex).listener?.remove()
    }

    private fun attachPage(index: Int, cursor: String?) {
        val page = Page(cursor)
        pages.add(page)
        var query = database.collection("audio_sources").whereEqualTo("enabled", true)
            .orderBy(FieldPath.documentId()).limit(remoteAudioPageSize)
        if (cursor != null) query = query.startAfter(cursor)
        page.listener = query.addSnapshotListener(MetadataChanges.INCLUDE) { snapshot, error ->
            synchronized(lock) {
                if (closed || pages.getOrNull(index) !== page) return@addSnapshotListener
                if (snapshot == null) {
                    if (error != null) Log.w("AudioDirectory", "Audio source page unavailable; retaining cached sources.")
                    return@addSnapshotListener
                }
                val documents = snapshot.documents
                if (!page.state.accept(documents.map { it.id }, documents.mapNotNull(::remoteAudioShow),
                        snapshot.metadata.isFromCache)) return@addSnapshotListener
                val boundary = page.state.boundary
                if (boundary == null) {
                    removePagesFrom(index + 1)
                } else if (index + 1 < remoteAudioMaxPages) {
                    if (pages.getOrNull(index + 1)?.cursor != boundary) {
                        // Rebuild following cursors when inserts/deletes move a page boundary.
                        removePagesFrom(index + 1)
                        attachPage(index + 1, boundary)
                    }
                } else {
                    Log.w("AudioDirectory", "Remote audio safety limit reached (3000); local catalogue remains available.")
                }
                publication.next(pages.map { it.state })?.let(publish)
            }
        }
    }
}
