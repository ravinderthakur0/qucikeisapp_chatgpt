package com.example.data.radio

import android.media.MediaPlayer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Dispatcher
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okio.Buffer
import okio.ByteString.Companion.encodeUtf8
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

private val radioClient = OkHttpClient.Builder()
    .dispatcher(Dispatcher().apply { maxRequests = 8; maxRequestsPerHost = 4 })
    .connectTimeout(4, TimeUnit.SECONDS)
    .readTimeout(5, TimeUnit.SECONDS)
    .callTimeout(7, TimeUnit.SECONDS)
    .followSslRedirects(false)
    .build()

internal fun validRadioUrl(raw: String): String? {
    val trimmed = raw.trim()
    if (trimmed.length > 2048 || trimmed.any { it.isISOControl() || it.isWhitespace() }) return null
    val url = trimmed.toHttpUrlOrNull() ?: return null
    if (!url.isHttps || url.username.isNotEmpty() || url.password.isNotEmpty()) return null
    return url.newBuilder().fragment(null).build().toString()
}

internal suspend fun <T> radioResult(block: suspend () -> T): T? = try {
    block()
} catch (cancelled: CancellationException) {
    throw cancelled
} catch (_: Exception) {
    null
}

internal class RadioRateLimitException(val retryAfterMs: Long) : IOException("Radio HTTP 429")

private suspend fun <T> fetchRadio(url: String, read: (Response) -> T): T = suspendCancellableCoroutine { waiting ->
    val call = radioClient.newCall(Request.Builder().url(url).header("User-Agent", "QuickiesNewsAndroid/2.1").build())
    waiting.invokeOnCancellation { call.cancel() }
    call.enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) = waiting.resumeWithException(e)
        override fun onResponse(call: Call, response: Response) {
            val result = runCatching {
                response.use {
                    if (it.code == 429) {
                        val seconds = it.header("Retry-After")?.toLongOrNull()?.coerceIn(1, 3600) ?: 60
                        throw RadioRateLimitException(seconds * 1000)
                    }
                    if (!it.isSuccessful) throw IOException("Radio HTTP ${it.code}")
                    read(it)
                }
            }
            waiting.resumeWith(result)
        }
    })
}

private fun Response.boundedText(limit: Int): String {
    val source = body?.source() ?: throw IOException("Empty radio response")
    val buffer = Buffer()
    while (buffer.size <= limit) {
        val count = source.read(buffer, minOf(8192L, limit + 1L - buffer.size))
        if (count == -1L) return buffer.readUtf8()
    }
    throw IOException("Radio response is too large")
}

internal suspend fun readRadioDocument(url: String, limit: Int): String =
    fetchRadio(url) { it.boundedText(limit) }

internal suspend fun readSyndicatedAudio(url: String, brief: Boolean): String = fetchRadio(url) { response ->
    val source = response.body?.source() ?: throw IOException("Empty audio feed")
    val buffer = Buffer()
    val maxBytes = if (brief) 600_000L else 2_500_000L
    val rssEnd = "</item>".encodeUtf8()
    val atomEnd = "</entry>".encodeUtf8()
    var from = 0L
    var lastComplete = 0L
    var entries = 0
    while (buffer.size < maxBytes) {
        val read = source.read(buffer, minOf(8192, maxBytes - buffer.size))
        if (read < 0) return@fetchRadio buffer.readUtf8()
        while (true) {
            val rss = buffer.indexOf(rssEnd, from)
            val atom = buffer.indexOf(atomEnd, from)
            val next = listOfNotNull(rss.takeIf { it >= 0 }, atom.takeIf { it >= 0 }).minOrNull() ?: break
            val end = next + if (next == rss) rssEnd.size else atomEnd.size
            from = end
            lastComplete = end
            if (brief && ++entries == 12) return@fetchRadio buffer.readUtf8(end)
        }
        from = maxOf(from, buffer.size - 7)
    }
    if (lastComplete == 0L) throw IOException("Audio feed exceeds its download budget before the first episode")
    buffer.readUtf8(lastComplete)
}

internal fun playlistStream(text: String, base: String): String? {
    val baseUrl = base.toHttpUrlOrNull() ?: return null
    val lines = text.lineSequence().map { it.trim().removePrefix("\uFEFF") }.filter { it.isNotBlank() }.toList()
    if (lines.any { it.startsWith("#EXT-X-") }) return base
    val pls = lines.firstOrNull()?.equals("[playlist]", ignoreCase = true) == true
    val candidates = if (pls) lines.asSequence().filter {
        it.substringBefore('=').matches(Regex("(?i)File[0-9]+")) && '=' in it
    }.map { it.substringAfter('=').trim() } else lines.asSequence().filterNot { it.startsWith('#') }
    return candidates.mapNotNull { candidate ->
        val address = baseUrl.resolve(candidate) ?: return@mapNotNull null
        // The official Radio Paradise playlists advertise the legacy port. The same mounts are
        // documented and served by the broadcaster on the standard HTTPS endpoint.
        val secure = if (baseUrl.host == "stream.radioparadise.com" && address.host == baseUrl.host &&
            address.scheme == "http" && address.port == 8000) address.newBuilder().scheme("https").port(443).build()
        else address
        validRadioUrl(secure.toString())
    }.firstOrNull()
}

private fun playlistPath(url: String): Boolean {
    val path = url.toHttpUrlOrNull()?.encodedPath.orEmpty()
    return path.endsWith(".pls", true) || path.endsWith(".m3u", true) || path.endsWith(".m3u8", true)
}

internal suspend fun resolveRadioStream(url: String, inspect: Boolean = false, operationId: String = "-"): String {
    require(validRadioUrl(url) != null)
    var stream = url
    repeat(3) {
        if (!inspect && !playlistPath(stream)) return stream
        val address = stream
        val resolved = fetchRadio(address) { response ->
            val contentType = response.header("Content-Type").orEmpty().substringBefore(';').lowercase()
            com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.RADIO, "RadioStreams.resolve",
                "status=${response.code} type=$contentType origin=${com.example.diagnostics.Diagnostics.url(response.request.url.toString())}", operationId)
            val responseUrl = response.request.url.toString()
            if (playlistPath(responseUrl) || "mpegurl" in contentType || "scpls" in contentType) {
                if (contentType.startsWith("audio/") && "mpegurl" !in contentType && "scpls" !in contentType) responseUrl
                else playlistStream(response.boundedText(128_000), responseUrl)
                    ?: throw IOException("Playlist has no compatible HTTPS stream")
            } else {
                if (inspect && (contentType == "text/html" || "json" in contentType)) throw IOException("URL is not an audio stream")
                responseUrl
            }
        }
        if (resolved == address || !playlistPath(resolved)) return resolved
        stream = resolved
    }
    throw IOException("Too many nested radio playlists")
}

internal suspend fun verifyRadioPlayback(url: String): String? = withTimeoutOrNull(12_000) {
    val stream = radioResult { resolveRadioStream(url, inspect = true) } ?: return@withTimeoutOrNull null
    val player = MediaPlayer()
    try {
        val playable = suspendCancellableCoroutine { result ->
            player.setOnPreparedListener { if (result.isActive) result.resume(true) }
            player.setOnErrorListener { _, _, _ ->
                if (result.isActive) result.resume(false)
                true
            }
            try {
                player.setDataSource(stream)
                player.prepareAsync()
            } catch (_: Exception) {
                if (result.isActive) result.resume(false)
            }
        }
        stream.takeIf { playable }
    } finally {
        player.release()
    }
}
