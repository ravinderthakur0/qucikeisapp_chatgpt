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
import androidx.work.WorkInfo
import com.example.diagnostics.Diagnostics
import kotlin.math.abs

internal data class ResearchRequest(
    val topic: String,
    val article: Article?,
    val archive: List<Article>,
    val model: DownloadableModel,
    val settings: ResearchSettings,
    val prompt: ResearchPrompt,
    val previous: ResearchRecord? = null,
    val strength: ResearchStrength = ResearchStrength.HIGH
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
    val downloads = ModelDownloads(context)
    val inference = ResearchInference(context, files)
    private val analysis = ResearchAnalysis(ResearchDiscovery(context), inference)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val mutableRunning = MutableStateFlow<RunningResearch?>(null)
    val running = mutableRunning.asStateFlow()
    private val mutableRevision = MutableStateFlow(0)
    val revision = mutableRevision.asStateFlow()
    private var operation: Job? = null
    private var answering = false
    private val mutableSetup = MutableStateFlow(store.pending())
    private var currentTransfers = emptyList<WorkInfo>()
    val setup = mutableSetup.asStateFlow()

    init {
        scope.launch { downloads.work.collect { currentTransfers = it; completeSetup(it) } }
    }

    fun chooseModel(strength: ResearchStrength): DownloadableModel? {
        val compatible = researchModels.filter(files::compatible)
        val available = compatible.filter(files::available)
        fun closest(models: List<DownloadableModel>) =
            models.minByOrNull { abs(it.parametersMillions - strength.targetParameters) }
        return closest(available.filter(files::readyForInference))
            ?: closest(available.filter(files::downloaded))
            ?: compatible.firstOrNull { it.id == "qwen3-06b" }
            ?: closest(compatible)
    }

    fun prepare(request: ResearchRequest) {
        if (files.readyForInference(request.model)) {
            start(request)
        } else {
            store.savePending(request)
            mutableSetup.value = request
            Diagnostics.ai("ResearchTasks.prepare", "model=${request.model.id} strength=${request.strength.name}")
            downloads.enqueue(request.model, !files.downloaded(request.model))
        }
    }

    private fun completeSetup(work: List<WorkInfo>) {
        val request = mutableSetup.value ?: return
        val transfer = work.forModel(request.model)
        if ((transfer == null || transfer.state == WorkInfo.State.SUCCEEDED) &&
            operation == null && !answering && files.readyForInference(request.model)) {
            clearSetup()
            start(request)
        }
    }

    private fun clearSetup() {
        store.savePending(null)
        mutableSetup.value = null
    }

    fun cancelSetup(request: ResearchRequest) {
        if (mutableSetup.value !== request) return
        clearSetup()
        scope.launch { downloads.cancel(request.model, files) }
    }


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
            completeSetup(currentTransfers)
        }
    }

    fun defaultModel(): DownloadableModel? = researchModels.firstOrNull {
        it.id == store.selectedModel && files.readyForInference(it) && files.available(it)
    } ?: researchModels.firstOrNull { files.readyForInference(it) && files.available(it) }

    fun start(request: ResearchRequest) {
        if (operation != null || answering) return
        val task = RunningResearch(UUID.randomUUID().toString(), request)
        mutableRunning.value = task
        Diagnostics.ai("ResearchTasks.start", "articleId=${request.article?.id} publisher=${request.article?.publisher} strength=${request.strength.name} model=${request.model.id}", task.id)
        Diagnostics.detail("ResearchTasks.article", task.id) { "title=${request.topic} prompt=${request.prompt.instructions}" }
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
                    shorten = { mutableRunning.value?.shortened == true }, operationId = task.id)
                entry = result.copy(id = task.id, status = "Completed")
            } catch (_: CancellationException) {
                entry = entry.copy(status = "Stopped")
            } catch (error: Exception) {
                Diagnostics.ai("ResearchTasks.start", "research failed reason=${error.message}", task.id, error)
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
                    Diagnostics.ai("ResearchTasks.finish", "status=${entry.status} durationMs=${entry.evidence.elapsedMs}", task.id)
                    operation = null
                    mutableRunning.value = null
                    invalidateHistory()
                    completeSetup(currentTransfers)
                }
            }
        }
        operation?.start()
    }

    fun stop() { operation?.cancel() }

    fun replace(request: ResearchRequest) {
        val previous = operation
        clearSetup()
        previous?.cancel()
        scope.launch {
            previous?.join()
            prepare(request)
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
