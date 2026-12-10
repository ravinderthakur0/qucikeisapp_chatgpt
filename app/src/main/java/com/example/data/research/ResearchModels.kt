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
import java.util.concurrent.ConcurrentHashMap
import com.example.diagnostics.Diagnostics
import com.example.diagnostics.DiagnosticChannel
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
    private val locks = ConcurrentHashMap<String, Mutex>()
    private fun access(model: DownloadableModel) = locks.getOrPut(model.id) { Mutex() }
    private fun ready(model: DownloadableModel) = File(directory, "${model.id}.litertlm")
    private fun receipt(model: DownloadableModel) = File(directory, "${model.id}.verified")
    fun file(model: DownloadableModel): File? = ready(model).takeIf {
        it.length() == model.bytes && runCatching { receipt(model).readText() }.getOrNull() == model.sha256
    }
    fun downloaded(model: DownloadableModel) = file(model) != null
    private fun testedReceipt(model: DownloadableModel) = File(directory, "${model.id}.usable-v1")
    fun readyForInference(model: DownloadableModel): Boolean {
        val file = file(model) ?: return false
        return runCatching { testedReceipt(model).readText() }.getOrNull() == fingerprint(model, file)
    }
    private fun fingerprint(model: DownloadableModel, file: File) =
        "${model.sha256}:${file.lastModified()}:${Build.SUPPORTED_ABIS.firstOrNull()}:${Build.VERSION.SDK_INT}:cpu-litert-0.20.1"
    fun markReady(model: DownloadableModel) {
        val file = checkNotNull(file(model))
        testedReceipt(model).writeText(fingerprint(model, file))
    }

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
        onStage: suspend (String) -> Unit = {}, operationId: String = "-", progress: suspend (Long) -> Unit
    ) = access(model).withLock {
        withContext(Dispatchers.IO) {
            check(compatible(model)) { "This device does not meet the model requirements." }
            if (downloaded(model)) return@withContext
            val partial = partial(model)
            val oldPartial = File(directory, "${model.id}.partial")
            if (!partial.exists() && oldPartial.length() in 1..model.bytes) oldPartial.renameTo(partial)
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
                            Diagnostics.ai("ResearchModelStore.download", "model=${model.id} range=$offset-$end status=${response.code} redirects=${generateSequence(response.priorResponse) { it.priorResponse }.count()}", operationId)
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
                    Diagnostics.ai("ResearchModelStore.download", "model=${model.id} interrupted offset=${partial.length()} retry=$failures reason=${failure.message}", operationId, failure)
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
            Diagnostics.ai("ResearchModelStore.checksum", "model=${model.id} expected=${model.sha256} actual=$actual bytes=${partial.length()} matched=${actual == model.sha256}", operationId)
            if (actual != model.sha256) {
                partial.delete()
                throw ModelDownloadError("MODEL-CHECKSUM", "The downloaded file failed verification. Start a fresh download.",
                    "Expected ${model.sha256}; received $actual")
            }
            check(partial.renameTo(ready(model))) { "Could not finalize the model download." }
            receipt(model).writeText(model.sha256)
        }
    }

    fun partialBytes(model: DownloadableModel) = partial(model).length().takeIf { it > 0 }
        ?: File(directory, "${model.id}.partial").length()
    suspend fun discardPartial(model: DownloadableModel) = access(model).withLock {
        withContext(Dispatchers.IO) { partial(model).delete(); File(directory, "${model.id}.partial").delete() }
    }
    suspend fun delete(model: DownloadableModel) = access(model).withLock {
        withContext(Dispatchers.IO) {
            testedReceipt(model).delete()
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

    suspend fun <T> run(model: DownloadableModel, saver: Boolean = false, operationId: String = "-", block: suspend (Engine) -> T): T = lock.withLock {
        withContext(Dispatchers.IO) {
            check(store.available(model)) { "Pause other apps or let the device cool before starting research." }
            val file = checkNotNull(store.file(model)) { "Download a model before running research." }
            val threads = if (saver || context.getSystemService(PowerManager::class.java).isPowerSaveMode) 2 else Runtime.getRuntime().availableProcessors().coerceIn(2, 4)
            val started = SystemClock.elapsedRealtime()
            Diagnostics.measure(DiagnosticChannel.AI, "ResearchInference.run", "initializing model=${model.id} format=litertlm engine=0.20.1 tokenizer=model-embedded template=model-default backend=CPU threads=$threads context=${if (saver) 1024 else 1280}", operationId)
            try {
                Engine(EngineConfig(modelPath = file.path, backend = Backend.CPU(numOfThreads = threads), maxNumTokens = if (saver) 1024 else 1280,
                    cacheDir = context.cacheDir.path)).use { engine ->
                    engine.initialize()
                    Diagnostics.measure(DiagnosticChannel.AI, "ResearchInference.run", "initialized model=${model.id} durationMs=${SystemClock.elapsedRealtime() - started}", operationId)
                    block(engine)
                }
            } finally {
                Diagnostics.measure(DiagnosticChannel.AI, "ResearchInference.run", "engine scope closed model=${model.id} durationMs=${SystemClock.elapsedRealtime() - started}", operationId)
            }
        }
    }

    suspend fun verify(model: DownloadableModel, operationId: String) {
        if (store.readyForInference(model)) return
        run(model, operationId = operationId) { engine ->
            val text = generate(engine, "Reply using a short sentence.", "Say hello.", 48, operationId = operationId)
            check(text.any(Char::isLetterOrDigit)) { "Text generation returned no readable output." }
        }
        withContext(Dispatchers.IO) { store.markReady(model) }
        Diagnostics.ai("ResearchInference.verify", "model=${model.id} basic text generation succeeded", operationId)
    }

    suspend fun generate(engine: Engine, instructions: String, prompt: String, maxTokens: Int, operationId: String = "-", onText: (String) -> Unit = {}): String {
        val text = StringBuilder()
        val started = SystemClock.elapsedRealtime()
        var first = -1L
        Diagnostics.ai("ResearchInference.generate", "started inputChars=${prompt.length} systemChars=${instructions.length} maxOutputTokens=$maxTokens", operationId)
        Diagnostics.detail("ResearchInference.generate.input", operationId) { "system=$instructions input=$prompt" }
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
                if (first < 0) first = now - started
                text.append(message.toString())
                onText(text.toString())
            }
        }
        Diagnostics.ai("ResearchInference.generate", "completed outputChars=${text.length} firstTokenMs=$first durationMs=${SystemClock.elapsedRealtime() - started} tokenCounts=unavailable", operationId)
        Diagnostics.detail("ResearchInference.generate.output", operationId) { text.toString() }
        return text.toString().trim()
    }
}
