package com.example.ui.screens

import android.os.SystemClock
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.research.DownloadableModel
import com.example.data.research.ResearchMode
import com.example.data.research.ResearchRecord
import com.example.data.research.ResearchSettings
import com.example.data.research.RunningResearch
import com.example.ui.components.AnalysisText
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

internal val DownloadableModel.friendlyModel: String
    get() {
        val tier = when {
            parametersMillions < 1_000 -> "Lite"
            parametersMillions < 2_500 -> "Pro"
            parametersMillions < 5_000 -> "Ultra"
            else -> "Max"
        }
        val variant = when {
            tier == "Lite" && id == "qwen3-06b" -> ""
            else -> name.substringAfter(' ', name).takeLast(25)
        }
        return "Quickies $tier" + variant.takeIf(String::isNotBlank)?.let { " · $it" }.orEmpty()
    }

private val searchPeriods = listOf(1, 3, 7, 30, 90, 180, 365, 0)
private val periodLabels = listOf("24 hours", "3 days", "7 days", "30 days", "3 months", "6 months", "1 year", "Maximum")
private val depthLabels = listOf("Simple", "Quick", "Balanced", "Detailed", "Deep research")
private val depthLengths = listOf("Simple", "Short", "Medium", "Detailed", "Deep")
private val effortColors = listOf(Color(0xFF32AA80), Color(0xFFD1A72F), Color(0xFFE68C36), Color(0xFFE65E77), Color(0xFF9E75E7))
private val effortLabels = listOf("Very fast", "Fast", "Moderate", "High", "Maximum")

internal fun coverageLimit(model: DownloadableModel?, settings: ResearchSettings, lowPower: Boolean, adminLimit: Int): Int {
    if (lowPower || settings.batterySaver || settings.seconds in 1..15) return 5
    return when {
        (model?.parametersMillions ?: 600) < 1_000 -> 12
        (model?.parametersMillions ?: 0) < 2_500 -> 20
        (model?.parametersMillions ?: 0) < 5_000 -> 30
        else -> 40
    }.coerceAtMost(adminLimit.coerceIn(5, 50))
}

@Composable
internal fun ResearchControls(
    settings: ResearchSettings,
    model: DownloadableModel?,
    maximum: Int,
    enabled: Boolean,
    change: (ResearchSettings) -> Unit
) {
    val count = settings.count.coerceIn(5, maximum)
    val period = searchPeriods.indexOf(settings.historyDays).takeIf { it >= 0 } ?: 2
    val depth = depthLengths.indexOf(settings.length).takeIf { it >= 0 } ?: 2

    SettingSlider("News coverage", if (count == maximum) "Maximum ($count)" else "$count articles",
        count - 5, maximum - 5, enabled) { change(settings.copy(mode = ResearchMode.CUSTOM, count = it + 5)) }
    SettingSlider("Search period", periodLabels[period], period, searchPeriods.lastIndex, enabled) {
        change(settings.copy(mode = ResearchMode.CUSTOM, historyDays = searchPeriods[it]))
    }
    SettingSlider("Research complexity", depthLabels[depth], depth, depthLabels.lastIndex, enabled) {
        change(settings.copy(mode = ResearchMode.CUSTOM, length = depthLengths[it]))
    }
    HorizontalDivider()
    val workload = ((count - 5) * .42f + period * .65f + depth * 1.9f +
        ((model?.parametersMillions ?: 600) / 1_000f).coerceAtMost(6f) + 3).roundToInt().coerceIn(1, 28)
    val level = ((workload - 1) * 5 / 28).coerceIn(0, 4)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text("Processing effort", style = MaterialTheme.typography.labelMedium)
        Text(effortLabels[level], style = MaterialTheme.typography.labelMedium)
    }
    Row(Modifier.fillMaxWidth().padding(vertical = 5.dp), horizontalArrangement = Arrangement.SpaceBetween) {
        repeat(28) { index ->
            val color by animateColorAsState(
                if (index < workload) effortColors[(index * 5 / 28).coerceAtMost(4)]
                else MaterialTheme.colorScheme.onSurface.copy(alpha = .12f),
                animationSpec = tween(180), label = "Workload"
            )
            Box(Modifier.size(6.dp).background(color, CircleShape))
        }
    }
}

@Composable
private fun SettingSlider(
    heading: String, value: String, index: Int, maximum: Int, enabled: Boolean, select: (Int) -> Unit
) {
    Column {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(heading, style = MaterialTheme.typography.labelLarge)
            Text(value, style = MaterialTheme.typography.labelLarge)
        }
        Slider(index.toFloat(), { select(it.roundToInt()) }, enabled = enabled && maximum > 0,
            modifier = Modifier.semantics { contentDescription = heading },
            valueRange = 0f..maximum.coerceAtLeast(1).toFloat(), steps = (maximum - 1).coerceAtLeast(0))
    }
}

@Composable
internal fun ResearchProgressCard(task: RunningResearch, stop: () -> Unit, shorten: () -> Unit) {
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
                Text(task.request.model.friendlyModel, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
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
                if (!task.shortened && progress.stage != "Generating your report") TextButton(shorten) { Text("Skip") }
            }
            if (progress.stage == "Comparing sources" && progress.totalToAnalyze > 0) {
                Text("Analyzed ${progress.analyzed} of ${progress.totalToAnalyze} articles", style = MaterialTheme.typography.bodySmall)
                LinearProgressIndicator(progress = { progress.analyzed.toFloat() / progress.totalToAnalyze }, modifier = Modifier.fillMaxWidth())
            } else {
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                TextButton(stop) { Text("Stop", color = MaterialTheme.colorScheme.error) }
                Text("Continue browsing", style = MaterialTheme.typography.labelMedium)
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

@Composable
internal fun ModelRating(label: String, count: Int, tint: Color) {
    Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.semantics { contentDescription = if (count == 0) "$label: untested" else "$label: $count of 5, estimated" }) {
        Text(label, style = MaterialTheme.typography.labelSmall)
        repeat(5) { index ->
            Box(Modifier.size(5.dp).background(if (index < count) tint else MaterialTheme.colorScheme.onSurface.copy(alpha = .15f), CircleShape))
        }
    }
}

@Composable
internal fun ModelRadar(speed: Int, efficiency: Int) {
    val tint = MaterialTheme.colorScheme.primary
    val grid = MaterialTheme.colorScheme.outlineVariant
    Canvas(Modifier.size(84.dp).semantics { contentDescription = "Radar. Speed and efficiency estimated. Accuracy, research and reasoning untested." }) {
        val radius = size.minDimension * .42f
        fun point(axis: Int, ratio: Float): Offset {
            val angle = -PI / 2 + axis * 2 * PI / 5
            return center + Offset((cos(angle) * radius * ratio).toFloat(), (sin(angle) * radius * ratio).toFloat())
        }
        for (ring in 1..5) {
            val path = Path()
            for (i in 0..4) {
                val p = point(i, ring / 5f)
                if (i == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
            }
            path.close()
            drawPath(path, grid, style = Stroke(1.dp.toPx()))
        }
        for (i in 0..4) drawLine(grid, center, point(i, 1f))
        drawCircle(tint, 3.dp.toPx(), point(0, speed / 5f))
        drawCircle(tint, 3.dp.toPx(), point(4, efficiency / 5f))
    }
}
