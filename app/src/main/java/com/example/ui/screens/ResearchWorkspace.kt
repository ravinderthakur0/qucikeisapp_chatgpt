package com.example.ui.screens

import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Surface
import androidx.compose.runtime.key
import android.content.ClipData
import android.content.ClipboardManager
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.example.data.research.DownloadableModel
import com.example.data.research.ModelDownloadError
import com.example.data.research.ExternalResearchApi
import com.example.data.research.ExternalResearchConfig
import com.example.data.research.ExternalResearchSettings
import androidx.compose.ui.text.input.PasswordVisualTransformation
import com.example.data.research.ResearchAnalysis
import com.example.data.research.ResearchDiscovery
import com.example.data.research.ResearchMode
import com.example.data.research.ResearchPrompt
import com.example.data.research.ResearchRecord
import com.example.data.research.ResearchSettings
import com.example.data.research.researchModels
import com.example.data.research.samplePrompts
import com.example.model.Article
import com.example.ui.components.ExternalAiProviders
import com.example.ui.components.openExternalUrl
import com.example.ui.theme.QuickiesChromeBlack
import com.example.ui.theme.MonochromeContent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.DateFormat
import java.util.Date

private enum class ResearchPage(val title: String) {
    RESEARCH("Intelligence"), SETTINGS("Settings"), MODELS("AI Models"), PROMPTS("Research prompts"), HISTORY("Research history")
}

