package com.example.data.repository

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.CancellationException
import java.util.concurrent.TimeUnit

class NewsRefreshWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result = try {
        val repository = QuickiesRepository(applicationContext)
        repository.fetchLivePublicRssAndCache(force = false)
        repository.fetchLivePublicRssAndCache(force = false, region = com.example.model.NewsRegion.US_NATIONAL)
        repository.selectedNewsRegions().forEach { repository.fetchLivePublicRssAndCache(force = false, region = it) }
        Result.success()
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        Result.retry()
    }

    companion object {
        fun schedule(context: Context, minutes: Long = 60) {
            val refresh = PeriodicWorkRequestBuilder<NewsRefreshWorker>(minutes.coerceIn(15, 1440), TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).setRequiresBatteryNotLow(true).build())
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("quickies-news-refresh", ExistingPeriodicWorkPolicy.UPDATE, refresh)
        }
    }
}
