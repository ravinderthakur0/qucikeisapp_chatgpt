package com.example.data.research

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import com.example.diagnostics.Diagnostics
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.IOException
import java.util.concurrent.TimeUnit

internal class ModelDownloads(context: Context) {
    private val manager = WorkManager.getInstance(context.applicationContext)
    val work = manager.getWorkInfosByTagFlow(TAG)

    fun enqueue(model: DownloadableModel, needsNetwork: Boolean = true) {
        val request = OneTimeWorkRequestBuilder<ModelDownloadWorker>()
            .setConstraints(Constraints.Builder().setRequiredNetworkType(if (needsNetwork) NetworkType.CONNECTED else NetworkType.NOT_REQUIRED).build())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 20, TimeUnit.SECONDS)
            .setInputData(workDataOf(MODEL to model.id))
            .addTag(TAG)
            .addTag("$MODEL:${model.id}")
            .addTag("order:${System.currentTimeMillis()}")
            .build()
        manager.enqueueUniqueWork("$TAG/${model.id}", ExistingWorkPolicy.KEEP, request)
        Diagnostics.ai("ModelDownloads.enqueue", "model=${model.id} work=${request.id}", request.id.toString())
    }

    fun pause(model: DownloadableModel) {
        Diagnostics.ai("ModelDownloads.pause", "model=${model.id}")
        manager.cancelUniqueWork("$TAG/${model.id}")
    }

    suspend fun cancel(model: DownloadableModel, files: ResearchModelStore, delete: Boolean = false) {
        Diagnostics.ai("ModelDownloads.cancel", "model=${model.id} delete=$delete")
        withContext(Dispatchers.IO) { manager.cancelUniqueWork("$TAG/${model.id}").result.get() }
        if (delete) files.delete(model) else files.discardPartial(model)
    }

    companion object {
        const val TAG = "quickies-model-transfer"
        const val MODEL = "model"
    }
}

internal fun List<WorkInfo>.forModel(model: DownloadableModel): WorkInfo? =
    filter { "${ModelDownloads.MODEL}:${model.id}" in it.tags }.maxWithOrNull(
        compareBy<WorkInfo> { !it.state.isFinished }.thenBy {
            it.tags.firstOrNull { tag -> tag.startsWith("order:") }?.substringAfter(':')?.toLongOrNull() ?: 0L
        }
    )

internal fun WorkInfo.transferBytes() = progress.getLong("bytes", 0L)
internal fun WorkInfo.transferStage() = progress.getString("stage").orEmpty()
internal fun WorkInfo.transferFailure() = outputData.getString("reason").orEmpty()

class ModelDownloadWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result = transfers.withPermit {
        val model = researchModels.firstOrNull { it.id == inputData.getString(ModelDownloads.MODEL) }
            ?: return@withPermit Result.failure()
        val tasks = ResearchTasks.get(applicationContext)
        val files = tasks.files
        val op = id.toString()
        val started = SystemClock.elapsedRealtime()
        var bytes = files.partialBytes(model)
        val initialBytes = if (files.downloaded(model)) model.bytes else bytes
        var stage = "Downloading"
        var previousUpdate = 0L
        var foreground = false
        Diagnostics.measure(com.example.diagnostics.DiagnosticChannel.AI, "ModelDownloadWorker.doWork",
            "start model=${model.id} parameters=${model.parameters} quantization=${model.quantization} expected=${model.bytes} offset=$bytes url=${Diagnostics.url(model.url)} attempt=$runAttemptCount", op)
        if (!files.compatible(model)) return@withPermit Result.failure(workDataOf("reason" to "Architecture or device RAM is unsupported."))
        try {
            setProgress(workDataOf("bytes" to bytes, "stage" to stage))
            try {
                setForeground(notification(model, bytes))
                foreground = true
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: IllegalStateException) {
                Diagnostics.ai("ModelDownloadWorker.foreground", "foreground unavailable; system time limits apply", op, failure)
            }
            files.download(model, canContinue = { true }, onStage = {
                stage = it
                setProgress(workDataOf("bytes" to bytes, "stage" to stage))
            }, operationId = op) {
                bytes = it
                val now = SystemClock.elapsedRealtime()
                if (now - previousUpdate >= 600) {
                    setProgress(workDataOf("bytes" to bytes, "stage" to stage))
                    if (foreground) (applicationContext.getSystemService(NotificationManager::class.java))
                        .notify(notificationId(model), notification(model, bytes).notification)
                    previousUpdate = now
                }
            }
            val transferMs = (SystemClock.elapsedRealtime() - started).coerceAtLeast(1L)
            Diagnostics.ai("ModelDownloadWorker.download", "bytes=${model.bytes} transferred=${(model.bytes - initialBytes).coerceAtLeast(0L)} elapsedMs=$transferMs averageBytesPerSecond=${(model.bytes - initialBytes).coerceAtLeast(0L) * 1000 / transferMs}", op)
            setProgress(workDataOf("bytes" to model.bytes, "stage" to "Checking model"))
            withTimeout(120_000) { tasks.inference.verify(model, op) }
            Diagnostics.ai("ModelDownloadWorker.doWork", "ready model=${model.id} bytes=${model.bytes} durationMs=${SystemClock.elapsedRealtime() - started}", op)
            Result.success()
        } catch (timeout: kotlinx.coroutines.TimeoutCancellationException) {
            Diagnostics.ai("ModelDownloadWorker.doWork", "model verification timed out", op, timeout)
            Result.failure(workDataOf("reason" to "Model verification timed out. Try again or choose a smaller model."))
        } catch (cancelled: CancellationException) {
            Diagnostics.ai("ModelDownloadWorker.doWork", "work interrupted bytes=$bytes stage=$stage", op)
            throw cancelled
        } catch (failure: Exception) {
            val reason = failure.message.orEmpty().take(500).ifBlank { failure.javaClass.simpleName }
            Diagnostics.ai("ModelDownloadWorker.doWork", "model=${model.id} bytes=$bytes stage=$stage reason=$reason", op, failure)
            if ((failure is IOException || (failure is ModelDownloadError && failure.code == "MODEL-NETWORK")) && runAttemptCount < 5) {
                Result.retry()
            } else Result.failure(workDataOf("reason" to reason))
        } catch (failure: LinkageError) {
            Diagnostics.ai("ModelDownloadWorker.doWork", "native engine unavailable", op, failure)
            Result.failure(workDataOf("reason" to "Native engine unavailable (${failure.javaClass.simpleName})."))
        }
    }

    private fun notificationId(model: DownloadableModel) = 6300 + researchModels.indexOf(model)

    private fun notification(model: DownloadableModel, bytes: Long): ForegroundInfo {
        val manager = applicationContext.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel("model_downloads", "AI model downloads", NotificationManager.IMPORTANCE_LOW))
        }
        val notification = NotificationCompat.Builder(applicationContext, "model_downloads")
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(model.name)
            .setContentText(if (bytes >= model.bytes) "Checking model" else "Downloading model")
            .setProgress(100, (100L * bytes / model.bytes).toInt().coerceIn(0, 100), false)
            .setOngoing(true).setOnlyAlertOnce(true).build()
        return if (Build.VERSION.SDK_INT >= 29) ForegroundInfo(notificationId(model), notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else ForegroundInfo(notificationId(model), notification)
    }

    private companion object { val transfers = Semaphore(2) }
}
