package com.example.diagnostics

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.PowerManager
import android.os.SystemClock
import com.example.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

internal enum class DiagnosticChannel(val title: String) {
    AI("AI Intelligence"), APP("RSS & Application"), RADIO("Radio & Audio")
}

internal object Diagnostics {
    val enabled = BuildConfig.DEVELOPER_DIAGNOSTICS
    private val session = UUID.randomUUID().toString()
    private val ids = AtomicLong()
    private val dropped = AtomicLong()
    private val generations = java.util.concurrent.atomic.AtomicLongArray(DiagnosticChannel.entries.size)
    private val queue = ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, ArrayBlockingQueue(256)) { _, _ ->
        dropped.incrementAndGet()
    }
    private val lock = Any()
    private lateinit var app: Context
    private val preferences get() = app.getSharedPreferences("developer_diagnostics", Context.MODE_PRIVATE)
    private val secret = Regex("(?i)(bearer\\s+|(?:api[_ -]?key|password|authorization|cookie|access[_ -]?token|refresh[_ -]?token|token|secret)\\s*[:=]\\s*)[^\\s,;]+|\\b(?:sk-[A-Za-z0-9_-]{8,}|AIza[A-Za-z0-9_-]{12,}|gh[pousr]_[A-Za-z0-9_]{8,}|eyJ[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+)")
    private val quotedSecrets = Regex("""(?i)["'](?:api[_ -]?key|password|authorization|cookie|access[_ -]?token|refresh[_ -]?token|token|secret)["']\s*:\s*["']([^"'\r\n]*)["']""")
    private val privateKeys = Regex("""-----BEGIN [^-]*PRIVATE KEY-----.*?(?:-----END [^-]*PRIVATE KEY-----|$)""", RegexOption.DOT_MATCHES_ALL)
    private val urls = Regex("https?://[^\\s<>\"]+", RegexOption.IGNORE_CASE)

    fun initialize(context: Context) {
        if (enabled) app = context.applicationContext
    }

    fun id() = "op-${ids.incrementAndGet()}"
    fun recording(channel: DiagnosticChannel) = enabled && ::app.isInitialized && preferences.getBoolean("record_${channel.name}", true)
    fun setRecording(channel: DiagnosticChannel, value: Boolean) = preferences.edit().putBoolean("record_${channel.name}", value).apply()
    fun detailed() = enabled && ::app.isInitialized && preferences.getBoolean("detailed_ai", false)
    fun setDetailed(value: Boolean) = preferences.edit().putBoolean("detailed_ai", value).apply()
    fun limitKiB() = preferences.getInt("limit_kib", 256).coerceIn(128, 384)
    fun setLimitKiB(value: Int) = preferences.edit().putInt("limit_kib", value.coerceIn(128, 384)).apply()

    fun url(value: String): String = runCatching {
        val parsed = Uri.parse(value)
        "${parsed.scheme}://${parsed.host ?: "unknown"}"
    }.getOrDefault("unavailable")

    private fun timestamp(time: Long) = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT).apply {
        timeZone = TimeZone.getTimeZone("UTC")
    }.format(Date(time))

    private fun redact(value: String) = secret.replace(quotedSecrets.replace(privateKeys.replace(urls.replace(value) { url(it.value) }, "[redacted]"), "[redacted]"), "[redacted]")
        .replace('\r', ' ').replace("\n", "\\n").take(12_000)

    fun ai(component: String, event: String, id: String = "-", error: Throwable? = null) =
        event(DiagnosticChannel.AI, component, event, id, error)

    fun detail(component: String, id: String, payload: () -> String) {
        if (detailed() && recording(DiagnosticChannel.AI)) ai(component, payload(), id)
    }

    fun event(channel: DiagnosticChannel, component: String, message: String, id: String = "-", error: Throwable? = null, snapshot: Boolean = false) {
        if (!recording(channel)) return
        val generation = generations.get(channel.ordinal)
        val timestamp = System.currentTimeMillis()
        val elapsed = SystemClock.elapsedRealtime()
        val thread = Thread.currentThread().name
        queue.execute {
            runCatching {
                val detail = if (error == null) "" else
                    " exception=${error.javaClass.name} stack=${error.stackTrace.take(14).joinToString(" <- ")}"
                val line = "${timestamp(timestamp)} elapsedMs=$elapsed session=$session op=$id thread=$thread " +
                    "${if (error == null) "INFO" else "ERROR"} $component " + redact(message + detail +
                    if (snapshot) " ${resources()}" else "")
                synchronized(lock) { if (generations.get(channel.ordinal) == generation) append(channel, line) }
            }
        }
    }

    fun measure(channel: DiagnosticChannel, component: String, message: String, id: String = "-") =
        event(channel, component, message, id, snapshot = true)

    private fun directory() = app.noBackupFilesDir.resolve("developer-diagnostics").apply { mkdirs() }
    private fun file(channel: DiagnosticChannel, generation: Int) = directory().resolve("${channel.name}.$generation.txt")

    private fun append(channel: DiagnosticChannel, line: String) {
        val current = file(channel, 0)
        if (current.length() + line.toByteArray().size > limitKiB() * 1024L / 2L) {
            val previous = file(channel, 1)
            previous.delete()
            if (current.exists() && !current.renameTo(previous)) return
            current.appendText("${timestamp(System.currentTimeMillis())} session=$session INFO Diagnostics rotated; retains two files\n")
        }
        val skipped = dropped.getAndSet(0)
        if (skipped > 0L) current.appendText("${timestamp(System.currentTimeMillis())} session=$session WARN Diagnostics droppedEvents=$skipped\n")
        current.appendText("$line\n")
    }

    suspend fun read(channel: DiagnosticChannel): String = withContext(Dispatchers.IO) {
        synchronized(lock) { readLocked(channel) }
    }

    private fun readLocked(channel: DiagnosticChannel): String =
        listOf(file(channel, 1), file(channel, 0)).filter(File::isFile).joinToString("") { it.readText() }

    suspend fun clear(channel: DiagnosticChannel) = withContext(Dispatchers.IO) {
        synchronized(lock) {
            generations.incrementAndGet(channel.ordinal)
            (0..1).forEach { file(channel, it).delete() }
        }
    }

    suspend fun export(channel: DiagnosticChannel? = null): String = withContext(Dispatchers.IO) {
        synchronized(lock) {
            val version = app.packageManager.getPackageInfo(app.packageName, 0)
            buildString {
                appendLine("Quickies ${version.versionName} build=${BuildConfig.VERSION_CODE} git=${BuildConfig.GIT_COMMIT}")
                appendLine("Device ${Build.MANUFACTURER} ${Build.MODEL} Android=${Build.VERSION.RELEASE} API=${Build.VERSION.SDK_INT} ABI=${Build.SUPPORTED_ABIS.joinToString()}")
                appendLine(resources())
                for (entry in channel?.let(::listOf) ?: DiagnosticChannel.entries) {
                    appendLine("=== ${entry.title} ===")
                    append(readLocked(entry))
                }
            }
        }
    }

    private fun resources(): String {
        val am = app.getSystemService(ActivityManager::class.java)
        val memory = ActivityManager.MemoryInfo().also(am::getMemoryInfo)
        val power = app.getSystemService(PowerManager::class.java)
        val network = app.getSystemService(ConnectivityManager::class.java)
        val caps = network.getNetworkCapabilities(network.activeNetwork)
        val transport = when {
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true -> "wifi"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true -> "mobile"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) == true -> "ethernet"
            else -> "unavailable"
        }
        val battery = app.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        return "ramAvailable=${memory.availMem} ramTotal=${memory.totalMem} processPssKiB=${Debug.getPss()} " +
            "lowMemory=${memory.lowMemory} storageFree=${app.filesDir.usableSpace} processCpuMs=${android.os.Process.getElapsedCpuTime()} " +
            "batteryLevel=${battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: "unavailable"} " +
            "batteryScale=${battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: "unavailable"} " +
            "charging=${battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)?.let { it != 0 } ?: "unavailable"} " +
            "thermal=${if (Build.VERSION.SDK_INT >= 29) power.currentThermalStatus else "unavailable"} " +
            "screenInteractive=${power.isInteractive} powerSave=${power.isPowerSaveMode} network=$transport"
    }
}
