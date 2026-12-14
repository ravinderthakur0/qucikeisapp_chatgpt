package com.example

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.disk.DiskCache
import com.example.data.radio.RadioLogos
import com.example.audio.AudioDirectory
import com.example.audio.AudioFavorites
import android.content.Context
import androidx.work.WorkManager
import com.example.data.repository.NewsRefreshWorker
import com.example.data.repository.QuickiesRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import android.util.AtomicFile

class QuickiesApplication : Application(), ImageLoaderFactory {
    internal val radioLogos by lazy { RadioLogos(this) }
    internal val audioDirectory by lazy { AudioDirectory(this) }
    internal val audioFavorites by lazy { AudioFavorites(this) }

    override fun onCreate() {
        super.onCreate()
        com.example.diagnostics.AppDiagnostics.install(this)
        val work = WorkManager.getInstance(this)
        NewsRefreshWorker.schedule(this, QuickiesRepository(this).cachedEditorial().backgroundRefreshMinutes)
        work.cancelAllWorkByTag("quickies-model-transfer")
        CoroutineScope(Dispatchers.IO).launch { clearRetiredResearch() }
    }

    private fun clearRetiredResearch() {
        noBackupFilesDir.resolve("research-models").deleteRecursively()
        AtomicFile(noBackupFilesDir.resolve("local-research.json")).delete()
        noBackupFilesDir.resolve("local-research.json.bak").delete()
        deleteSharedPreferences("local_research_preferences")
        deleteSharedPreferences("external_research_api")
        val reader = getSharedPreferences("quickies_beta", Context.MODE_PRIVATE)
        val obsolete = reader.all.keys.filter { it.startsWith("analysis_") || it.startsWith("confirmed_ai_usage_") }
        if (obsolete.isNotEmpty()) reader.edit().apply { obsolete.forEach { remove(it) } }.apply()
        val logs = noBackupFilesDir.resolve("developer-diagnostics")
        logs.resolve("AI.0.txt").delete()
        logs.resolve("AI.1.txt").delete()
        getSharedPreferences("developer_diagnostics", Context.MODE_PRIVATE).edit()
            .remove("record_AI").remove("detailed_ai").apply()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        val id = com.example.diagnostics.Diagnostics.id()
        com.example.diagnostics.DiagnosticChannel.entries.forEach {
            com.example.diagnostics.Diagnostics.measure(it, "QuickiesApplication.onTrimMemory", "level=$level", id)
        }
    }

    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .diskCache {
            DiskCache.Builder().directory(cacheDir.resolve("article_photographs"))
                .maxSizeBytes(com.example.data.repository.QuickiesRepository(this).cachedEditorial().imageCacheMb * 1024 * 1024).build()
        }
        .build()
}
