package com.example.daily

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.ui.theme.MapleCrimson
import kotlin.math.PI
import kotlin.math.sin

@Composable
internal fun DailyGlassPanel(
    dark: Boolean,
    accent: Color = Color(0xFF7898B2),
    content: @Composable ColumnScope.() -> Unit
) {
    Column(
        Modifier.fillMaxWidth().dailyGlass(dark, accent).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp),
        content = content
    )
}

private fun Modifier.dailyGlass(dark: Boolean, accent: Color): Modifier {
    val shape = RoundedCornerShape(21.dp)
    val surface = if (dark) listOf(accent.copy(alpha = .19f), Color.White.copy(alpha = .05f),
        accent.copy(alpha = .12f)) else listOf(accent.copy(alpha = .17f), Color.White.copy(alpha = .34f),
        accent.copy(alpha = .11f))
    val edge = if (dark) Color.White else Color(0xFF47617C)
    val reflections = listOf(edge.copy(alpha = .32f), accent.copy(alpha = .19f),
        edge.copy(alpha = .09f), accent.copy(alpha = .36f))
    return clip(shape).background(Brush.linearGradient(surface))
        .border(1.dp, Brush.linearGradient(reflections), shape)
}

@Composable
internal fun AudioBriefingCard(
    subtitle: String,
    isPlaying: Boolean,
    isLoading: Boolean,
    animate: Boolean,
    dark: Boolean,
    primary: Color,
    secondary: Color,
    onTogglePlay: () -> Unit
) {
    Row(
        Modifier.fillMaxWidth().dailyGlass(dark, Color(0xFFE66D76))
            .clickable(enabled = !isLoading, role = Role.Button, onClick = onTogglePlay)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Column(Modifier.weight(1f)) {
            Text("Listen to today’s news", color = primary, fontWeight = FontWeight.Bold)
            Text(subtitle, color = secondary, style = MaterialTheme.typography.bodySmall)
            Spacer(Modifier.height(8.dp))
            AnimatedEqualizerWaveform(isPlaying && animate, Modifier.fillMaxWidth().height(23.dp))
        }
        Box(
            Modifier.size(48.dp).clip(androidx.compose.foundation.shape.CircleShape)
                .background(Brush.linearGradient(listOf(Color(0xFFFF5252), MapleCrimson))),
            contentAlignment = Alignment.Center
        ) {
            if (isLoading) CircularProgressIndicator(Modifier.size(20.dp), color = Color.White, strokeWidth = 2.dp)
            else Icon(
                if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                if (isPlaying) "Pause briefing" else "Play briefing",
                tint = Color.White
            )
        }
    }
}

@Composable
internal fun HeadlineGlassRow(
    title: String,
    publisher: String,
    dark: Boolean,
    primary: Color,
    secondary: Color,
    onClick: () -> Unit
) {
    Row(
        Modifier.fillMaxWidth().dailyGlass(dark, Color(0xFF8CA2B4)).clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 11.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, color = primary, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium)
            if (publisher.isNotBlank()) Text(publisher, color = secondary, style = MaterialTheme.typography.labelSmall)
        }
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, contentDescription = null, tint = secondary)
    }
}

@Composable
private fun AnimatedEqualizerWaveform(
    isPlaying: Boolean,
    modifier: Modifier = Modifier
) {
    val phase = if (isPlaying) {
        val transition = rememberInfiniteTransition(label = "audioWave")
        transition.animateFloat(
            initialValue = 0f, targetValue = (2 * PI).toFloat(),
            animationSpec = infiniteRepeatable(tween(1400, easing = LinearEasing)),
            label = "wavePhase"
        ).value
    } else 0f

    // Pre-shaped envelope matching the dual-peak waveform in the design
    val baseProfile = remember {
        listOf(
            0.18f, 0.25f, 0.42f, 0.30f, 0.65f, 0.85f, 0.50f, 0.72f, 0.35f, 0.25f,
            0.40f, 0.62f, 0.95f, 0.78f, 1.00f, 0.70f, 0.55f, 0.82f, 0.45f, 0.68f,
            0.90f, 0.60f, 0.75f, 0.40f, 0.52f, 0.32f, 0.45f, 0.28f, 0.20f, 0.16f
        )
    }

    Canvas(modifier = modifier) {
        val count = baseProfile.size
        val barWidth = minOf(2.6.dp.toPx(), size.width / (count * 1.6f))
        val gap = (size.width - (count * barWidth)) / (count - 1).coerceAtLeast(1)
        val centerY = size.height / 2f

        baseProfile.forEachIndexed { index, envelope ->
            val dynamicFactor = if (isPlaying) {
                0.65f + 0.35f * sin(phase + index * 0.55f)
            } else {
                1f
            }
            val barHeight = (size.height * envelope * dynamicFactor).coerceAtLeast(3.dp.toPx())
            val x = index * (barWidth + gap)
            val alpha = (0.35f + envelope * 0.65f).coerceIn(0.35f, 1f)

            drawRoundRect(
                color = MapleCrimson.copy(alpha = alpha),
                topLeft = Offset(x, centerY - barHeight / 2f),
                size = Size(barWidth, barHeight),
                cornerRadius = CornerRadius(barWidth / 2f, barWidth / 2f)
            )
        }
    }
}
