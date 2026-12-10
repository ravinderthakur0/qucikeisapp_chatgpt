package com.example.ui.screens

import android.os.SystemClock
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.research.ResearchRecord
import com.example.data.research.RunningResearch
import com.example.ui.components.AnalysisText
import kotlinx.coroutines.delay

@Composable
internal fun ResearchProgressCard(task: RunningResearch, stop: () -> Unit, shorten: () -> Unit, browse: () -> Unit) {
    val seconds by produceState(0L, task.id) {
        while (true) {
            value = (SystemClock.elapsedRealtime() - task.startedAt) / 1000
            delay(500)
        }
    }
    val progress = task.progress
    Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceVariant) {
        Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("Researching", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                Text("%02d:%02d".format(seconds / 60, seconds % 60), style = MaterialTheme.typography.labelMedium)
            }
            HorizontalDivider()
            progress.discovered?.let { Text("✓ $it sources discovered", style = MaterialTheme.typography.bodySmall) }
            progress.duplicates?.let { Text("✓ $it duplicates removed", style = MaterialTheme.typography.bodySmall) }
            progress.relevant?.let { Text("$it relevant sources", style = MaterialTheme.typography.bodySmall) }
            if (progress.retrieved != null) {
                Text("${progress.retrieved} retrieved · ${progress.unavailable} unavailable", style = MaterialTheme.typography.bodySmall)
            }
            progress.publishers?.let { Text("$it publishers selected", style = MaterialTheme.typography.bodySmall) }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(progress.stage, Modifier.weight(1f), fontWeight = FontWeight.SemiBold)
            }
            if (progress.stage == "Comparing sources" && progress.totalToAnalyze > 0) {
                Text("Analyzed ${progress.analyzed} of ${progress.totalToAnalyze} articles", style = MaterialTheme.typography.bodySmall)
                LinearProgressIndicator(progress = { progress.analyzed.toFloat() / progress.totalToAnalyze }, modifier = Modifier.fillMaxWidth(), color = downloadAccent)
            } else {
                LinearProgressIndicator(Modifier.fillMaxWidth(), color = downloadAccent)
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                TextButton(browse, Modifier.weight(1f)) { Text("Continue browsing") }
                if (!task.shortened && progress.stage != "Generating your report") TextButton(shorten) { Text("Skip") }
                TextButton(stop) { Text("Stop", color = MaterialTheme.colorScheme.error) }
            }
        }
    }
}

@Composable
internal fun ResearchReport(record: ResearchRecord) {
    if (record.limited) Text("Limited research · some optional checks were skipped", style = MaterialTheme.typography.labelMedium)
    val sections = rememberReportSections(record.report)
    sections.forEach { (heading, body) ->
        val tone = when {
            heading.contains("support", true) -> Color(0xFF507AC4)
            heading.contains("concern", true) || heading.contains("opposing", true) -> Color(0xFFD76F76)
            heading.contains("uncertain", true) || heading.contains("unverified", true) || heading.contains("unconfirmed", true) -> MaterialTheme.colorScheme.onSurfaceVariant
            heading.contains("confirmed", true) || heading.contains("verified facts", true) -> Color(0xFF50A986)
            else -> null
        }
        val content: @Composable () -> Unit = {
            if (heading.isNotBlank()) Text(heading, style = MaterialTheme.typography.titleSmall)
            if (body.isNotBlank()) AnalysisText(body)
        }
        if (tone == null) content() else Surface(
            Modifier.fillMaxWidth(), color = tone.copy(alpha = .13f), shape = RoundedCornerShape(8.dp),
            contentColor = MaterialTheme.colorScheme.onSurface
        ) { Column(Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) { content() } }
    }
}

@Composable
private fun rememberReportSections(report: String): List<Pair<String, String>> = androidx.compose.runtime.remember(report) {
    buildList {
        var heading = ""
        val body = StringBuilder()
        report.lineSequence().forEach { line ->
            val trimmed = line.trim()
            if (trimmed.startsWith("#") || (trimmed.startsWith("**") && trimmed.endsWith("**") && trimmed.length < 90)) {
                if (heading.isNotBlank() || body.isNotBlank()) add(heading to body.toString().trim())
                heading = trimmed.trim('#', '*', ' ')
                body.clear()
            } else body.appendLine(line)
        }
        if (heading.isNotBlank() || body.isNotBlank()) add(heading to body.toString().trim())
    }
}
