package com.example.data.research

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.ExperimentalApi
import com.google.ai.edge.litertlm.ExperimentalFlags
import com.google.ai.edge.litertlm.SamplerConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext

internal data class DownloadableModel(
    val id: String, val name: String, val developer: String, val parameters: String,
    val quantization: String, val bytes: Long, val minimumFreeRam: Long, val languages: String,
    val license: String, val parametersMillions: Int, val url: String, val sha256: String
) {
    val sizeLabel get() = "${bytes / 1_000_000} MB"
}


internal class ModelDownloadError(val code: String, message: String, val diagnostic: String) : IllegalStateException(message)

internal fun modelRangeMatches(header: String?, start: Long, end: Long, size: Long): Boolean =
    header?.trim()?.equals("bytes $start-$end/$size", ignoreCase = true) == true

internal class ResearchModelStore(private val context: Context) {
    private val client = OkHttpClient.Builder().protocols(listOf(Protocol.HTTP_1_1))
        .followSslRedirects(false).connectTimeout(12, TimeUnit.SECONDS).readTimeout(35, TimeUnit.SECONDS).build()
    private val directory = File(context.noBackupFilesDir, "research-models").apply { mkdirs() }
    private val access = Mutex()
    private fun ready(model: DownloadableModel) = File(directory, "${model.id}.litertlm")
    private fun receipt(model: DownloadableModel) = File(directory, "${model.id}.verified")
    fun file(model: DownloadableModel): File? = ready(model).takeIf {
        it.length() == model.bytes && runCatching { receipt(model).readText() }.getOrNull() == model.sha256
    }
    fun downloaded(model: DownloadableModel) = file(model) != null

    fun compatible(model: DownloadableModel): Boolean {
        val activity = context.getSystemService(ActivityManager::class.java)
        val memory = ActivityManager.MemoryInfo().also(activity::getMemoryInfo)
        return Build.VERSION.SDK_INT >= 26 && Process.is64Bit() && "arm64-v8a" in Build.SUPPORTED_ABIS &&
            memory.totalMem >= model.minimumFreeRam + 800_000_000L
    }

    fun available(model: DownloadableModel): Boolean {
        val memory = ActivityManager.MemoryInfo().also(context.getSystemService(ActivityManager::class.java)::getMemoryInfo)
        val power = context.getSystemService(PowerManager::class.java)
        return compatible(model) && !memory.lowMemory && memory.availMem >= model.minimumFreeRam &&
            (Build.VERSION.SDK_INT < 29 || power.currentThermalStatus < PowerManager.THERMAL_STATUS_SEVERE)
    }

    private fun partial(model: DownloadableModel) = File(directory, "${model.id}.partial-v2")

    suspend fun download(
        model: DownloadableModel, canContinue: () -> Boolean,
        onStage: (String) -> Unit = {}, progress: (Long) -> Unit
    ) = access.withLock {
        withContext(Dispatchers.IO) {
            check(compatible(model)) { "This device does not meet the model requirements." }
            if (downloaded(model)) return@withContext
            val partial = partial(model)
            File(directory, "${model.id}.partial").delete()
            if (partial.length() > model.bytes) partial.delete()
            check(directory.usableSpace > model.bytes - partial.length() + 32_000_000L) {
                "Free up storage before downloading."
            }
            var failures = 0
            progress(partial.length())
            while (partial.length() < model.bytes) {
                coroutineContext.ensureActive()
                check(canContinue()) { "Wi-Fi disconnected. Resume when Wi-Fi is available." }
                val offset = partial.length()
                val end = minOf(model.bytes - 1, offset + 16 * 1024 * 1024 - 1)
                val url = model.url.toHttpUrl().newBuilder().setQueryParameter("download", "true").build()
                val request = Request.Builder().url(url).header("Range", "bytes=$offset-$end")
                    .header("Accept-Encoding", "identity").build()
                try {
                    onStage("Downloading")
                    client.newCall(request).useWhileActive { call ->
                        call.execute().use { response ->
                            if (response.code in listOf(408, 429) || response.code >= 500)
                                throw IOException("HTTP ${response.code}")
                            if (response.code != 206 || !modelRangeMatches(response.header("Content-Range"), offset, end, model.bytes)) {
                                throw ModelDownloadError("MODEL-RANGE",
                                    "The download server sent an unexpected file segment. Resume to try again.",
                                    "HTTP ${response.code}; expected bytes $offset–$end of ${model.bytes}")
                            }
                            val body = checkNotNull(response.body)
                            val expected = end - offset + 1
                            if (body.contentLength() >= 0 && body.contentLength() != expected) {
                                throw ModelDownloadError("MODEL-LENGTH", "The server sent an unexpected segment size.", "Expected $expected bytes")
                            }
                            var remaining = expected
                            var nextUpdate = 0L
                            partial.outputStreamOrAppend(offset > 0).use { output ->
                                val input = body.byteStream()
                                val buffer = ByteArray(64 * 1024)
                                while (remaining > 0) {
                                    coroutineContext.ensureActive()
                                    val now = SystemClock.elapsedRealtime()
                                    if (now >= nextUpdate) check(canContinue()) { "Wi-Fi disconnected. Resume when Wi-Fi is available." }
                                    val count = input.read(buffer, 0, minOf(remaining, buffer.size.toLong()).toInt())
                                    if (count < 0) throw IOException("File segment ended early")
                                    output.write(buffer, 0, count)
                                    remaining -= count
                                    if (now >= nextUpdate) {
                                        progress(end + 1 - remaining)
                                        nextUpdate = now + 150
                                    }
                                }
                            }
                            progress(end + 1)
                        }
                    }
                    failures = 0
                } catch (failure: IOException) {
                    coroutineContext.ensureActive()
                    failures += 1
                    if (failures >= 4) throw ModelDownloadError("MODEL-NETWORK",
                        "The connection was interrupted. Your progress is saved. Tap Resume to continue.",
                        failure.message.orEmpty().substringBefore("https://").take(120))
                    onStage("Reconnecting")
                    delay(1_000L shl (failures - 1))
                }
            }
            onStage("Verifying")
            check(partial.length() == model.bytes) { "Download interrupted. Tap Resume to continue." }
            val digest = MessageDigest.getInstance("SHA-256")
            partial.inputStream().use { input ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    coroutineContext.ensureActive()
                    val count = input.read(buffer)
                    if (count < 0) break
                    digest.update(buffer, 0, count)
                }
            }
            val actual = digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
            if (actual != model.sha256) {
                partial.delete()
                throw ModelDownloadError("MODEL-CHECKSUM", "The downloaded file failed verification. Start a fresh download.",
                    "Expected ${model.sha256}; received $actual")
            }
            check(partial.renameTo(ready(model))) { "Could not finalize the model download." }
            receipt(model).writeText(model.sha256)
        }
    }

    fun partialBytes(model: DownloadableModel) = partial(model).length()
    suspend fun delete(model: DownloadableModel) = access.withLock {
        withContext(Dispatchers.IO) {
            receipt(model).delete()
            ready(model).delete()
            partial(model).delete()
            File(directory, "${model.id}.partial").delete()
        }
    }
}

