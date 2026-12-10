package com.example.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.example.diagnostics.DiagnosticChannel
import com.example.diagnostics.Diagnostics
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeMuted
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
internal fun DeveloperDiagnostics() {
    if (!Diagnostics.enabled) return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var expanded by rememberSaveable { mutableStateOf(false) }
    var detailed by rememberSaveable { mutableStateOf(Diagnostics.detailed()) }
    var target by rememberSaveable { mutableStateOf<DiagnosticChannel?>(null) }
    var message by remember { mutableStateOf("") }
    var revision by remember { mutableStateOf(0) }
    var limit by remember { mutableStateOf(Diagnostics.limitKiB()) }
    val paused = remember { mutableStateMapOf<DiagnosticChannel, Boolean>() }
    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
        if (uri != null) scope.launch {
            val selected = target
            message = if (runCatching {
                val contents = Diagnostics.export(selected)
                withContext(Dispatchers.IO) {
                    checkNotNull(context.contentResolver.openOutputStream(uri, "wt")).use { it.write(contents.toByteArray()) }
                }
            }.isSuccess) "Saved log file." else "Could not save log file."
        }
    }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        TextButton({ expanded = !expanded }) {
            Text(if (expanded) "Developer Diagnostics ▴" else "Developer Diagnostics ▾", color = QuickiesChromeOnPrimary)
        }
        if (expanded) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("Include full AI prompts, evidence and outputs", Modifier.weight(1f), color = QuickiesChromeOnPrimary)
                Switch(detailed, { detailed = it; Diagnostics.setDetailed(it) })
            }
            TextButton({ limit = if (limit == 384) 128 else limit + 128; Diagnostics.setLimitKiB(limit) }) {
                Text("Retained per log · $limit KiB", color = QuickiesChromeMuted)
            }
            for (channel in DiagnosticChannel.entries) {
                val isPaused = paused[channel] ?: !Diagnostics.recording(channel)
                val preview by produceState(0 to "", channel, revision, isPaused) {
                    do {
                        val retained = Diagnostics.read(channel)
                        val count = retained.count { it == '\n' }
                        val lines = retained.trimEnd().lineSequence().toList().takeLast(120).joinToString("\n")
                        value = count to lines
                        if (!isPaused) delay(2500)
                    } while (!isPaused)
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(channel.title, color = QuickiesChromeOnPrimary, style = MaterialTheme.typography.titleMedium)
                    Text("${preview.first} lines · ${if (isPaused) "Paused" else "Recording"}", color = QuickiesChromeMuted,
                        style = MaterialTheme.typography.bodySmall)
                }
                SelectionContainer {
                    Text(preview.second.ifBlank { "No events recorded." },
                        modifier = Modifier.fillMaxWidth().height(122.dp)
                            .background(Color(0xFF171717), RoundedCornerShape(8.dp))
                            .verticalScroll(rememberScrollState()).padding(8.dp),
                        fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall,
                        color = Color(0xFF8BD6B3))
                }
                FlowRow {
                    TextButton({
                        scope.launch {
                            val log = Diagnostics.export(channel)
                            message = if (runCatching {
                                context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(channel.title, log))
                            }.isSuccess) "Copied retained log." else "Clipboard unavailable. Save as TXT."
                        }
                    }) { Text("Copy all", color = QuickiesChromeOnPrimary) }
                    TextButton({ target = channel; save.launch("quickies-${channel.name.lowercase()}.txt") }) {
                        Text("TXT", color = QuickiesChromeOnPrimary)
                    }
                    TextButton({ Diagnostics.setRecording(channel, isPaused); paused[channel] = !isPaused }) {
                        Text(if (isPaused) "Resume" else "Pause", color = QuickiesChromeOnPrimary)
                    }
                    TextButton({ scope.launch { Diagnostics.clear(channel); revision++ } }) {
                        Text("Clear", color = QuickiesChromeOnPrimary)
                    }
                }
                HorizontalDivider()
            }
            TextButton({ target = null; save.launch("quickies-all-diagnostics.txt") }) {
                Text("Export all logs", color = QuickiesChromeOnPrimary)
            }
            if (message.isNotBlank()) Text(message, color = QuickiesChromeMuted, style = MaterialTheme.typography.bodySmall)
        }
    }
}
