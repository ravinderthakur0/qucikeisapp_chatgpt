package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.MoreVert
import androidx.compose.material.icons.outlined.PauseCircle
import androidx.compose.material.icons.outlined.PlayCircleOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.work.WorkInfo
import com.example.data.research.DownloadableModel
import com.example.data.research.ModelDownloads
import com.example.data.research.ResearchPrompt
import com.example.data.research.ResearchRecord
import com.example.data.research.ResearchTasks
import com.example.data.research.forModel
import com.example.data.research.researchModels
import com.example.data.research.samplePrompts
import com.example.data.research.transferBytes
import com.example.data.research.transferFailure
import com.example.data.research.transferStage
import com.example.ui.components.openExternalUrl
import com.example.ui.theme.MonochromeContent
import kotlinx.coroutines.launch
import java.text.DateFormat
import java.util.Date

internal val downloadAccent = Color(0xFF008FBE)
private val readyAccent = Color(0xFF278468)

@Composable
internal fun ResearchWorkspace(dark: Boolean, legacyPrompt: String, onClose: () -> Unit) =
    MonochromeContent(dark, Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        val context = LocalContext.current
        val tasks = remember(context) { ResearchTasks.get(context) }
        val store = remember(tasks, legacyPrompt) { tasks.store.apply { importLegacyPrompt(legacyPrompt) } }
        val downloads = tasks.downloads
        val work by downloads.work.collectAsStateWithLifecycle(emptyList())
        var promptsTab by rememberSaveable { mutableStateOf(false) }
        var prompts by remember { mutableStateOf(store.prompts()) }
        var selection by rememberSaveable { mutableStateOf(store.defaultPrompt) }
        var edit by rememberSaveable { mutableStateOf<Int?>(null) }
        var bulk by remember { mutableStateOf(false) }
        val scope = rememberCoroutineScope()
        BackHandler(onBack = onClose)

        val pending = if (bulk) researchModels.filter {
            tasks.files.compatible(it) && !tasks.files.readyForInference(it) && work.forModel(it)?.state?.isFinished != false
        } else emptyList()
        if (bulk) AlertDialog(
            onDismissRequest = { bulk = false },
            title = { Text("Download all compatible models?") },
            text = {
                val bytes = pending.sumOf { if (tasks.files.downloaded(it)) 0L else (it.bytes - tasks.files.partialBytes(it)).coerceAtLeast(0L) }
                Text("${pending.size} models · ${bytes / 1_000_000} MB remaining")
            },
            confirmButton = { TextButton({ pending.forEach { downloads.enqueue(it, !tasks.files.downloaded(it)) }; bulk = false },
                enabled = pending.isNotEmpty()) { Text("Start") } },
            dismissButton = { TextButton({ bulk = false }) { Text("Cancel") } }
        )
        edit?.let { index ->
            var name by rememberSaveable(index) { mutableStateOf(prompts[index].name) }
            var instructions by rememberSaveable(index) { mutableStateOf(prompts[index].instructions) }
            AlertDialog(onDismissRequest = { edit = null }, title = { Text("Edit prompt") }, text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(name, { name = it.take(60) }, label = { Text("Name") }, singleLine = true)
                    OutlinedTextField(instructions, { instructions = it.take(3000) }, label = { Text("Instructions") }, minLines = 3, maxLines = 7)
                    TextButton({
                        store.savePrompt(index, samplePrompts[index])
                        prompts = store.prompts()
                        if (prompts[selection].instructions.isBlank()) { selection = 0; store.defaultPrompt = 0 }
                        edit = null
                    }) { Text(if (index < 2) "Reset" else "Clear prompt") }
                }
            }, confirmButton = { TextButton({
                store.savePrompt(index, ResearchPrompt(name.trim(), instructions.trim()))
                prompts = store.prompts()
                selection = index
                store.defaultPrompt = index
                edit = null
            }, enabled = instructions.isNotBlank()) { Text("Save") } },
                dismissButton = { TextButton({ edit = null }) { Text("Cancel") } })
        }
        Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to Profile") }
                Text("Intelligence", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
            }
            Surface(Modifier.fillMaxWidth().padding(vertical = 6.dp), shape = RoundedCornerShape(16.dp),
                color = MaterialTheme.colorScheme.surfaceVariant) {
                Row(Modifier.padding(4.dp)) {
                    listOf("Models", "Prompts").forEachIndexed { index, label ->
                        val chosen = promptsTab == (index == 1)
                        Surface(Modifier.weight(1f), color = if (chosen) MaterialTheme.colorScheme.surface else Color.Transparent,
                            shape = RoundedCornerShape(12.dp)) {
                            Box(Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                .selectable(chosen, role = Role.Tab) { promptsTab = index == 1 },
                                contentAlignment = Alignment.Center) {
                                Text(label, fontWeight = if (chosen) FontWeight.Bold else FontWeight.Normal)
                            }
                        }
                    }
                }
            }
            if (promptsTab) LazyColumn {
                itemsIndexed(prompts) { index, prompt ->
                    val selected = selection == index
                    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp)
                        .selectable(selected, enabled = prompt.instructions.isNotBlank(), role = Role.RadioButton) {
                            selection = index
                            store.defaultPrompt = index
                    }, verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = selected, onClick = null, modifier = Modifier.padding(start = 2.dp, end = 10.dp))
                        Text(prompt.name.ifBlank { "Custom prompt ${index - 1}" }, Modifier.weight(1f))
                        IconButton({ edit = index }) { Icon(Icons.Outlined.Edit, "Edit prompt") }
                    }
                    HorizontalDivider()
                }
            } else {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically) {
                    Text("${researchModels.size} models", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton({ bulk = true }) { Text("Download all", color = downloadAccent) }
                }
                LazyColumn {
                    itemsIndexed(researchModels, key = { _, model -> model.id }) { index, model ->
                        ModelRow(index + 1, model, work.forModel(model), tasks, downloads) { action ->
                            scope.launch { action() }
                        }
                        HorizontalDivider()
                    }
                }
            }
        }
    }

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun ModelRow(number: Int, model: DownloadableModel, work: WorkInfo?, tasks: ResearchTasks,
    downloads: ModelDownloads, runAction: (suspend () -> Unit) -> Unit) {
    val files = tasks.files
    var options by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var revision by remember { mutableStateOf(0) }
    val installed = remember(work, revision) { files.downloaded(model) }
    val ready = remember(work, revision) { files.readyForInference(model) }
    val compatible = remember(model) { files.compatible(model) }
    val active = work?.state?.isFinished == false
    val bytes = (if (active) work?.transferBytes()?.takeIf { it > 0 } else null) ?: files.partialBytes(model)
    val failure = work?.transferFailure().orEmpty()
    val progress = (bytes.toDouble() / model.bytes).toFloat().coerceIn(0f, 1f)
    val start = { downloads.enqueue(model, !installed) }
    val running by tasks.running.collectAsStateWithLifecycle()
    if (error) AlertDialog(onDismissRequest = { error = false }, title = { Text(model.name) },
        text = { Text(failure.ifBlank { "This device does not meet the model requirements." }) },
        confirmButton = { if (compatible) TextButton({ start(); error = false }) { Text("Retry") } },
        dismissButton = { TextButton({ error = false }) { Text("Close") } })
    if (confirmDelete) AlertDialog(onDismissRequest = { confirmDelete = false }, title = { Text("Delete ${model.name}?") },
        confirmButton = { TextButton({
            confirmDelete = false
            runAction { downloads.cancel(model, files, delete = true); revision++ }
        }) { Text("Delete") } },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Cancel") } })
    Row(Modifier.fillMaxWidth().heightIn(min = 68.dp).combinedClickable(onClick = { options = true },
        onLongClickLabel = "Model actions", onLongClick = { options = true }).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(number.toString().padStart(2, '0'), color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(end = 12.dp), style = MaterialTheme.typography.labelMedium)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(model.displayName(), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            if (active || bytes > 0L) Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (work?.transferStage() == "Checking model" || work?.transferStage() == "Verifying") {
                    Text("Checking model", style = MaterialTheme.typography.bodySmall)
                } else {
                    LinearProgressIndicator(progress = { progress }, modifier = Modifier.weight(1f), color = downloadAccent)
                    Text("${(progress * 100).toInt()}%", style = MaterialTheme.typography.bodySmall)
                }
            } else Text("${model.displayParameters()} · ${model.sizeLabel}", color = MaterialTheme.colorScheme.onSurfaceVariant,
                style = MaterialTheme.typography.bodySmall)
        }
        Box {
            IconButton(onClick = {
                when {
                    active -> downloads.pause(model)
                    failure.isNotBlank() || !compatible -> error = true
                    ready -> options = true
                    else -> start()
                }
            }) {
                val (icon, label) = when {
                    active -> Icons.Outlined.PauseCircle to "Pause"
                    failure.isNotBlank() || !compatible -> Icons.Outlined.ErrorOutline to "Model details"
                    ready -> Icons.Outlined.CheckCircle to "Ready"
                    bytes > 0 -> Icons.Outlined.PlayCircleOutline to "Resume"
                    installed -> Icons.Outlined.CheckCircle to "Verify installed model"
                    else -> Icons.Outlined.Download to "Download"
                }
                Icon(icon, label, tint = if (ready) readyAccent else MaterialTheme.colorScheme.onSurfaceVariant)
            }
            DropdownMenu(options, { options = false }) {
                if (!active && !ready && compatible) DropdownMenuItem({
                    Text(if (installed) "Verify model" else if (bytes > 0) "Resume" else "Download")
                }, { start(); options = false })
                if (active) DropdownMenuItem({ Text("Pause") }, { downloads.pause(model); options = false })
                if (active || bytes > 0L) DropdownMenuItem({ Text("Cancel download") }, {
                    options = false
                    runAction { downloads.cancel(model, files); revision++ }
                })
                if (failure.isNotBlank()) DropdownMenuItem({ Text("Error details") }, { options = false; error = true })
                if (installed) DropdownMenuItem({ Text("Delete model") }, { options = false; confirmDelete = true },
                    enabled = !active && running?.request?.model?.id != model.id)
            }
        }
    }
}

internal fun DownloadableModel.displayParameters(): String =
    if (parametersMillions < 1000) "${parametersMillions}M"
    else "${parametersMillions / 1000.0}B"

internal fun DownloadableModel.displayName(): String =
    name.replace(Regex("\\s+\\d+(?:\\.\\d+)?[BM](?=\\s|$)", RegexOption.IGNORE_CASE), "").replace(" (", " ").removeSuffix(")")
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
