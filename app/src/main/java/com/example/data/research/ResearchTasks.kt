package com.example.data.research

import android.content.Context
import android.os.SystemClock
import com.example.model.Article
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.UUID

internal data class ResearchRequest(
    val topic: String,
    val article: Article?,
    val archive: List<Article>,
    val model: DownloadableModel,
    val settings: ResearchSettings,
    val prompt: ResearchPrompt,
    val previous: ResearchRecord? = null
)

internal data class RunningResearch(
    val id: String,
    val request: ResearchRequest,
    val startedAt: Long = SystemClock.elapsedRealtime(),
    val progress: ResearchProgress = ResearchProgress("Preparing research"),
    val shortened: Boolean = false
)

internal class ResearchTasks private constructor(context: Context) {
    val store = ResearchStore(context)
    val files = ResearchModelStore(context)
    val inference = ResearchInference(context, files)
    private val analysis = ResearchAnalysis(ResearchDiscovery(context), inference)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val mutableRunning = MutableStateFlow<RunningResearch?>(null)
    val running = mutableRunning.asStateFlow()
    private val mutableRevision = MutableStateFlow(0)
    val revision = mutableRevision.asStateFlow()
    private var operation: Job? = null
    private var answering = false

    suspend fun followUp(record: ResearchRecord, model: DownloadableModel, question: String, onText: (String) -> Unit = {}): ResearchRecord {
        check(operation == null && !answering) { "Wait for the current research to finish." }
        answering = true
        return try {
            analysis.followUp(record, model, question, onText).also { updated ->
                withContext(Dispatchers.IO) { store.save(updated) }
                invalidateHistory()
            }
        } finally {
            answering = false
        }
    }

    fun defaultModel(): DownloadableModel? {
        val selected = researchModels.firstOrNull { it.id == store.selectedModel && files.downloaded(it) }
        return selected?.takeIf(files::available) ?: if (store.selectedModel == null) {
            researchModels.filter(files::downloaded).firstOrNull(files::available)
        } else null
    }

    fun start(request: ResearchRequest) {
        if (operation != null || answering) return
        val task = RunningResearch(UUID.randomUUID().toString(), request)
        mutableRunning.value = task
        operation = scope.launch(start = CoroutineStart.LAZY) {
            val progressDate = System.currentTimeMillis()
            var entry = ResearchRecord(task.id, request.topic, request.article?.id.orEmpty(),
                request.model.id, request.prompt.instructions, progressDate,
                ResearchEvidence(emptyList(), 0, 0, 0, 0), "", status = "Interrupted")
            try {
                withContext(Dispatchers.IO) { store.save(entry) }
                val result = analysis.research(request.model, request.topic, request.article, request.archive,
                    request.settings, request.prompt, request.previous, {}, {},
                    onStage = { stage -> mutableRunning.value = mutableRunning.value?.copy(progress = stage) },
                    shorten = { mutableRunning.value?.shortened == true })
                entry = result.copy(id = task.id, status = "Completed")
            } catch (_: CancellationException) {
                entry = entry.copy(status = "Stopped")
            } catch (error: Exception) {
                entry = entry.copy(status = "Failed", report = error.message?.take(220) ?: "Research could not finish.")
            } catch (_: LinkageError) {
                entry = entry.copy(status = "Failed", report = "The local AI runtime is unavailable on this device.")
            } finally {
                if (entry.status != "Completed") {
                    entry = entry.copy(evidence = entry.evidence.copy(elapsedMs = SystemClock.elapsedRealtime() - task.startedAt))
                }
                try {
                    withContext(kotlinx.coroutines.NonCancellable + Dispatchers.IO) { store.save(entry) }
                } catch (_: java.io.IOException) {
                    // The interrupted entry remains recoverable if the final write fails.
                } finally {
                    operation = null
                    mutableRunning.value = null
                    invalidateHistory()
                }
            }
        }
        operation?.start()
    }

    fun stop() { operation?.cancel() }

    fun replace(request: ResearchRequest) {
        val previous = operation
        previous?.cancel()
        scope.launch {
            previous?.join()
            start(request)
        }
    }

    fun shorten() {
        mutableRunning.value = mutableRunning.value?.copy(shortened = true)
    }

    fun invalidateHistory() { mutableRevision.value += 1 }

    companion object {
        @Volatile private var instance: ResearchTasks? = null

        fun get(context: Context): ResearchTasks = instance ?: synchronized(this) {
            instance ?: ResearchTasks(context.applicationContext).also { instance = it }
        }
    }
}

internal data class ResearchProgress(
    val stage: String,
    val discovered: Int? = null,
    val duplicates: Int? = null,
    val relevant: Int? = null,
    val retrieved: Int? = null,
    val unavailable: Int? = null,
    val publishers: Int? = null,
    val analyzed: Int = 0,
    val totalToAnalyze: Int = 0
)
