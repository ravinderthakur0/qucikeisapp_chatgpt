package com.example.ui.glass

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.runtime.collectAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

@Composable
internal fun AmoebaAiButton(visible: Boolean, onClick: () -> Unit) {
    val touch = remember { MutableInteractionSource() }
    val isPressed by touch.collectIsPressedAsState()
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val moving = visible && lifecycle.isAtLeast(Lifecycle.State.RESUMED) && glassMotionAllowed()
    val pressScale by animateFloatAsState(if (isPressed && moving) .88f else 1f,
        spring(dampingRatio = Spring.DampingRatioMediumBouncy), label = "AI button press")
    val morphAmplitudeBoost by animateFloatAsState(if (isPressed && moving) 1.65f else 1f,
        tween(320, easing = FastOutSlowInEasing), label = "AI shape")
    val phase1 = amoebaPhase(moving, 4200)
    val phase2 = amoebaPhase(moving, 2900)
    val gradientAngle = amoebaPhase(moving, 6000, 360f)
    val sparklePulse = 1f + .08f * sin(amoebaPhase(moving, 3000))

    Box(
        modifier = Modifier.size(48.dp)
            .semantics { contentDescription = "AI research" }
            .clickable(interactionSource = touch, indication = null, role = Role.Button, onClick = onClick)
    ) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val center = Offset(this.size.width / 2f, this.size.height / 2f)
            val baseRadius = (minOf(this.size.width, this.size.height) / 2f) * 0.72f * pressScale

            // 1. Soft outer aura glow
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(
                        Color(0x554EF2FF),
                        Color(0x449B5CFF),
                        Color(0x22FF5CA8),
                        Color.Transparent
                    ),
                    center = center,
                    radius = baseRadius * 1.42f
                ),
                radius = baseRadius * 1.42f,
                center = center
            )

            // 2. Floating micro-droplets around the amoeba membrane
            drawMicroDroplets(
                center = center,
                baseRadius = baseRadius,
                phase1 = phase1,
                phase2 = phase2,
                boost = morphAmplitudeBoost
            )

            // 3. Build closed smooth amoeba path using harmonic waves
            val amoebaPath = buildAmoebaPath(
                center = center,
                baseRadius = baseRadius,
                phase1 = phase1,
                phase2 = phase2,
                amplitudeScale = morphAmplitudeBoost
            )

            // 4. Inner neural aurora plasma gradient
            rotate(degrees = gradientAngle, pivot = center) {
                drawPath(
                    path = amoebaPath,
                    brush = Brush.linearGradient(
                        colors = listOf(
                            Color(0xFF2CE8FF), // Cyan
                            Color(0xFF7B61FF), // Electric Violet
                            Color(0xFFE056FD), // Magenta
                            Color(0xFF43E97B).copy(alpha = 0.75f), // Subtle bioluminescent teal-mint
                            Color(0xFF2CE8FF)
                        ),
                        start = Offset(center.x - baseRadius, center.y - baseRadius),
                        end = Offset(center.x + baseRadius, center.y + baseRadius)
                    )
                )

                // Secondary inner depth core for volumetric jelly feel
                drawPath(
                    path = amoebaPath,
                    brush = Brush.radialGradient(
                        colors = listOf(
                            Color.White.copy(alpha = 0.45f),
                            Color(0xFF6C63FF).copy(alpha = 0.25f),
                            Color(0xFF1A1446).copy(alpha = 0.35f)
                        ),
                        center = Offset(center.x - baseRadius * 0.22f, center.y - baseRadius * 0.25f),
                        radius = baseRadius * 1.15f
                    )
                )
            }

            // 5. Glassy specular rim & outer membrane stroke
            drawPath(
                path = amoebaPath,
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.White.copy(alpha = 0.90f),
                        Color(0xFFA8F7FF).copy(alpha = 0.55f),
                        Color(0xFFE8B4FF).copy(alpha = 0.45f),
                        Color.White.copy(alpha = 0.75f)
                    ),
                    start = Offset(center.x, center.y - baseRadius),
                    end = Offset(center.x, center.y + baseRadius)
                ),
                style = Stroke(
                    width = baseRadius * 0.065f,
                    cap = StrokeCap.Round,
                    join = StrokeJoin.Round
                )
            )

            // 6. Top-left liquid glass highlight reflection
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(
                        Color.White.copy(alpha = 0.55f),
                        Color.Transparent
                    ),
                    center = Offset(center.x - baseRadius * 0.32f, center.y - baseRadius * 0.34f),
                    radius = baseRadius * 0.42f
                ),
                radius = baseRadius * 0.42f,
                center = Offset(center.x - baseRadius * 0.32f, center.y - baseRadius * 0.34f)
            )

            // 7. Crisp 4-point AI sparkle in the center
            scale(scale = sparklePulse, pivot = center) {
                drawAiSparkle(
                    center = center,
                    radius = baseRadius * 0.34f
                )
            }
        }
    }
}

