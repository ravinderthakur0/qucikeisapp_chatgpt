package com.example

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.disk.DiskCache
import com.example.data.repository.NewsRefreshWorker
import android.content.Context

class QuickiesApplication : Application(), ImageLoaderFactory {
    override fun onCreate() {
        super.onCreate()
        NewsRefreshWorker.schedule(this, getSharedPreferences("quickies_beta", Context.MODE_PRIVATE)
            .getLong("background_refresh_minutes", 60))
    }

    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .diskCache {
            DiskCache.Builder().directory(cacheDir.resolve("article_photographs"))
                .maxSizeBytes(com.example.data.repository.QuickiesRepository(this).cachedEditorial().imageCacheMb * 1024 * 1024).build()
        }
        .build()
}