@Composable
internal fun ResearchWorkspace(
    seed: Article?,
    archiveState: StateFlow<List<Article>>,
    externalProviders: List<String>,
    legacyPrompt: String,
    dark: Boolean,
    adminLimit: Int,
    onClose: () -> Unit
) = MonochromeContent(dark, Modifier.fillMaxSize().background(QuickiesChromeBlack).statusBarsPadding().navigationBarsPadding()) {
    val context = LocalContext.current
    val archive by archiveState.collectAsStateWithLifecycle()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val scope = rememberCoroutineScope()
    val tasks = remember(context) { com.example.data.research.ResearchTasks.get(context) }
    val local = remember(tasks, legacyPrompt) { tasks.store.apply { importLegacyPrompt(legacyPrompt) } }
    val running by tasks.running.collectAsStateWithLifecycle()
    val revision by tasks.revision.collectAsStateWithLifecycle()
    val externalSettings = remember(context) { ExternalResearchSettings(context.applicationContext) }
    val files = tasks.files
    val inference = tasks.inference
    val analysis = remember(context) { ResearchAnalysis(ResearchDiscovery(context.applicationContext), inference) }
    var page by rememberSaveable { mutableStateOf(if (seed != null && tasks.defaultModel() == null && running == null) ResearchPage.MODELS else ResearchPage.RESEARCH) }
    var topic by rememberSaveable(seed?.id) { mutableStateOf(seed?.headline.orEmpty()) }
    var settings by remember { mutableStateOf(local.settings()) }
    var prompts by remember { mutableStateOf(local.prompts()) }
    var promptIndex by rememberSaveable { mutableStateOf(local.defaultPrompt) }
    var current by remember { mutableStateOf<ResearchRecord?>(null) }
    var records by remember { mutableStateOf(emptyList<ResearchRecord>()) }
    var activeModelId by remember { mutableStateOf(local.selectedModel) }
    var wifiOnly by remember { mutableStateOf(local.wifiOnly) }
    var advanced by rememberSaveable { mutableStateOf(false) }
    var skipIntro by rememberSaveable { mutableStateOf(false) }
    var external by rememberSaveable { mutableStateOf(false) }
    var confirmExternal by remember { mutableStateOf(false) }
    var externalEnabled by remember { mutableStateOf(externalSettings.configured()) }
    var endpoint by rememberSaveable { mutableStateOf(externalSettings.metadata().first) }
    var externalModel by rememberSaveable { mutableStateOf(externalSettings.metadata().second) }
    var externalKey by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var error by remember { mutableStateOf("") }
    var stream by remember { mutableStateOf("") }
    var progress by remember { mutableStateOf<Long?>(null) }
    var transferring by remember { mutableStateOf<DownloadableModel?>(null) }
    var transferStage by remember { mutableStateOf("Downloading") }
    var failureDetails by remember { mutableStateOf("") }
    var showErrorReport by remember { mutableStateOf(false) }
    var operation by remember { mutableStateOf<Job?>(null) }
    var deleteHistory by remember { mutableStateOf(false) }
    var question by rememberSaveable { mutableStateOf("") }
    var modelsRevision by remember { mutableStateOf(0) }
    var sort by rememberSaveable { mutableStateOf("Recommended") }
    var defaultModeMenu by remember { mutableStateOf(false) }
    var askEveryTime by remember { mutableStateOf(local.askEveryTime) }
    val recommended = researchModels.firstOrNull { it.id == "qwen3-06b" && files.compatible(it) } ?: researchModels.firstOrNull(files::compatible)
    val installed = remember(modelsRevision) { researchModels.filter(files::downloaded) }
    val active = installed.firstOrNull { it.id == activeModelId && files.available(it) }
        ?: installed.firstOrNull(files::available).takeIf { activeModelId == null }
    val maximum = coverageLimit(active, settings, context.getSystemService(android.os.PowerManager::class.java).isPowerSaveMode, adminLimit)
    var researchId by rememberSaveable { mutableStateOf<String?>(null) }
    val busy = operation != null

    fun start(label: String, action: suspend () -> Unit) {
        if (operation != null) return
        status = label
        error = ""
        failureDetails = ""
        stream = ""
        scope.launch(start = CoroutineStart.LAZY) {
            try {
                action()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: ModelDownloadError) {
                error = failure.message.orEmpty()
                failureDetails = "${failure.code} · ${transferring?.name.orEmpty()}\n${failure.diagnostic}"
            } catch (failure: Exception) {
                error = failure.message?.take(250) ?: "The request could not be completed."
            } catch (_: LinkageError) {
                error = "The local AI runtime is unavailable on this device."
            } finally {
                status = ""
                progress = null
                if (transferring != null) modelsRevision += 1
                transferring = null
                stream = ""
                operation = null
            }
        }.also { job -> operation = job; job.start() }
    }

    fun closeOrBack() {
        if (busy) operation?.cancel()
        else if (page == ResearchPage.PROMPTS) page = ResearchPage.SETTINGS
        else if (page != ResearchPage.RESEARCH) page = ResearchPage.RESEARCH
        else onClose()
    }

    fun download(model: DownloadableModel) {
        start("Downloading ${model.name}…") {
            val network = context.getSystemService(ConnectivityManager::class.java)
            fun wifiConnected() = network.getNetworkCapabilities(network.activeNetwork)
                ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            transferring = model
            progress = files.partialBytes(model)
            transferStage = "Downloading"
            check(!wifiOnly || wifiConnected()) {
                throw ModelDownloadError("MODEL-WIFI", "Connect to Wi-Fi or turn off Wi-Fi-only downloads.", "Wi-Fi-only setting is enabled.")
            }
            files.download(model, canContinue = { !wifiOnly || wifiConnected() }, onStage = { transferStage = it }) { progress = it }
            if (local.selectedModel == null) {
                local.selectedModel = model.id
                activeModelId = model.id
            }
            skipIntro = true
        }
    }

    fun research(update: Boolean = false, useExternal: Boolean = false) {
        val model = if (useExternal) null else active ?: run {
            page = ResearchPage.MODELS; error = "A compatible downloaded model is required."; return
        }
        val old = current.takeIf { update }
        val subject = old?.topic ?: topic.trim()
        if (subject.length < 3) return
        val effectivePrompt = prompts[promptIndex].takeIf { it.instructions.isNotBlank() } ?: samplePrompts[0]
        if (model != null) {
            if (running != null) {
                error = "Research is already running."
                return
            }
            val scoped = settings.copy(mode = ResearchMode.CUSTOM, articleCap = maximum)
            val cached = if (update) null else records.firstOrNull {
                it.status == "Completed" && it.topic.equals(subject, true) &&
                    it.articleId == seed?.id.orEmpty() && it.modelId == model.id &&
                    it.prompt == effectivePrompt.instructions && it.settings == scoped.toString() &&
                    System.currentTimeMillis() - it.date in 0..900_000
            }
            if (cached != null) current = cached else {
                current = null
                tasks.start(com.example.data.research.ResearchRequest(subject, seed, archive, model, scoped, effectivePrompt, old))
                researchId = tasks.running.value?.id
            }
            return
        }
        start("Finding evidence…") {
            val selectedSettings = settings
            val externalApi = if (useExternal) ExternalResearchApi(withContext(Dispatchers.IO) { externalSettings.read() }) else null
            val cached = if (update || useExternal) null else records.firstOrNull {
                it.topic.equals(subject, true) && it.articleId == seed?.id.orEmpty() && it.modelId == model?.id &&
                    it.prompt == effectivePrompt.instructions && it.settings == selectedSettings.toString() &&
                    System.currentTimeMillis() - it.date in 0..900_000
            }
            val record = cached ?: analysis.research(model, subject, seed?.takeIf { old == null || old.articleId == it.id },
                archive, selectedSettings, effectivePrompt, old, { status = it }, { stream = it }, externalApi)
            current = record
            withContext(Dispatchers.IO) { local.save(record) }
            records = withContext(Dispatchers.IO) { local.records() }
        }
    }

    BackHandler(onBack = ::closeOrBack)
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) operation?.cancel()
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    LaunchedEffect(local, revision) {
        records = withContext(Dispatchers.IO) { local.records() }
        records.firstOrNull { it.id == researchId }?.let { current = it }
    }

    if (confirmExternal) AlertDialog(
        onDismissRequest = { confirmExternal = false }, title = { Text("Send evidence to external AI?") },
        text = { Text("Your topic, prompt and selected evidence will be sent to ${externalSettings.metadata().first}. The provider may charge for this request.") },
        confirmButton = { TextButton({ confirmExternal = false; research(useExternal = true) }) { Text("Send and research") } },
        dismissButton = { TextButton({ confirmExternal = false }) { Text("Cancel") } }
    )

    if (deleteHistory) AlertDialog(
        onDismissRequest = { deleteHistory = false }, title = { Text("Delete research history?") },
        text = { Text("This removes local reports, sources, and follow-up conversations.") },
        confirmButton = { TextButton({ deleteHistory = false; start("Deleting…") {
            withContext(Dispatchers.IO) { local.clear() }; tasks.invalidateHistory(); records = emptyList(); current = null
        } }) { Text("Delete history") } },
        dismissButton = { TextButton({ deleteHistory = false }) { Text("Cancel") } }
    )

    if (showErrorReport) AlertDialog(
        onDismissRequest = { showErrorReport = false }, title = { Text("Download error report") },
        text = { Text("$error\n\n$failureDetails") },
        confirmButton = { TextButton({
            context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Quickies download error", "$error\n$failureDetails"))
            showErrorReport = false
        }) { Text("Copy report") } },
        dismissButton = { TextButton({ showErrorReport = false }) { Text("Close") } }
    )
    val pageScroll = key(page) { rememberScrollState() }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = ::closeOrBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Text(page.title, style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
            if (busy) TextButton({ operation?.cancel() }) { Text(if (transferring != null) "Pause" else "Cancel") }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
            listOf(ResearchPage.HISTORY to "History", ResearchPage.SETTINGS to "Settings", ResearchPage.MODELS to "Models")
                .forEach { (destination, label) ->
                    FilterChip(page == destination || (destination == ResearchPage.SETTINGS && page == ResearchPage.PROMPTS),
                        { page = if (page == destination) ResearchPage.RESEARCH else destination },
                        label = { Text(label) }, enabled = !busy)
                }
        }
        if (busy) {
            val download = transferring
            if (download == null) {
                LinearProgressIndicator(Modifier.fillMaxWidth())
                Text(status, Modifier.padding(12.dp))
            } else {
                val fraction = ((progress ?: 0L).toDouble() / download.bytes).toFloat().coerceIn(0f, 1f)
                LinearProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp))
                Text("$transferStage · ${(fraction * 100).toInt()}% · ${(progress ?: 0L) / 1_000_000} of ${download.sizeLabel}",
                    Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
            }
        }
        if (error.isNotBlank()) Surface(color = MaterialTheme.colorScheme.surfaceVariant, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                Text(error)
                if (failureDetails.isNotBlank()) TextButton({ showErrorReport = true }) { Text("Error report") }
            }
        }
        Column(Modifier.weight(1f).verticalScroll(pageScroll).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            when (page) {
                ResearchPage.RESEARCH, ResearchPage.SETTINGS -> {
                    val configuring = page == ResearchPage.SETTINGS
                    if (!configuring) {
                        running?.let { ResearchProgressCard(it, tasks::stop, tasks::shorten) }
                        if (installed.isEmpty() && !skipIntro) {
                            Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surfaceVariant,
                                modifier = Modifier.fillMaxWidth()) {
                                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text("Research on your device", style = MaterialTheme.typography.titleMedium)
                                    Text("Download a free model to get started.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    recommended?.let {
                                        val hasPartial = files.partialBytes(it) > 0
                                        Button({ download(it) }, enabled = !busy) {
                                            Text(if (hasPartial) "Resume ${it.name}" else "Download ${it.name} · ${it.sizeLabel}")
                                        }
                                    }
                                    if (recommended == null) Text("The listed models require a compatible device.")
                                    Row {
                                        TextButton({ page = ResearchPage.MODELS }, enabled = !busy) { Text("Browse models") }
                                        TextButton({ skipIntro = true }, enabled = !busy) { Text("Skip") }
                                    }
                                }
                            }
                        }
                        OutlinedTextField(topic, { topic = it.take(350) }, label = { Text("Research topic") },
                            modifier = Modifier.fillMaxWidth(), enabled = !busy, maxLines = 3)
                    }
                    Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceVariant) {
                        Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text("AI model", style = MaterialTheme.typography.titleMedium)
                            if (installed.isEmpty()) {
                                TextButton({ page = ResearchPage.MODELS }) { Text("Choose a model") }
                            } else {
                                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    installed.forEach { model ->
                                        FilterChip(active?.id == model.id, { activeModelId = model.id },
                                            label = { Text(model.name) }, enabled = !busy && running == null && files.available(model))
                                    }
                                }
                            }
                            HorizontalDivider()
                            ResearchControls(settings, active, maximum, !busy && running == null) { settings = it }
                            HorizontalDivider()
                            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Text("Research prompt", Modifier.weight(1f), style = MaterialTheme.typography.labelLarge)
                                TextButton({ page = ResearchPage.PROMPTS }) { Text("Edit prompts") }
                            }
                            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                prompts.forEachIndexed { index, prompt ->
                                    if (prompt.instructions.isNotBlank()) FilterChip(promptIndex == index, { promptIndex = index },
                                        label = { Text(prompt.name) }, enabled = !busy && running == null)
                                }
                            }
                            TextButton({ advanced = !advanced }) { Text(if (advanced) "Hide advanced settings" else "Advanced settings") }
                            if (advanced) ResearchSettingsControls(settings, !busy && running == null) { settings = it }
                            if (!configuring) Button({ research() },
                                enabled = !busy && running == null && topic.trim().length >= 3 && active != null,
                                modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(8.dp)) { Text("✦ Research") }
                            Box {
                                TextButton({ defaultModeMenu = true }, enabled = !busy && running == null) {
                                    Text(if (askEveryTime) "Research preferences · Ask every time" else "Research preferences · Use defaults")
                                }
                                DropdownMenu(defaultModeMenu, { defaultModeMenu = false }) {
                                    listOf(false to "Save as default", true to "Ask every time").forEach { (ask, label) ->
                                        DropdownMenuItem({ Text(label) }, {
                                            askEveryTime = ask
                                            local.askEveryTime = ask
                                            if (!ask) {
                                                local.saveSettings(settings.copy(mode = ResearchMode.CUSTOM))
                                                local.defaultPrompt = promptIndex
                                                active?.let { local.selectedModel = it.id }
                                            }
                                            defaultModeMenu = false
                                        })
                                    }
                                }
                            }
                        }
                    }
                    if (!configuring) {
                        current?.let { record ->
                            HorizontalDivider()
                            Text(record.topic, style = MaterialTheme.typography.titleLarge)
                            Text("AI-generated research. Check the evidence for important decisions.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                            if (record.status != "Completed") {
                                Text(record.status, style = MaterialTheme.typography.titleSmall)
                                if (record.report.isNotBlank()) Text(record.report)
                                TextButton({ researchId = null; research() }, enabled = !busy && running == null && active != null) { Text("Restart research") }
                                return@let
                            }
                            ResearchReport(record)
                            SourceDetails(record)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                TextButton({ research(update = true) }, enabled = !busy && active != null) { Text("What’s changed?") }
                                if (record.turns.isNotEmpty()) TextButton({
                                    start("Clearing conversation…") {
                                        val cleared = record.copy(turns = emptyList())
                                        withContext(Dispatchers.IO) { local.save(cleared) }
                                        current = cleared
                                    }
                                }, enabled = !busy) { Text("Clear conversation") }
                            }
                            record.turns.forEach { turn ->
                                Text(turn.question, style = MaterialTheme.typography.titleSmall)
                                Text(turn.answer)
                            }
                            OutlinedTextField(question, { question = it.take(600) }, label = { Text("Ask about this news…") },
                                modifier = Modifier.fillMaxWidth(), enabled = !busy)
                            Button({
                                val answerModel = active ?: return@Button
                                val message = question.trim()
                                start("Answering from existing sources…") {
                                    val updated = tasks.followUp(record, answerModel, message) { stream = it }
                                    current = updated
                                    question = ""
                                }
                            }, enabled = !busy && running == null && active != null && question.isNotBlank()) { Text("Ask") }
                        }
                        if (stream.isNotBlank()) Text(stream)
                        TextButton({ external = !external }, enabled = !busy) { Text("Optional external AI") }
                        if (external) {
                            Text("Optional OpenAI-compatible API", style = MaterialTheme.typography.titleMedium)
                            OutlinedTextField(endpoint, { endpoint = it.take(400) }, label = { Text("HTTPS chat completions endpoint") },
                                modifier = Modifier.fillMaxWidth(), enabled = !busy, singleLine = true)
                            OutlinedTextField(externalModel, { externalModel = it.take(120) }, label = { Text("Model identifier") },
                                modifier = Modifier.fillMaxWidth(), enabled = !busy, singleLine = true)
                            OutlinedTextField(externalKey, { externalKey = it.take(600) }, label = { Text("API key") },
                                modifier = Modifier.fillMaxWidth(), enabled = !busy, singleLine = true, visualTransformation = PasswordVisualTransformation())
                            Row {
                                TextButton({ start("Saving API settings…") {
                                    withContext(Dispatchers.IO) { externalSettings.save(ExternalResearchConfig(endpoint, externalModel, externalKey)) }
                                    externalKey = ""; externalEnabled = true
                                } }, enabled = !busy && endpoint.isNotBlank() && externalModel.isNotBlank()) { Text("Save API") }
                                if (externalEnabled) TextButton({ start("Removing API settings…") {
                                    withContext(Dispatchers.IO) { externalSettings.clear() }
                                    endpoint = ""; externalModel = ""; externalKey = ""; externalEnabled = false
                                } }, enabled = !busy) { Text("Remove API") }
                            }
                            if (externalEnabled) TextButton({ confirmExternal = true }, enabled = !busy && topic.trim().length >= 3) {
                                Text("Research using external API")
                            }
                        }
                        if (external && seed != null) ExternalAiProviders(seed, prompts[promptIndex].instructions, "", externalProviders) { external = false }
                        if (external && seed == null) listOf("ChatGPT" to "https://chatgpt.com", "Perplexity" to "https://www.perplexity.ai",
                            "Grok" to "https://grok.com").filter { it.first in externalProviders }.forEach { (name, url) ->
                            TextButton({ openExternalUrl(context, url) }) { Text("Open $name") }
                        }
                    }
                }
                ResearchPage.MODELS -> {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween) {
                        Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf("Recommended", "Size", "Speed", "Sample").forEach { option ->
                                FilterChip(sort == option, { sort = option }, label = { Text(option) }, enabled = !busy)
                            }
                        }
                        FilterChip(wifiOnly, { wifiOnly = !wifiOnly; local.wifiOnly = wifiOnly },
                            label = { Text("Wi-Fi only") }, enabled = !busy)
                    }
                    val measured = remember(modelsRevision) { researchModels.associate { it.id to local.benchmark(it.id) } }
                    val sorted = when (sort) {
                        "Size" -> researchModels.sortedBy { it.bytes }
                        "Speed" -> researchModels.sortedByDescending { measured[it.id]?.tokensPerSecond ?: -1.0 }
                        "Sample" -> researchModels.sortedByDescending { measured[it.id]?.factsMatched ?: -1 }
                        else -> researchModels.sortedByDescending { it == recommended }
                    }
                    sorted.forEach { model ->
                        key(model.id) {
                            var details by rememberSaveable(model.id) { mutableStateOf(false) }
                            val partial = files.partialBytes(model)
                            val compatibility = files.compatible(model)
                            val installedHere = model in installed
                            val defaultHere = local.selectedModel == model.id && installedHere
                            val result = measured[model.id]
                            Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp),
                                color = MaterialTheme.colorScheme.surfaceVariant) {
                                Column(Modifier.padding(horizontal = 10.dp, vertical = 6.dp)) {
                                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                        Column(Modifier.weight(1f)) {
                                            Text(model.name, style = MaterialTheme.typography.titleSmall)
                                            Text("${model.modelTier} · ${model.sizeLabel}" + if (model == recommended) " · Recommended" else "",
                                                style = MaterialTheme.typography.bodySmall)
                                        }
                                        TextButton({
                                            if (installedHere) {
                                                local.selectedModel = model.id
                                                activeModelId = model.id
                                                modelsRevision++
                                            } else download(model)
                                        }, enabled = !busy && running == null && compatibility && !defaultHere) {
                                            Text(when {
                                                defaultHere -> "✓ Default"
                                                installedHere -> "Set default"
                                                partial > 0 -> "Resume"
                                                else -> "Download"
                                            })
                                        }
                                        TextButton({ details = !details }) { Text(if (details) "⌃" else "⌄") }
                                    }
                                    if (!compatibility) Text("Device requirements not met", style = MaterialTheme.typography.bodySmall)
                                    if (result == null) Text("Speed and sample accuracy untested on this phone",
                                        style = MaterialTheme.typography.bodySmall)
                                    else Text(String.format(java.util.Locale.getDefault(), "%.1f tokens/s · Sample facts %d/3",
                                        result.tokensPerSecond, result.factsMatched), style = MaterialTheme.typography.bodySmall)
                                    if (!installedHere && partial > 0 && transferring?.id != model.id) {
                                        val fraction = (partial.toDouble() / model.bytes).toFloat().coerceIn(0f, 1f)
                                        Text("Paused · ${(fraction * 100).toInt()}%", style = MaterialTheme.typography.labelMedium)
                                        LinearProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp))
                                    }
                                    AnimatedVisibility(details) {
                                        Column {
                                            HorizontalDivider(Modifier.padding(vertical = 6.dp))
                                            Text("${model.developer} · ${model.quantization} · ${model.languages}", style = MaterialTheme.typography.bodySmall)
                                            Text("${model.minimumFreeRam / 100_000_000 / 10f} GB estimated free RAM",
                                                style = MaterialTheme.typography.bodySmall)
                                            result?.let {
                                                Text(String.format(java.util.Locale.getDefault(), "%.1fs to first token · %.1fs total",
                                                    it.firstTokenSeconds, it.totalSeconds), style = MaterialTheme.typography.bodySmall)
                                                Text("Sample score counts three facts in one answer.", style = MaterialTheme.typography.labelSmall)
                                            }
                                            Row(Modifier.horizontalScroll(rememberScrollState())) {
                                                if (installedHere) TextButton({
                                                    start("Benchmarking ${model.name}…") {
                                                        local.saveBenchmark(model.id, inference.benchmark(model))
                                                        modelsRevision++
                                                    }
                                                }, enabled = !busy && running == null && compatibility) { Text("Benchmark") }
                                                if (installedHere || partial > 0) TextButton({
                                                    start("Deleting…") {
                                                        files.delete(model)
                                                        if (defaultHere) {
                                                            local.selectedModel = null
                                                            activeModelId = null
                                                        }
                                                        modelsRevision++
                                                    }
                                                }, enabled = !busy && running == null) { Text("Delete") }
                                                TextButton({ openExternalUrl(context, model.url.substringBefore("/resolve/")) }) { Text("Model card") }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                ResearchPage.PROMPTS -> {
                    prompts.forEachIndexed { index, prompt ->
                        var name by remember(prompt) { mutableStateOf(prompt.name) }
                        var instructions by remember(prompt) { mutableStateOf(prompt.instructions) }
                        var editing by rememberSaveable(index) { mutableStateOf(false) }
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(prompt.name.ifBlank { "Custom prompt ${index - 1}" }, style = MaterialTheme.typography.titleSmall)
                                val description = when (index) {
                                    0 -> "Detailed, neutral, evidence-based research"
                                    1 -> "Simple language and essential facts"
                                    else -> "Your research instructions"
                                }
                                Text(description, style = MaterialTheme.typography.bodySmall)
                            }
                            if (prompt.instructions.isNotBlank()) TextButton({
                                local.defaultPrompt = index
                                promptIndex = index
                            }, enabled = promptIndex != index) { Text(if (promptIndex == index) "✓ Default" else "Set default") }
                            TextButton({ editing = !editing }) {
                                Text(if (editing) "Close" else if (prompt.instructions.isBlank()) "Add" else "Edit")
                            }
                        }
                        if (editing) {
                        OutlinedTextField(name, { name = it.take(60) }, label = { Text("Name") }, modifier = Modifier.fillMaxWidth())
                        OutlinedTextField(instructions, { instructions = it.take(3000) }, label = { Text("Instructions") },
                            modifier = Modifier.fillMaxWidth(), minLines = 2)
                        Row {
                            TextButton({
                                local.savePrompt(index, ResearchPrompt(name.trim(), instructions.trim()))
                                prompts = local.prompts()
                                editing = false
                            }, enabled = instructions.isNotBlank()) { Text("Save") }
                            TextButton({
                                local.savePrompt(index, samplePrompts[index]); prompts = local.prompts()
                                if (index >= 2 && promptIndex == index) promptIndex = 0
                                if (index >= 2 && local.defaultPrompt == index) local.defaultPrompt = 0
                            }) { Text(if (index < 2) "Reset" else "Delete") }
                        }
                        }
                        HorizontalDivider()
                    }
                }
                ResearchPage.HISTORY -> {
                    running?.let { activeTask ->
                        TextButton({ researchId = activeTask.id; page = ResearchPage.RESEARCH }) {
                            Text("Running · ${activeTask.request.topic}")
                        }
                    }
                    if (records.isEmpty()) Text("No research saved on this device.")
                    else TextButton({ deleteHistory = true }, enabled = !busy && running == null) { Text("Delete history") }
                    records.filterNot { it.id == running?.id }.forEach { record ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            TextButton({
                                researchId = record.id; current = record; topic = record.topic; page = ResearchPage.RESEARCH
                            }, modifier = Modifier.weight(1f), enabled = !busy) {
                                Column {
                                    Text(record.topic)
                                    val model = researchModels.firstOrNull { it.id == record.modelId }?.name ?: record.modelId
                                    Text("${record.status} · $model", style = MaterialTheme.typography.labelSmall)
                                    Text("${record.evidence.elapsedMs / 1000}s · ${DateFormat.getDateInstance().format(Date(record.date))}",
                                        style = MaterialTheme.typography.labelSmall)
                                }
                            }
                            TextButton({ start("Deleting…") {
                                withContext(Dispatchers.IO) { local.remove(record.id) }
                                tasks.invalidateHistory()
                                if (current?.id == record.id) current = null
                                records = withContext(Dispatchers.IO) { local.records() }
                            } }, enabled = !busy) { Text("Delete") }
                        }
                    }
                }
            }
            Spacer(Modifier.padding(bottom = 8.dp))
        }
    }
}

