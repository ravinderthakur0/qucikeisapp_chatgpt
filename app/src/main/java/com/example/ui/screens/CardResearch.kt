package com.example.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.ui.window.Dialog
import androidx.work.WorkInfo
import com.example.data.research.forModel
import com.example.data.research.transferBytes
import com.example.data.research.transferFailure
import com.example.data.research.transferStage
import com.example.diagnostics.Diagnostics
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.example.data.research.ResearchRequest
import com.example.data.research.ResearchTasks
import com.example.data.research.samplePrompts
import com.example.model.Article
import com.example.ui.theme.MonochromeContent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class CardResearchState(
    val visible: Boolean,
    val body: @Composable () -> Unit,
    val open: () -> Unit,
    val selectStrength: () -> Unit
)

@Composable
internal fun rememberCardResearch(article: Article, archive: List<Article>, adminLimit: Int, openWorkspace: () -> Unit): CardResearchState {
    val context = LocalContext.current
    val tasks = remember(context) { ResearchTasks.get(context) }
    val scope = rememberCoroutineScope()
    var visible by rememberSaveable(article.id) { mutableStateOf(false) }
    var missingModel by remember(article.id) { mutableStateOf(false) }
    var conflict by remember(article.id) { mutableStateOf<ResearchRequest?>(null) }
    var showStrength by rememberSaveable { mutableStateOf(false) }
    if (showStrength) Dialog(onDismissRequest = { showStrength = false }) {
        var selected by remember { mutableStateOf(tasks.store.strength) }
        StrengthSelector(selected) { selected = it; tasks.store.strength = it }
    }

    fun start(force: Boolean) = scope.launch {
        val records = withContext(Dispatchers.IO) { tasks.store.records() }
        Diagnostics.ai("CardResearch.open", "article=${article.id} force=$force cacheHit=${records.any { it.articleId == article.id && it.status == "Completed" }}")
        if (!force && (tasks.running.value?.request?.article?.id == article.id ||
                records.any { it.articleId == article.id && it.status == "Completed" })) {
            visible = true
            return@launch
        }
        tasks.setup.value?.takeIf { it.article?.id == article.id && !force }?.let {
            visible = true
            return@launch
        }
        val strength = tasks.store.strength
        val model = tasks.chooseModel(strength)
        if (model == null) {
            visible = true
            missingModel = true
            return@launch
        }
        val prompt = tasks.store.prompts()[tasks.store.defaultPrompt].takeIf { it.instructions.isNotBlank() } ?: samplePrompts[0]
        val request = ResearchRequest(article.headline, article, archive, model, strength.settings(model, adminLimit), prompt, strength = strength)
        if (tasks.running.value != null || tasks.setup.value != null) conflict = request else {
            missingModel = false
            visible = true
            tasks.prepare(request)
        }
    }

    // Keep the body scoped to an opened card so off-screen pages do not read history.
    return CardResearchState(visible || conflict != null, {
        val running by tasks.running.collectAsStateWithLifecycle()
        val setup by tasks.setup.collectAsStateWithLifecycle()
        val revision by tasks.revision.collectAsStateWithLifecycle()
        var completed by remember(article.id) { mutableStateOf<com.example.data.research.ResearchRecord?>(null) }
        var question by rememberSaveable(article.id) { mutableStateOf("") }
        var answering by remember { mutableStateOf(false) }
        var error by remember { mutableStateOf("") }
        LaunchedEffect(article.id, revision) {
            completed = withContext(Dispatchers.IO) { tasks.store.records().firstOrNull { it.articleId == article.id } }
        }
        conflict?.let { request ->
            AlertDialog(
                onDismissRequest = { conflict = null },
                title = { Text("Research already running") },
                text = { Text(running?.request?.topic ?: setup?.topic.orEmpty()) },
                confirmButton = { TextButton({
                    conflict = null
                    visible = true
                    tasks.replace(request)
                }) { Text("Stop and research this article") } },
                dismissButton = {
                    TextButton({ conflict = null }) { Text("Continue current research") }
                    TextButton({ conflict = null; openWorkspace() }) { Text("View running research") }
                }
            )
        }
        val active = running?.takeIf { it.request.article?.id == article.id }
        val installing = setup?.takeIf { it.article?.id == article.id }
        if (visible) {
            Text(article.headline, style = MaterialTheme.typography.titleLarge)
            if (article.publisher.isNotBlank()) Text(article.publisher, style = MaterialTheme.typography.bodySmall)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text("✦ Intelligence", style = MaterialTheme.typography.titleSmall)
                TextButton({ visible = false }) { Text("Original article") }
            }
            when {
                active != null -> ResearchProgressCard(active, tasks::stop, tasks::shorten) { visible = false }
                installing != null -> InlineModelSetup(installing, tasks, onBrowse = { visible = false })
                missingModel -> {
                    Text("Choose a compatible downloaded model to research this article.")
                    TextButton(openWorkspace) { Text("Choose a model") }
                    TextButton({ start(false) }) { Text("Try again") }
                }
                else -> completed?.let { record ->
                    if (record.status == "Completed") {
                        ResearchReport(record)
                        SourceDetails(record)
                        record.turns.forEach { turn ->
                            Text(turn.question, style = MaterialTheme.typography.titleSmall)
                            Text(turn.answer)
                        }
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            OutlinedTextField(question, { question = it.take(600) }, modifier = Modifier.weight(1f),
                                label = { Text("Ask about this news…") }, maxLines = 3, enabled = !answering)
                            TextButton({
                                val model = tasks.defaultModel() ?: return@TextButton
                                val message = question.trim()
                                answering = true
                                error = ""
                                scope.launch {
                                    try {
                                        completed = tasks.followUp(record, model, message)
                                        question = ""
                                    } catch (cancelled: CancellationException) {
                                        throw cancelled
                                    } catch (failure: Exception) {
                                        error = failure.message ?: "Follow-up could not finish."
                                    } finally {
                                        answering = false
                                    }
                                }
                            }, enabled = !answering && running == null && question.isNotBlank()) { Text("Ask") }
                        }
                        if (answering) Text("Answering from existing evidence…")
                        if (error.isNotBlank()) Text(error, color = MaterialTheme.colorScheme.error)
                    } else {
                        Text(record.status, style = MaterialTheme.typography.titleSmall)
                        if (record.report.isNotBlank()) Text(record.report)
                    }
                    TextButton({ start(true) }, enabled = !answering) { Text("Research again") }
                }
            }
        }
    }, { if (visible) visible = false else start(false) }, { showStrength = true })
}

