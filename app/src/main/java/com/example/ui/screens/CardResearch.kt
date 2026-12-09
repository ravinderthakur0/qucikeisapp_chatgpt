package com.example.ui.screens

import androidx.compose.foundation.layout.Arrangement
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
    val open: () -> Unit
)

@Composable
internal fun rememberCardResearch(article: Article, archive: List<Article>, adminLimit: Int, openWorkspace: () -> Unit): CardResearchState {
    val context = LocalContext.current
    val tasks = remember(context) { ResearchTasks.get(context) }
    val scope = rememberCoroutineScope()
    var visible by rememberSaveable(article.id) { mutableStateOf(false) }
    var missingModel by remember(article.id) { mutableStateOf(false) }
    var conflict by remember(article.id) { mutableStateOf<ResearchRequest?>(null) }

    fun start(force: Boolean) = scope.launch {
        val records = withContext(Dispatchers.IO) { tasks.store.records() }
        if (!force && (tasks.running.value?.request?.article?.id == article.id ||
                records.any { it.articleId == article.id && it.status == "Completed" })) {
            visible = true
            return@launch
        }
        if (tasks.store.askEveryTime) {
            openWorkspace()
            return@launch
        }
        val model = tasks.defaultModel()
        if (model == null) {
            visible = true
            missingModel = true
            return@launch
        }
        val settings = tasks.store.settings()
        val prompt = tasks.store.prompts()[tasks.store.defaultPrompt].takeIf { it.instructions.isNotBlank() } ?: samplePrompts[0]
        val request = ResearchRequest(article.headline, article, archive, model,
            settings.copy(articleCap = coverageLimit(model, settings, context.getSystemService(android.os.PowerManager::class.java).isPowerSaveMode, adminLimit)), prompt)
        if (tasks.running.value != null) conflict = request else {
            missingModel = false
            visible = true
            tasks.start(request)
        }
    }

    // Keep the body scoped to an opened card so off-screen pages do not read history.
    return CardResearchState(visible || conflict != null, {
        val running by tasks.running.collectAsStateWithLifecycle()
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
                text = { Text(running?.request?.topic.orEmpty()) },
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
        if (visible) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text("✦ Intelligence", style = MaterialTheme.typography.titleSmall)
                TextButton({ visible = false }) { Text("Original article") }
            }
            when {
                active != null -> ResearchProgressCard(active, tasks::stop, tasks::shorten)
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
    }, { if (visible) visible = false else start(false) })
}

@Composable
internal fun CardResearchBody(state: CardResearchState, dark: Boolean) {
    MonochromeContent(dark, Modifier.fillMaxWidth()) {
        androidx.compose.foundation.layout.Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { state.body() }
    }
}