@Composable
private fun ResearchSettingsControls(settings: ResearchSettings, enabled: Boolean, change: (ResearchSettings) -> Unit) {
    if (settings.mode == ResearchMode.CUSTOM) {
        val durations = mapOf(-1 to "Automatic", 15 to "15 seconds", 30 to "30 seconds", 60 to "1 minute",
            180 to "3 minutes", 0 to "No selected limit")
        ResearchChoice("Duration", settings.seconds, durations.keys.toList(), { durations.getValue(it) }, enabled) {
            change(settings.copy(seconds = it))
        }
    }
    ResearchChoice("Source geography", settings.geography,
        listOf("Automatic", "Canada", "Worldwide", "United States", "United Kingdom", "India", "France"), { it }, enabled) {
        change(settings.copy(geography = it))
    }
    val languages = listOf("English", "French", "Hindi", "Punjabi", "Spanish", "Arabic", "Chinese", "Russian")
    ResearchChoice("Source language", settings.sourceLanguage, listOf("Automatic") + languages, { it }, enabled) {
        change(settings.copy(sourceLanguage = it))
    }
    ResearchChoice("Output language", settings.outputLanguage, listOf("Automatic", "Follow prompt") + languages, { it }, enabled) {
        change(settings.copy(outputLanguage = it))
    }
}

