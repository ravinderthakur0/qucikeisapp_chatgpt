package com.example.data.radio

import android.content.Context
import coil.ImageLoader
import coil.disk.DiskCache
import coil.intercept.Interceptor
import coil.request.ErrorResult
import coil.request.ImageRequest
import coil.size.Precision
import com.example.data.rss.stableArticleId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import java.io.IOException
import java.util.concurrent.TimeUnit

internal class RadioLogos(context: Context) {
    private val failures = context.getSharedPreferences("radio_logo_failures", Context.MODE_PRIVATE)
    private val requestLocks = List(32) { Mutex() }
    private val requests = Semaphore(4)

    val loader: ImageLoader = ImageLoader.Builder(context)
        .diskCache { DiskCache.Builder().directory(context.cacheDir.resolve("radio_logos")).maxSizeBytes(50L * 1024 * 1024).build() }
        .okHttpClient {
            OkHttpClient.Builder().callTimeout(10, TimeUnit.SECONDS).followSslRedirects(false)
                .addNetworkInterceptor { chain ->
                    val response = chain.proceed(chain.request())
                    if (response.isSuccessful && response.header("Cache-Control") == null && response.header("Expires") == null) {
                        response.newBuilder().header("Cache-Control", "max-age=604800").build()
                    } else response
                }.build()
        }
        .components {
            add(Interceptor { chain ->
                val request = chain.request
                val url = request.data as? String ?: return@Interceptor chain.proceed(request)
                withContext(Dispatchers.IO) {
                    val key = stableArticleId(url)
                    requestLocks[(key.hashCode() and Int.MAX_VALUE) % requestLocks.size].withLock {
                        val now = System.currentTimeMillis()
                        if (failures.getLong(key, 0L) > now) {
                            ErrorResult(null, request, IOException("Logo temporarily unavailable"))
                        } else {
                            requests.withPermit { chain.proceed(request) }.also {
                                if (it is ErrorResult) recordFailure(key, now)
                            }
                        }
                    }
                }
            })
        }.build()

    fun request(context: Context, url: String): ImageRequest = ImageRequest.Builder(context)
        .data(url).size(96, 96).precision(Precision.EXACT).build()

    @Synchronized
    private fun recordFailure(key: String, now: Long) {
        val edit = failures.edit()
        val entries = failures.all
        if (entries.size >= 256) {
            entries.entries.sortedBy { it.value as? Long ?: 0L }.take(entries.size - 255)
                .forEach { edit.remove(it.key) }
        }
        edit.putLong(key, now + 30 * 60_000L).apply()
    }
}