private fun File.outputStreamOrAppend(append: Boolean) = java.io.FileOutputStream(this, append)

@OptIn(kotlinx.coroutines.InternalCoroutinesApi::class)
internal suspend fun <T> Call.useWhileActive(block: suspend (Call) -> T): T {
    val handle = coroutineContext[Job]?.invokeOnCompletion(onCancelling = true, invokeImmediately = true) {
        if (it != null) cancel()
    }
    try { return block(this) } finally { handle?.dispose() }
}

@OptIn(ExperimentalApi::class)
internal class ResearchInference(private val context: Context, private val store: ResearchModelStore) {
    private companion object { val lock = Mutex() }

    suspend fun <T> run(model: DownloadableModel, saver: Boolean = false, benchmark: Boolean = false, block: suspend (Engine) -> T): T = lock.withLock {
        withContext(Dispatchers.IO) {
            check(store.available(model)) { "Pause other apps or let the device cool before starting research." }
            val file = checkNotNull(store.file(model)) { "Download a model before running research." }
            val threads = if (saver || context.getSystemService(PowerManager::class.java).isPowerSaveMode) 2 else Runtime.getRuntime().availableProcessors().coerceIn(2, 4)
            val previousBenchmark = ExperimentalFlags.enableBenchmark
            ExperimentalFlags.enableBenchmark = benchmark
            try {
                Engine(EngineConfig(modelPath = file.path, backend = Backend.CPU(numOfThreads = threads), maxNumTokens = if (saver) 1024 else 1280,
                    cacheDir = context.cacheDir.path)).use { engine ->
                    engine.initialize()
                    block(engine)
                }
            } finally {
                ExperimentalFlags.enableBenchmark = previousBenchmark
            }
        }
    }

    suspend fun benchmark(model: DownloadableModel): ResearchBenchmark {
        val start = SystemClock.elapsedRealtime()
        return run(model, benchmark = true) { engine ->
            engine.createConversation(ConversationConfig(maxOutputToken = 72)).use { session ->
                val answer = StringBuilder()
                session.sendMessageAsync("Halifax opened a new library on May 3. It has 80 seats. In one sentence, say where and when the library opened and how many seats it has.").collect { answer.append(it.toString()) }
                val facts = listOf(
                    Regex("\\bHalifax\\b", RegexOption.IGNORE_CASE),
                    Regex("\\b(?:May\\s+(?:0?3(?:rd)?|third)|(?:0?3(?:rd)?|third)\\s+(?:of\\s+)?May)\\b", RegexOption.IGNORE_CASE),
                    Regex("\\b(?:80|eighty)\\s+seats\\b", RegexOption.IGNORE_CASE)
                ).count { it.containsMatchIn(answer) }
                val metrics = session.getBenchmarkInfo()
                ResearchBenchmark(metrics.lastDecodeTokensPerSecond, metrics.timeToFirstTokenInSecond,
                    (SystemClock.elapsedRealtime() - start) / 1000.0, facts)
            }
        }
    }

    suspend fun generate(engine: Engine, instructions: String, prompt: String, maxTokens: Int, onText: (String) -> Unit = {}): String {
        val text = StringBuilder()
        val power = context.getSystemService(PowerManager::class.java)
        var nextCheck = 0L
        engine.createConversation(ConversationConfig(
            systemInstruction = Contents.of(instructions),
            samplerConfig = SamplerConfig(topK = 16, topP = .85, temperature = .2),
            maxOutputToken = maxTokens
        )).use { session ->
            session.sendMessageAsync(prompt).collect { message ->
                coroutineContext.ensureActive()
                val now = SystemClock.elapsedRealtime()
                if (Build.VERSION.SDK_INT >= 29 && now >= nextCheck) {
                    nextCheck = now + 1_000
                    if (power.currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE) {
                        session.cancelProcess()
                        error("The device is too warm. Try again once it has cooled.")
                    }
                }
                text.append(message.toString())
                onText(text.toString())
            }
        }
        return text.toString().trim()
    }
}

internal data class ResearchBenchmark(val tokensPerSecond: Double, val firstTokenSeconds: Double, val totalSeconds: Double, val factsMatched: Int)
