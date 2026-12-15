package com.example.ui.glass

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlin.math.sin

@Composable
internal fun AiGlassOrb(visible: Boolean, onClick: () -> Unit) {
    val motion = visible && glassMotionAllowed()
    val tilt by rememberGlassTilt(motion)
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val touch = remember { MutableInteractionSource() }
    val pressed by touch.collectIsPressedAsState()
    val compression by animateFloatAsState(if (pressed && motion) .89f else 1f, label = "Glass compression")
    val haptics = LocalHapticFeedback.current
    val phase = remember { mutableFloatStateOf(0f) }
    LaunchedEffect(motion, lifecycle) {
        if (motion) lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            var origin = 0L
            var drawn = 0L
            while (true) withFrameNanos { frame ->
                if (origin == 0L) origin = frame
                if (frame - drawn >= 30_000_000L) {
                    drawn = frame
                    phase.floatValue = ((frame - origin) % 12_566_370_614L) / 2_000_000_000f
                }
            }
        }
    }
    Box(Modifier.size(48.dp)
        .semantics { contentDescription = "AI research" }
        .clickable(interactionSource = touch, indication = null, role = Role.Button) {
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            onClick()
        }) {
        Canvas(Modifier.fillMaxSize()) {
            val r = size.minDimension * .35f
            val c = center
            val time = phase.floatValue
            val gravity = tilt * r * .35f
            scale(compression, if (pressed && motion) compression * .96f else compression) {
                drawCircle(Brush.radialGradient(listOf(Color(0x5589C6FF), Color(0x268A9BCE), Color.Transparent), c, r * 1.38f), r * 1.38f)
                val bounds = Path().apply { addOval(androidx.compose.ui.geometry.Rect(c, r)) }
                clipPath(bounds) {
                    drawCircle(Brush.radialGradient(listOf(Color(0x126C8BFF), Color(0x887B7AA8), Color(0xD560527D)),
                        c - Offset(r * .36f, r * .42f), r * 1.9f), r)
                    listOf(Color(0xC099D9FC), Color(0xADDD9FFC), Color(0xA0FFE0F1), Color(0x59EA687B)).forEachIndexed { i, hue ->
                        val move = Offset(r * sin(time + i * 1.8f) * .55f, r * sin(time * 2 + i * 1.55f) * .38f) + gravity
                        val y = c.y + move.y + (i - 1) * r * .15f
                        val ribbon = Path().apply {
                            moveTo(c.x - r * 1.2f, y)
                            cubicTo(c.x - r * .35f + move.x, y - r, c.x + r * .2f + move.x, y + r * .8f, c.x + r * 1.2f, y - r * .25f)
                            cubicTo(c.x + r * .2f + move.x, y + r, c.x - r * .35f + move.x, y - r * .55f, c.x - r * 1.2f, y)
                            close()
                        }
                        drawPath(ribbon, Brush.radialGradient(listOf(hue, hue.copy(alpha = .18f), Color.Transparent), c + move, r * 1.2f))
                    }
                    drawCircle(Brush.radialGradient(listOf(Color.White.copy(alpha = .82f), Color.White.copy(alpha = .09f), Color.Transparent),
                        c - Offset(r * .42f, r * .57f), r * .75f), r)
                    drawCircle(Brush.radialGradient(listOf(Color.Transparent, Color.Transparent, Color(0xB9E9EDFF)),
                        c - Offset(r * .08f, r * .14f), r * 1.16f), r)
                }
            }
        }
    }
}