@Composable
private fun amoebaPhase(moving: Boolean, period: Int, end: Float = (2 * PI).toFloat()): Float {
    if (!moving) return 0f
    val transition = rememberInfiniteTransition(label = "AI motion")
    return transition.animateFloat(0f, end,
        infiniteRepeatable(tween(period, easing = LinearEasing), RepeatMode.Restart), label = "AI phase").value
}

private fun buildAmoebaPath(
    center: Offset,
    baseRadius: Float,
    phase1: Float,
    phase2: Float,
    amplitudeScale: Float
): Path {
    val segments = 96
    val points = ArrayList<Offset>(segments)

    for (i in 0 until segments) {
        val theta = (2.0 * PI * i / segments).toFloat()

        // Multi-frequency organic waves create irregular, living amoeba pseudopods
        val wave1 = sin(3f * theta + phase1) * 0.11f
        val wave2 = cos(2f * theta - phase2) * 0.09f
        val wave3 = sin(5f * theta + phase2 * 1.4f) * 0.045f

        val r = baseRadius * (1f + (wave1 + wave2 + wave3) * amplitudeScale)
        val x = center.x + r * cos(theta)
        val y = center.y + r * sin(theta)
        points.add(Offset(x, y))
    }

    val path = Path()
    if (points.isEmpty()) return path

    val firstMid = Offset(
        (points.last().x + points.first().x) / 2f,
        (points.last().y + points.first().y) / 2f
    )
    path.moveTo(firstMid.x, firstMid.y)

    for (i in points.indices) {
        val curr = points[i]
        val next = points[(i + 1) % points.size]
        val mid = Offset((curr.x + next.x) / 2f, (curr.y + next.y) / 2f)
        path.quadraticTo(curr.x, curr.y, mid.x, mid.y)
    }

    path.close()
    return path
}

private fun DrawScope.drawMicroDroplets(
    center: Offset,
    baseRadius: Float,
    phase1: Float,
    phase2: Float,
    boost: Float
) {
    val dropletAngles = listOf(-0.65f, 2.35f, 3.85f)
    val dropletRadii = listOf(0.11f, 0.085f, 0.065f)

    dropletAngles.forEachIndexed { idx, baseAngle ->
        val angle = baseAngle + sin(phase1 + idx) * 0.25f * boost
        val dist = baseRadius * (1.16f + cos(phase2 + idx * 1.7f) * 0.08f * boost)
        val dropCenter = Offset(
            x = center.x + dist * cos(angle),
            y = center.y + dist * sin(angle)
        )
        val dropRadius = baseRadius * dropletRadii[idx] * (0.9f + 0.15f * sin(phase1 * 1.5f + idx))

        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(
                    Color(0xFF9DF8FF).copy(alpha = 0.85f),
                    Color(0xFF9B5CFF).copy(alpha = 0.45f),
                    Color.Transparent
                ),
                center = dropCenter,
                radius = dropRadius * 1.3f
            ),
            radius = dropRadius,
            center = dropCenter
        )
    }
}

private fun DrawScope.drawAiSparkle(
    center: Offset,
    radius: Float
) {
    val innerRadius = radius * 0.26f
    val sparklePath = Path().apply {
        moveTo(center.x, center.y - radius)
        quadraticTo(center.x, center.y - innerRadius, center.x + innerRadius, center.y)
        quadraticTo(center.x, center.y + innerRadius, center.x, center.y + radius)
        quadraticTo(center.x, center.y + innerRadius, center.x - innerRadius, center.y)
        quadraticTo(center.x, center.y - innerRadius, center.x, center.y - radius)
        close()
    }

    // Soft glow behind sparkle
    drawCircle(
        brush = Brush.radialGradient(
            colors = listOf(
                Color.White.copy(alpha = 0.55f),
                Color.Transparent
            ),
            center = center,
            radius = radius * 1.25f
        ),
        radius = radius * 1.25f,
        center = center
    )

    drawPath(
        path = sparklePath,
        color = Color.White
    )
}