@Composable
internal fun CardResearchBody(state: CardResearchState, dark: Boolean) {
    MonochromeContent(dark, Modifier.fillMaxWidth()) {
        androidx.compose.foundation.layout.Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { state.body() }
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun InlineModelSetup(request: ResearchRequest, tasks: ResearchTasks, onBrowse: () -> Unit) {
    val work by tasks.downloads.work.collectAsStateWithLifecycle(emptyList())
    val model = request.model
    val transfer = work.forModel(model)
    val active = transfer?.state?.isFinished == false
    val failed = transfer?.state == WorkInfo.State.FAILED
    val checking = transfersChecking(transfer) || tasks.files.downloaded(model)
    val bytes = (if (checking) model.bytes else transfer?.transferBytes()?.takeIf { it > 0 }
        ?: tasks.files.partialBytes(model)).coerceIn(0, model.bytes)
    val progress = bytes.toFloat() / model.bytes
    Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceVariant) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Text(when {
                failed -> "Model setup failed"
                checking -> "Checking AI model"
                active -> "Downloading AI model"
                else -> "Model download paused"
            }, style = MaterialTheme.typography.titleMedium)
            Text("${model.displayName()} · ${model.sizeLabel}", style = MaterialTheme.typography.bodySmall)
            val failure = transfer?.transferFailure().orEmpty()
            if (failure.isNotBlank()) Text(failure, style = MaterialTheme.typography.bodySmall)
            if (checking && active) LinearProgressIndicator(Modifier.fillMaxWidth(), color = downloadAccent)
            else LinearProgressIndicator(progress = { progress }, modifier = Modifier.fillMaxWidth(), color = downloadAccent)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("${bytes / 1_000_000} MB / ${model.sizeLabel}", style = MaterialTheme.typography.bodySmall)
                Text("${(progress * 100).toInt()}%", style = MaterialTheme.typography.labelMedium)
            }
            androidx.compose.foundation.layout.FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                TextButton(onBrowse) { Text("Continue browsing") }
                if (active) TextButton({ tasks.downloads.pause(model) }) { Text("Pause") }
                else TextButton({ tasks.downloads.enqueue(model, !tasks.files.downloaded(model)) }) {
                    Text(if (failed) "Retry" else "Resume")
                }
                TextButton({ tasks.cancelSetup(request) }) { Text("Cancel") }
            }
        }
    }
}

private fun transfersChecking(transfer: WorkInfo?) =
    transfer?.transferStage() in setOf("Checking model", "Verifying")