@Composable
private fun <T> ResearchChoice(label: String, value: T, choices: List<T>, name: (T) -> String, enabled: Boolean, onChange: (T) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        TextButton({ expanded = true }, enabled = enabled) { Text("$label · ${name(value)}") }
        DropdownMenu(expanded, { expanded = false }) {
            choices.forEach { choice ->
                DropdownMenuItem({ Text(name(choice)) }, { expanded = false; onChange(choice) })
            }
        }
    }
}

@Composable
internal fun SourceDetails(record: ResearchRecord) {
    val context = LocalContext.current
    val evidence = record.evidence
    var expanded by rememberSaveable(record.id) { mutableStateOf(false) }
    Text("${evidence.discovered} discovered · ${evidence.retrieved} retrieved · ${evidence.independent(record.usedSources)} publishers used · ${evidence.unavailable} unavailable",
        color = MaterialTheme.colorScheme.onSurfaceVariant)
    Text("${researchModels.firstOrNull { it.id == record.modelId }?.name ?: record.modelId} · " +
        "${evidence.elapsedMs / 1000}s · ${DateFormat.getDateTimeInstance().format(Date(record.date))}", color = MaterialTheme.colorScheme.onSurfaceVariant)
    TextButton({ expanded = !expanded }) { Text(if (expanded) "Hide sources" else "Sources (${evidence.sources.size})") }
    if (expanded) {
        evidence.sources.forEachIndexed { index, source ->
            TextButton({ openExternalUrl(context, source.url) }) { Text("[S${index + 1}] ${source.title}") }
            val date = if (source.publication > 0L) DateFormat.getDateInstance().format(Date(source.publication)) else "Publication date unavailable"
            Text("${source.publisher} · $date · ${source.status.label}", color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (source.official) Text("Official statement", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (evidence.sources.any { it.discoveredBy == "Statistics Canada Atom" }) {
            TextButton({ openExternalUrl(context, "https://www.statcan.gc.ca/en/terms-conditions/open-licence") }) {
                Text("Source: Statistics Canada · Open Licence")
            }
        }
        if (evidence.sources.any { it.discoveredBy == "GDELT" }) {
            TextButton({ openExternalUrl(context, "https://www.gdeltproject.org/") }) { Text("Discovery data from the GDELT Project") }
        }
    }
}
