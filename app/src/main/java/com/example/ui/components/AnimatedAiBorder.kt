package com.example.ui.components

import android.content.ContentResolver
import android.database.ContentObserver
import android.graphics.Matrix
import android.graphics.SweepGradient
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.isActive

// Native Compose interpretation of the moving border by bhaveshxrawat on Uiverse (MIT).
private val intelligenceColors = listOf(Color(0xFF4E84FE), Color(0xFFA16DF4), Color(0xFFF975B9))
private val externalColors = listOf(Color(0xFF7B1C29), Color(0xFFFF3E55), Color(0xFF7B1C29))

@Composable
internal fun AnimatedAiBorder(
    modifier: Modifier = Modifier,
    radius: Dp = 24.dp,
    intelligence: Boolean = true,
    visible: Boolean = true,
    content: @Composable () -> Unit
) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val context = LocalContext.current
    val angle = remember { mutableFloatStateOf(0f) }
    val inWindow = remember { mutableStateOf(false) }
    val resolver = context.contentResolver
    val scale = remember(resolver) { mutableFloatStateOf(readMotionScale(resolver)) }
    if (visible && inWindow.value) DisposableEffect(resolver) {
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                scale.floatValue = readMotionScale(resolver)
            }
        }
        scale.floatValue = readMotionScale(resolver)
        resolver.registerContentObserver(Settings.Global.getUriFor(Settings.Global.ANIMATOR_DURATION_SCALE), false, observer)
        onDispose { resolver.unregisterContentObserver(observer) }
    }
    val colors = if (intelligence) intelligenceColors else externalColors

    LaunchedEffect(visible, inWindow.value, lifecycle, scale.floatValue) {
        val motionScale = scale.floatValue
        if (!visible || !inWindow.value || motionScale <= 0f) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            var previous = 0L
            while (isActive) {
                withFrameNanos { now ->
                    if (previous != 0L) {
                        angle.floatValue = (angle.floatValue + (now - previous) / (9_000_000f * motionScale)) % 360f
                    }
                    previous = now
                }
            }
        }
    }

    Box(
        modifier.onGloballyPositioned {
            val bounds = it.boundsInWindow()
            inWindow.value = bounds.width > 0f && bounds.height > 0f
        }.drawWithCache {
            val center = Offset(size.width / 2, size.height / 2)
            val dim = colors.first().copy(alpha = .42f).toArgb()
            val gradient = SweepGradient(center.x, center.y,
                intArrayOf(dim, colors[0].toArgb(), colors[1].toArgb(), colors[2].toArgb(), dim, dim),
                floatArrayOf(0f, .12f, .22f, .34f, .46f, 1f))
            val brush = ShaderBrush(gradient)
            val matrix = Matrix()
            val width = 1.dp.toPx()
            val inset = if (size.height <= 48.dp.toPx()) 4.dp.toPx() else width / 2
            onDrawWithContent {
                drawContent()
                matrix.setRotate(angle.floatValue, center.x, center.y)
                gradient.setLocalMatrix(matrix)
                drawRoundRect(brush, topLeft = Offset(inset, inset),
                    size = Size((size.width - inset * 2).coerceAtLeast(0f), (size.height - inset * 2).coerceAtLeast(0f)),
                    cornerRadius = CornerRadius((radius.toPx() - inset).coerceAtLeast(0f)), style = Stroke(width))
            }
        }
    ) { content() }
}


private fun readMotionScale(resolver: ContentResolver): Float = runCatching {
    Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
}.getOrDefault(1f)
