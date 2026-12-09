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
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext

internal data class DownloadableModel(
    val id: String, val name: String, val developer: String, val parameters: String,
    val quantization: String, val bytes: Long, val minimumFreeRam: Long, val languages: String,
    val section: String, val detail: String, val url: String, val sha256: String
) {
    val sizeLabel get() = "${bytes / 1_000_000} MB"
}

internal val researchModels = listOf(
    DownloadableModel(
        "qwen3-06b", "Qwen3 0.6B", "Qwen", "600M", "INT4", 347251840, 1_500_000_000L,
        "English, Chinese; multilingual output varies", "Fastest", "Lower memory · speed and accuracy estimates",
        "https://huggingface.co/litert-community/Qwen3-0.6B-int4/resolve/01d8620f3233a158edc2aa2c84f5d5e3fa0c02c0/qwen3_0.6b_nothink_q4_block32_ekv1280.litertlm",
        "2df6821ec12702dafd33915e7a1adc7c4b053f3672fd9555dfaf3a114c4139"
    )
)

internal class ResearchModelStore(private val context: Context) {
    private val client = OkHttpClient.Builder().connectTimeout(12, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).build()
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
        return Build.VERSION.SDK_INT >= 26 && Process.is64Bit() && Build.SUPPORTED_ABIS.any { it in setOf("arm64-v8a", "x86_64") } &&
            memory.totalMem >= model.minimumFreeRam + 800_000_000L
    }

    fun available(model: DownloadableModel): Boolean {
        val memory = ActivityManager.MemoryInfo().also(context.getSystemService(ActivityManager::class.java)::getMemoryInfo)
        val power = context.getSystemService(PowerManager::class.java)
        return compatible(model) && !memory.lowMemory && memory.availMem >= model.minimumFreeRam &&
            (Build.VERSION.SDK_INT < 29 || power.currentThermalStatus < PowerManager.THERMAL_STATUS_SEVERE)
    }

    suspend fun download(model: DownloadableModel, canContinue: () -> Boolean, progress: (Long) -> Unit) = access.withLock {
        withContext(Dispatchers.IO) {
            check(compatible(model)) { "This device does not meet the model requirements." }
            if (downloaded(model)) return@withContext
            val partial = File(directory, "${model.id}.partial")
            if (partial.length() > model.bytes) partial.delete()
            val offset = partial.length()
            check(directory.usableSpace > (model.bytes - offset) + 32_000_000L) { "Free up storage before downloading." }
            if (offset < model.bytes) {
                val request = Request.Builder().url(model.url).apply {
                    if (offset > 0) header("Range", "bytes=$offset-")
                }.build()
                client.newCall(request).useWhileActive { call ->
                    call.execute().use { response ->
                        check(response.isSuccessful) { "Model download failed. Try again later." }
                        val resume = response.code == 206
                        check(!resume || response.header("Content-Range").orEmpty().startsWith("bytes $offset-")) {
                            "The download server returned an invalid byte range."
                        }
                        var received = if (resume) offset else 0L
                        partial.outputStreamOrAppend(resume).use { output ->
                            val input = checkNotNull(response.body).byteStream()
                            val buffer = ByteArray(64 * 1024)
                            while (true) {
                                coroutineContext.ensureActive()
                                check(canContinue()) { "The connection changed. Resume the download on Wi-Fi." }
                                val count = input.read(buffer)
                                if (count < 0) break
                                received += count
                                check(received <= model.bytes) { "Unexpected model size." }
                                output.write(buffer, 0, count)
                                progress(received)
                            }
                        }
                    }
                }
            }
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
            if (digest.digest().joinToString("") { "%02x".format(it) } != model.sha256) {
                partial.delete()
                error("The model did not pass its integrity check. Download it again.")
            }
            check(partial.renameTo(ready(model))) { "Could not finalize the model download." }
            receipt(model).writeText(model.sha256)
        }
    }

    fun partialBytes(model: DownloadableModel) = File(directory, "${model.id}.partial").length()
    suspend fun delete(model: DownloadableModel) = access.withLock {
        withContext(Dispatchers.IO) {
            receipt(model).delete()
            ready(model).delete()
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
    private val lock = Mutex()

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
                session.sendMessageAsync("Summarize these facts in one sentence: Halifax opened a new library on May 3. It has 80 seats and closes at 7 p.m.").collect {}
                val metrics = session.getBenchmarkInfo()
                ResearchBenchmark(metrics.lastDecodeTokensPerSecond, metrics.timeToFirstTokenInSecond,
                    (SystemClock.elapsedRealtime() - start) / 1000.0)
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

internal data class ResearchBenchmark(val tokensPerSecond: Double, val firstTokenSeconds: Double, val totalSeconds: Double)
