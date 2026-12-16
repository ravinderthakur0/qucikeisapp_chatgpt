package com.example.ui.glass

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas as AndroidCanvas
import android.graphics.ComposeShader
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.RadialGradient
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path as ComposePath
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/**
 * Exact Jetpack Compose Material 3 recreation of the Recessed Glass Earth AI Button:
 * - Seamless edge-to-edge recessed pit carved directly into the card surface (zero extra outer rings)
 * - Offline procedurally drawn Earth sphere with continent silhouettes,
 *   Sahara/Arabian desert gradients, lush forests, turquoise coastal shelves, and 3D spherical shading
 * - Counter-rotating thick crystal glass dome (-1.35x relative to Earth rotation)
 * - Bright Google AI prismatic lights (#4285F4, #9B72CB, #D96570, #00E5FF)
 * - Interactive drag/flick rotational inertia + tactile press depression into the socket
 */
@Composable
internal fun RecessedGlassEarthButton(
    visible: Boolean,
    modifier: Modifier = Modifier,
    size: Dp = 52.dp,
    contentDescriptionText: String = "AI research",
    onClick: () -> Unit
) {
    val haptics = LocalHapticFeedback.current

    val motion = visible && glassMotionAllowed()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val interaction = remember { MutableInteractionSource() }
    val isPressed by interaction.collectIsPressedAsState()
    val earthBitmap = EarthTextureGenerator.bitmap
    val earthShader = remember(earthBitmap) {
        BitmapShader(earthBitmap, Shader.TileMode.REPEAT, Shader.TileMode.CLAMP)
    }
    val shaderMatrix = remember { Matrix() }
    val earthPaint = remember(earthShader) {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            shader = earthShader
        }
    }

    // Optional AGSL spherical lens + relief shader on Android 13+ (API 33+)
    val agslGlobeShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            runCatching { RuntimeShader(SPHERICAL_EARTH_AGSL) }.getOrNull()
        } else null
    }
    val agslPaint = remember(agslGlobeShader) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && agslGlobeShader != null) {
            Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = agslGlobeShader }
        } else null
    }

    // Rotational physics state (degrees)
    var earthYawDeg by remember { mutableFloatStateOf(-22f) }   // Starts centered on Atlantic / Africa / South America
    var glassAngleDeg by remember { mutableFloatStateOf(0f) }
    var angularVelocity by remember { mutableFloatStateOf(16f) } // Ambient degrees/sec
    var isDragging by remember { mutableStateOf(false) }

    // Tactile press spring (physically pushes deeper into the recessed socket)
    val pressProgress by animateFloatAsState(
        targetValue = if (isPressed && motion) 1f else 0f,
        animationSpec = spring(
            dampingRatio = Spring.DampingRatioMediumBouncy,
            stiffness = Spring.StiffnessMedium
        ),
        label = "buttonPress"
    )

    // 60/120fps physics loop for continuous rotation & flick momentum
    LaunchedEffect(motion, lifecycle) {
        if (!motion) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            var lastNanos = 0L
            val baseAmbientSpeed = 16f // deg/sec
            while (true) {
                withFrameNanos { frameNanos ->
                    if (lastNanos != 0L) {
                        val dt = ((frameNanos - lastNanos) / 1_000_000_000f).coerceIn(0f, 0.05f)
                        if (!isDragging) {
                            // Smoothly decay flick momentum back to gentle ambient spin
                            angularVelocity += (baseAmbientSpeed - angularVelocity) * (dt * 3.2f)
                            val deltaDeg = angularVelocity * dt
                            earthYawDeg = (earthYawDeg + deltaDeg) % 360f
                            // Thick crystal glass refractions rotate in the exact opposite direction (-1.35x)
                            glassAngleDeg = (glassAngleDeg - deltaDeg * 1.35f) % 360f
                        }
                    }
                    lastNanos = frameNanos
                }
            }
        }
    }

    Box(
        modifier = modifier
            .size(size)
            .semantics { contentDescription = contentDescriptionText }
            .pointerInput(motion, size) {
                if (!motion) return@pointerInput
                var lastTime = 0L
                detectHorizontalDragGestures(
                    onDragStart = {
                        isDragging = true
                        lastTime = 0L
                    },
                    onDragEnd = { isDragging = false },
                    onDragCancel = {
                        isDragging = false
                        angularVelocity = 16f
                    }
                ) { change, distance ->
                    val degrees = (distance / size.toPx()) * 190f
                    earthYawDeg = (earthYawDeg + degrees) % 360f
                    glassAngleDeg = (glassAngleDeg - degrees * 1.35f) % 360f
                    if (lastTime != 0L) {
                        val seconds = (change.uptimeMillis - lastTime).coerceAtLeast(1L) / 1000f
                        angularVelocity = (degrees / seconds).coerceIn(-540f, 540f)
                    }
                    lastTime = change.uptimeMillis
                    change.consume()
                }
            }
            .clickable(
                interactionSource = interaction,
                indication = null,
                role = Role.Button,
                enabled = visible
            ) {
                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                if (motion) angularVelocity = 190f
                onClick()
            },
        contentAlignment = Alignment.Center
    ) {
        Canvas(
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer {
                    // Slight inward compression when pressed into the socket
                    val s = 1f - (0.045f * pressProgress)
                    scaleX = s
                    scaleY = s
                    translationY = 1.5.dp.toPx() * pressProgress
                }
        ) {
            val radius = this.size.minDimension / 2f
            val center = Offset(this.size.width / 2f, this.size.height / 2f)

            // 1. OUTER SOCKET AMBIENT GLOW & LOWER LIP HIGHLIGHT (Carves the hole in the white card)
            drawSocketExterior(center = center, radius = radius, pressProgress = pressProgress)

            // Clip everything inside the circular pit edge-to-edge
            val sphereClip = ComposePath().apply {
                addOval(
                    androidx.compose.ui.geometry.Rect(
                        left = center.x - radius,
                        top = center.y - radius,
                        right = center.x + radius,
                        bottom = center.y + radius
                    )
                )
            }

            clipPath(sphereClip) {
                // 2. ROTATING PROCEDURAL EARTH GLOBE
                drawRotatingEarthSphere(
                    center = center,
                    radius = radius,
                    yawDeg = earthYawDeg,
                    earthBitmap = earthBitmap,
                    earthShader = earthShader,
                    shaderMatrix = shaderMatrix,
                    earthPaint = earthPaint,
                    agslShader = agslGlobeShader,
                    agslPaint = agslPaint
                )

                // 3. COUNTER-ROTATING THICK CRYSTAL GLASS & GOOGLE AI PRISMATIC LIGHTS
                drawCounterRotatingGlassAndAiLights(
                    center = center,
                    radius = radius,
                    glassAngleDeg = glassAngleDeg,
                    pressProgress = pressProgress
                )

                // 4. DEEP RECESSED SOCKET INNER SHADOW (Top cavity overhang shadow)
                drawRecessedPitShadow(
                    center = center,
                    radius = radius,
                    pressProgress = pressProgress
                )
            }
        }
    }
}

/**
 * Draws the subtle ambient AI aura and bottom white catch-light lip where the pit meets the page.
 */
private fun DrawScope.drawSocketExterior(
    center: Offset,
    radius: Float,
    pressProgress: Float
) {
    // Soft Google AI ambient aura diffusing onto the white page around the pit
    val glowRadius = radius * (1.22f + 0.12f * pressProgress)
    drawCircle(
        brush = Brush.radialGradient(
            0.72f to Color(0xFF4285F4).copy(alpha = 0.16f + 0.18f * pressProgress),
            0.88f to Color(0xFF9B72CB).copy(alpha = 0.08f + 0.10f * pressProgress),
            1.00f to Color.Transparent,
            center = center,
            radius = glowRadius
        ),
        radius = glowRadius,
        center = center
    )

    // Bottom edge catch-light bevel (simulates page thickness at the bottom of the hole)
    drawArc(
        brush = Brush.verticalGradient(
            colors = listOf(
                Color.Transparent,
                Color(0xFFD8E0EC).copy(alpha = 0.65f),
                Color.White.copy(alpha = 0.95f)
            ),
            startY = center.y,
            endY = center.y + radius + 2.dp.toPx()
        ),
        startAngle = 20f,
        sweepAngle = 140f,
        useCenter = false,
        topLeft = Offset(center.x - radius, center.y - radius + 0.8.dp.toPx()),
        size = androidx.compose.ui.geometry.Size(radius * 2f, radius * 2f),
        style = Stroke(width = 1.6.dp.toPx(), cap = StrokeCap.Round)
    )
}

/**
 * Renders the rotating Earth sphere with spherical curvature shading and specular sun glint.
 */
private fun DrawScope.drawRotatingEarthSphere(
    center: Offset,
    radius: Float,
    yawDeg: Float,
    earthBitmap: Bitmap,
    earthShader: BitmapShader,
    shaderMatrix: Matrix,
    earthPaint: Paint,
    agslShader: RuntimeShader?,
    agslPaint: Paint?
) {
    val diameter = radius * 2f

    // Base deep ocean fill
    drawCircle(
        color = Color(0xFF0A2E5C),
        radius = radius,
        center = center
    )

    val canvas = drawContext.canvas.nativeCanvas
    val drewWithShader = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
        canvas.isHardwareAccelerated && agslShader != null && agslPaint != null
    ) {
        runCatching {
            agslShader.setFloatUniform("uResolution", diameter, diameter)
            agslShader.setFloatUniform("uYawRad", (yawDeg * PI / 180.0).toFloat())
            agslShader.setFloatUniform("uTiltRad", -0.18f)
            earthShader.setLocalMatrix(null)
            agslShader.setInputShader("uEarthTex", earthShader)
            val saveCount = canvas.save()
            try {
                canvas.translate(center.x - radius, center.y - radius)
                canvas.drawCircle(radius, radius, radius, agslPaint)
            } finally {
                canvas.restoreToCount(saveCount)
            }
        }.isSuccess
    } else {
        false
    }
    if (!drewWithShader) {
        // Compatible fallback for Android 12 and below using BitmapShader + spherical radial shading
        val scaleY = diameter / earthBitmap.height.toFloat()
        val scaledWidth = earthBitmap.width * scaleY
        val normalizedYaw = ((yawDeg % 360f) + 360f) % 360f
        val offsetX = -(normalizedYaw / 360f) * scaledWidth

        shaderMatrix.reset()
        shaderMatrix.setScale(scaleY, scaleY)
        shaderMatrix.postTranslate(center.x - radius + offsetX, center.y - radius)
        earthShader.setLocalMatrix(shaderMatrix)

        drawContext.canvas.nativeCanvas.drawCircle(center.x, center.y, radius, earthPaint)

        // 3D Spherical Limb Darkening & Sunlit Diffuse Shading
        drawCircle(
            brush = Brush.radialGradient(
                0.00f to Color.Transparent,
                0.62f to Color(0xFF061A38).copy(alpha = 0.14f),
                0.86f to Color(0xFF041226).copy(alpha = 0.56f),
                1.00f to Color(0xFF020914).copy(alpha = 0.88f),
                center = Offset(center.x - radius * 0.22f, center.y - radius * 0.22f),
                radius = radius * 1.18f
            ),
            radius = radius,
            center = center
        )

        // Soft upper-left atmospheric sunlight glow
        drawCircle(
            brush = Brush.radialGradient(
                0.00f to Color(0xFFB8E2FF).copy(alpha = 0.34f),
                0.45f to Color(0xFF64B5F6).copy(alpha = 0.10f),
                1.00f to Color.Transparent,
                center = Offset(center.x - radius * 0.32f, center.y - radius * 0.32f),
                radius = radius * 0.72f
            ),
            radius = radius,
            center = center,
            blendMode = BlendMode.Screen
        )
    }

    // Atmospheric Rayleigh blue rim glow along the sphere's edge
    drawCircle(
        brush = Brush.radialGradient(
            0.78f to Color.Transparent,
            0.91f to Color(0xFF4FC3F7).copy(alpha = 0.32f),
            0.97f to Color(0xFF82B1FF).copy(alpha = 0.45f),
            1.00f to Color.Transparent,
            center = center,
            radius = radius
        ),
        radius = radius,
        center = center,
        blendMode = BlendMode.Screen
    )
}

/**
 * Draws the thick crystal glass dome and counter-rotating Google AI prismatic rim lights.
 */
private fun DrawScope.drawCounterRotatingGlassAndAiLights(
    center: Offset,
    radius: Float,
    glassAngleDeg: Float,
    pressProgress: Float
) {
    val lightBoost = 1f + 0.35f * pressProgress

    // Counter-rotating Google AI prismatic internal caustics along the thick glass wall
    rotate(degrees = glassAngleDeg, pivot = center) {
        // Sweep gradient of Google AI colors (#4285F4 Blue, #00E5FF Cyan, #9B72CB Violet, #D96570 Coral)
        drawCircle(
            brush = Brush.sweepGradient(
                0.00f to Color(0xFF4285F4).copy(alpha = (0.55f * lightBoost).coerceAtMost(0.95f)),
                0.22f to Color(0xFF00E5FF).copy(alpha = (0.48f * lightBoost).coerceAtMost(0.95f)),
                0.48f to Color(0xFF9B72CB).copy(alpha = (0.58f * lightBoost).coerceAtMost(0.95f)),
                0.72f to Color(0xFFD96570).copy(alpha = (0.44f * lightBoost).coerceAtMost(0.95f)),
                0.88f to Color(0xFF4285F4).copy(alpha = (0.52f * lightBoost).coerceAtMost(0.95f)),
                1.00f to Color(0xFF4285F4).copy(alpha = (0.55f * lightBoost).coerceAtMost(0.95f)),
                center = center
            ),
            radius = radius * 0.96f,
            center = center,
            style = Stroke(width = radius * 0.14f),
            blendMode = BlendMode.Screen
        )

        // Secondary counter-rotating internal glass refraction arc (gives thick lens depth)
        drawArc(
            brush = Brush.linearGradient(
                colors = listOf(
                    Color.White.copy(alpha = 0.42f),
                    Color(0xFF82B1FF).copy(alpha = 0.25f),
                    Color.Transparent
                ),
                start = Offset(center.x - radius, center.y - radius),
                end = Offset(center.x + radius, center.y + radius)
            ),
            startAngle = -55f,
            sweepAngle = 115f,
            useCenter = false,
            topLeft = Offset(center.x - radius * 0.86f, center.y - radius * 0.86f),
            size = androidx.compose.ui.geometry.Size(radius * 1.72f, radius * 1.72f),
            style = Stroke(width = radius * 0.065f, cap = StrokeCap.Round),
            blendMode = BlendMode.Screen
        )

        // Bottom-right secondary caustic bounce inside the thick glass wall
        drawArc(
            brush = Brush.linearGradient(
                colors = listOf(
                    Color.Transparent,
                    Color(0xFF00E5FF).copy(alpha = 0.35f),
                    Color.White.copy(alpha = 0.50f)
                ),
                start = Offset(center.x - radius, center.y),
                end = Offset(center.x + radius, center.y + radius)
            ),
            startAngle = 35f,
            sweepAngle = 95f,
            useCenter = false,
            topLeft = Offset(center.x - radius * 0.88f, center.y - radius * 0.88f),
            size = androidx.compose.ui.geometry.Size(radius * 1.76f, radius * 1.76f),
            style = Stroke(width = radius * 0.05f, cap = StrokeCap.Round),
            blendMode = BlendMode.Screen
        )
    }

    // Fixed overhead studio glass specular highlight (upper-left curved crystal reflection)
    val highlightCenter = Offset(center.x - radius * 0.30f, center.y - radius * 0.30f)
    drawCircle(
        brush = Brush.radialGradient(
            0.00f to Color.White.copy(alpha = 0.85f),
            0.22f to Color.White.copy(alpha = 0.42f),
            0.55f to Color(0xFFD6EEFF).copy(alpha = 0.12f),
            1.00f to Color.Transparent,
            center = highlightCenter,
            radius = radius * 0.42f
        ),
        radius = radius * 0.42f,
        center = highlightCenter
    )

    // Crisp glass Fresnel rim ring just inside the socket wall
    drawCircle(
        brush = Brush.verticalGradient(
            colors = listOf(
                Color.White.copy(alpha = 0.35f),
                Color(0xFF90CAF9).copy(alpha = 0.18f),
                Color.White.copy(alpha = 0.55f)
            ),
            startY = center.y - radius,
            endY = center.y + radius
        ),
        radius = radius * 0.965f,
        center = center,
        style = Stroke(width = radius * 0.035f)
    )
}

/**
 * Carves the physical recessed cavity depth: dark upper overhang shadow + crisp socket rim.
 */
private fun DrawScope.drawRecessedPitShadow(
    center: Offset,
    radius: Float,
    pressProgress: Float
) {
    // Deep recessed socket shadow cast from the top edge of the hole onto the glass sphere
    val shadowShiftY = radius * (0.14f + 0.07f * pressProgress)
    drawCircle(
        brush = Brush.radialGradient(
            0.68f to Color.Transparent,
            0.84f to Color(0xFF0A1324).copy(alpha = 0.45f + 0.15f * pressProgress),
            0.94f to Color(0xFF050A14).copy(alpha = 0.78f + 0.12f * pressProgress),
            1.00f to Color(0xFF020409).copy(alpha = 0.95f),
            center = Offset(center.x, center.y + shadowShiftY),
            radius = radius * 1.03f
        ),
        radius = radius,
        center = center
    )

    // Top crescent dark cavity wall
    drawArc(
        brush = Brush.verticalGradient(
            colors = listOf(
                Color(0xFF070D19).copy(alpha = 0.92f),
                Color(0xFF152238).copy(alpha = 0.45f),
                Color.Transparent
            ),
            startY = center.y - radius,
            endY = center.y + radius * 0.15f
        ),
        startAngle = 195f,
        sweepAngle = 150f,
        useCenter = false,
        topLeft = Offset(center.x - radius * 0.985f, center.y - radius * 0.985f),
        size = androidx.compose.ui.geometry.Size(radius * 1.97f, radius * 1.97f),
        style = Stroke(width = radius * 0.075f, cap = StrokeCap.Round)
    )
}

/**
 * Generates an offline, high-contrast procedural equirectangular Earth texture
 * with approximate continent silhouettes, Sahara/Arabian desert tones, lush forests, and coastal shelves.
 */
private object EarthTextureGenerator {
    val bitmap by lazy { createEarthBitmap(1024, 512) }

    private fun createEarthBitmap(width: Int, height: Int): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = AndroidCanvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        // 1. Deep cobalt/navy ocean gradient
        paint.shader = LinearGradient(
            0f, 0f, 0f, height.toFloat(),
            intArrayOf(
                Color(0xFF103E78).toArgb(),
                Color(0xFF0B2E5E).toArgb(),
                Color(0xFF082247).toArgb(),
                Color(0xFF0B2E5E).toArgb(),
                Color(0xFF103E78).toArgb()
            ),
            floatArrayOf(0f, 0.25f, 0.5f, 0.75f, 1f),
            Shader.TileMode.CLAMP
        )
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
        paint.shader = null

        fun lonToX(lon: Float): Float = ((lon + 180f) / 360f) * width
        fun latToY(lat: Float): Float = ((90f - lat) / 180f) * height

        fun buildContinentPath(coords: Array<FloatArray>): Path {
            return Path().apply {
                coords.forEachIndexed { idx, pt ->
                    val x = lonToX(pt[0])
                    val y = latToY(pt[1])
                    if (idx == 0) moveTo(x, y) else lineTo(x, y)
                }
                close()
            }
        }

        val continents = listOf(
            // Africa
            buildContinentPath(
                arrayOf(
                    floatArrayOf(-17f, 15f), floatArrayOf(-13f, 28f), floatArrayOf(-6f, 36f),
                    floatArrayOf(10f, 37f), floatArrayOf(25f, 32f), floatArrayOf(33f, 31f),
                    floatArrayOf(43f, 12f), floatArrayOf(51f, 11f), floatArrayOf(41f, -2f),
                    floatArrayOf(40f, -15f), floatArrayOf(35f, -25f), floatArrayOf(28f, -33f),
                    floatArrayOf(18f, -35f), floatArrayOf(14f, -22f), floatArrayOf(12f, -6f),
                    floatArrayOf(9f, 4f), floatArrayOf(2f, 6f), floatArrayOf(-8f, 5f),
                    floatArrayOf(-16f, 11f)
                )
            ),
            // Madagascar
            buildContinentPath(
                arrayOf(
                    floatArrayOf(49f, -12f), floatArrayOf(50f, -18f),
                    floatArrayOf(47f, -25f), floatArrayOf(44f, -24f), floatArrayOf(46f, -15f)
                )
            ),
            // Europe
            buildContinentPath(
                arrayOf(
                    floatArrayOf(-9f, 37f), floatArrayOf(-9f, 43f), floatArrayOf(-2f, 48f),
                    floatArrayOf(5f, 53f), floatArrayOf(10f, 58f), floatArrayOf(20f, 60f),
                    floatArrayOf(30f, 65f), floatArrayOf(45f, 67f), floatArrayOf(55f, 55f),
                    floatArrayOf(40f, 45f), floatArrayOf(28f, 41f), floatArrayOf(23f, 37f),
                    floatArrayOf(15f, 38f), floatArrayOf(12f, 44f), floatArrayOf(3f, 43f),
                    floatArrayOf(-5f, 36f)
                )
            ),
            // UK & Ireland
            buildContinentPath(
                arrayOf(
                    floatArrayOf(-6f, 50f), floatArrayOf(-5f, 58f),
                    floatArrayOf(1f, 57f), floatArrayOf(1f, 51f)
                )
            ),
            // Arabian Peninsula & Asia
            buildContinentPath(
                arrayOf(
                    floatArrayOf(35f, 31f), floatArrayOf(38f, 21f), floatArrayOf(44f, 13f),
                    floatArrayOf(55f, 17f), floatArrayOf(59f, 23f), floatArrayOf(50f, 29f),
                    floatArrayOf(62f, 25f), floatArrayOf(72f, 21f), floatArrayOf(78f, 8f),
                    floatArrayOf(88f, 22f), floatArrayOf(100f, 14f), floatArrayOf(104f, 2f),
                    floatArrayOf(109f, 12f), floatArrayOf(121f, 25f), floatArrayOf(122f, 35f),
                    floatArrayOf(132f, 43f), floatArrayOf(142f, 54f), floatArrayOf(165f, 62f),
                    floatArrayOf(175f, 67f), floatArrayOf(130f, 72f), floatArrayOf(85f, 73f),
                    floatArrayOf(55f, 68f), floatArrayOf(42f, 45f)
                )
            ),
            // Australia
            buildContinentPath(
                arrayOf(
                    floatArrayOf(114f, -22f), floatArrayOf(126f, -14f), floatArrayOf(136f, -12f),
                    floatArrayOf(145f, -15f), floatArrayOf(153f, -28f), floatArrayOf(149f, -38f),
                    floatArrayOf(137f, -35f), floatArrayOf(128f, -32f), floatArrayOf(115f, -34f)
                )
            ),
            // North America
            buildContinentPath(
                arrayOf(
                    floatArrayOf(-166f, 65f), floatArrayOf(-140f, 70f), floatArrayOf(-105f, 73f),
                    floatArrayOf(-82f, 70f), floatArrayOf(-65f, 60f), floatArrayOf(-55f, 48f),
                    floatArrayOf(-70f, 42f), floatArrayOf(-81f, 25f), floatArrayOf(-90f, 21f),
                    floatArrayOf(-97f, 26f), floatArrayOf(-84f, 10f), floatArrayOf(-79f, 9f),
                    floatArrayOf(-92f, 15f), floatArrayOf(-106f, 21f), floatArrayOf(-117f, 33f),
                    floatArrayOf(-125f, 48f), floatArrayOf(-138f, 59f), floatArrayOf(-155f, 58f)
                )
            ),
            // Greenland
            buildContinentPath(
                arrayOf(
                    floatArrayOf(-52f, 60f), floatArrayOf(-58f, 75f), floatArrayOf(-35f, 83f),
                    floatArrayOf(-18f, 77f), floatArrayOf(-24f, 66f), floatArrayOf(-43f, 60f)
                )
            ),
            // South America
            buildContinentPath(
                arrayOf(
                    floatArrayOf(-78f, 9f), floatArrayOf(-62f, 10f), floatArrayOf(-50f, 1f),
                    floatArrayOf(-35f, -6f), floatArrayOf(-39f, -18f), floatArrayOf(-48f, -28f),
                    floatArrayOf(-58f, -38f), floatArrayOf(-67f, -54f), floatArrayOf(-74f, -52f),
                    floatArrayOf(-72f, -33f), floatArrayOf(-71f, -18f), floatArrayOf(-81f, -5f)
                )
            )
        )

        // 2. Shallow turquoise coastal shelf halo around all continents
        val shelfPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = width * 0.011f
            strokeJoin = Paint.Join.ROUND
            color = Color(0xFF2882B8).copy(alpha = 0.55f).toArgb()
        }
        continents.forEach { canvas.drawPath(it, shelfPaint) }

        // 3. Base lush forest green landmass fill
        val landBasePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(
                0f, 0f, 0f, height.toFloat(),
                intArrayOf(
                    Color(0xFF4B6E4E).toArgb(),
                    Color(0xFF3A6B3F).toArgb(),
                    Color(0xFF2B5932).toArgb(),
                    Color(0xFF3E6B42).toArgb()
                ),
                floatArrayOf(0.15f, 0.35f, 0.55f, 0.85f),
                Shader.TileMode.CLAMP
            )
        }
        continents.forEach { canvas.drawPath(it, landBasePaint) }

        // 4. Warm terracotta Sahara, Arabian, Kalahari & Australian desert belts clipped inside land
        val combinedLand = Path().apply { continents.forEach { addPath(it) } }
        canvas.save()
        canvas.clipPath(combinedLand)

        val desertPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        // Sahara + Arabian Desert belt
        val saharaCenter = Offset(lonToX(22f), latToY(23f))
        desertPaint.shader = RadialGradient(
            saharaCenter.x, saharaCenter.y, width * 0.16f,
            intArrayOf(
                Color(0xFFD69A6B).toArgb(),
                Color(0xFFC48354).toArgb(),
                Color(0xFF9C724E).copy(alpha = 0.45f).toArgb(),
                Color.Transparent.toArgb()
            ),
            floatArrayOf(0f, 0.48f, 0.78f, 1f),
            Shader.TileMode.CLAMP
        )
        canvas.drawCircle(saharaCenter.x, saharaCenter.y, width * 0.16f, desertPaint)

        // Kalahari / Southern Africa arid tone
        val kalahariCenter = Offset(lonToX(22f), latToY(-24f))
        desertPaint.shader = RadialGradient(
            kalahariCenter.x, kalahariCenter.y, width * 0.055f,
            intArrayOf(
                Color(0xFFC88D60).toArgb(),
                Color(0xFFA87852).copy(alpha = 0.5f).toArgb(),
                Color.Transparent.toArgb()
            ),
            floatArrayOf(0f, 0.55f, 1f),
            Shader.TileMode.CLAMP
        )
        canvas.drawCircle(kalahariCenter.x, kalahariCenter.y, width * 0.055f, desertPaint)

        // Australian Outback terracotta
        val outbackCenter = Offset(lonToX(133f), latToY(-24f))
        desertPaint.shader = RadialGradient(
            outbackCenter.x, outbackCenter.y, width * 0.065f,
            intArrayOf(
                Color(0xFFCE8B5A).toArgb(),
                Color(0xFFAE764C).copy(alpha = 0.55f).toArgb(),
                Color.Transparent.toArgb()
            ),
            floatArrayOf(0f, 0.6f, 1f),
            Shader.TileMode.CLAMP
        )
        canvas.drawCircle(outbackCenter.x, outbackCenter.y, width * 0.065f, desertPaint)

        // Subtle mountain & terrain relief speckles
        val reliefPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color(0xFF1D3B22).copy(alpha = 0.22f).toArgb()
        }
        for (i in 0 until 450) {
            val rx = ((i * 73) % width).toFloat()
            val ry = ((i * 137) % height).toFloat()
            val rr = (width * 0.004f) + ((i % 5) * width * 0.0018f)
            canvas.drawCircle(rx, ry, rr, reliefPaint)
        }

        canvas.restore()

        // 5. Crisp coastline definition stroke
        val coastStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = width * 0.0022f
            color = Color(0xFF72C3F0).copy(alpha = 0.45f).toArgb()
        }
        continents.forEach { canvas.drawPath(it, coastStroke) }

        // 6. Polar snow caps (Antarctica & Arctic ice)
        val icePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color(0xFFE6F0FA).copy(alpha = 0.88f).toArgb()
        }
        canvas.drawRect(0f, height * 0.91f, width.toFloat(), height.toFloat(), icePaint)
        canvas.drawRect(0f, 0f, width.toFloat(), height * 0.045f, icePaint)

        // 7. Wispy semi-transparent satellite cloud swirls (kept light so continents stay crisp)
        val cloudPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            color = Color.White.copy(alpha = 0.24f).toArgb()
        }
        val swirlCenters = listOf(
            Offset(width * 0.44f, height * 0.26f),
            Offset(width * 0.34f, height * 0.54f),
            Offset(width * 0.62f, height * 0.64f),
            Offset(width * 0.20f, height * 0.36f),
            Offset(width * 0.78f, height * 0.32f)
        )
        swirlCenters.forEach { sc ->
            for (ring in 1..4) {
                cloudPaint.strokeWidth = width * (0.006f - ring * 0.0008f)
                val r = width * (0.014f * ring)
                canvas.drawArc(
                    sc.x - r * 1.4f, sc.y - r * 0.8f,
                    sc.x + r * 1.4f, sc.y + r * 0.8f,
                    (ring * 45f), 195f, false, cloudPaint
                )
            }
        }

        return bitmap
    }
}

/**
 * Android 13+ (API 33+) AGSL RuntimeShader for true spherical curvature projection,
 * bump-lit continent relief, and directional sunlight shading.
 */
private const val SPHERICAL_EARTH_AGSL = """
    uniform float2 uResolution;
    uniform float uYawRad;
    uniform float uTiltRad;
    uniform shader uEarthTex;

    const float PI = 3.14159265359;

    half4 main(float2 fragCoord) {
        float2 uv = (fragCoord / uResolution) * 2.0 - 1.0;
        float r2 = dot(uv, uv);
        if (r2 > 1.0) {
            return half4(0.0);
        }

        // Unit sphere normal (x right, y up, z toward camera)
        float z = sqrt(1.0 - r2);
        float3 n = float3(uv.x, -uv.y, z);

        // Axial tilt rotation around X
        float ct = cos(uTiltRad);
        float st = sin(uTiltRad);
        float3 nt = float3(n.x, n.y * ct - n.z * st, n.y * st + n.z * ct);

        // Longitude & latitude spherical mapping
        float lon = atan(nt.x, nt.z) + uYawRad;
        float lat = asin(clamp(nt.y, -1.0, 1.0));

        float u = fract(lon / (2.0 * PI) + 0.5);
        float v = 0.5 - (lat / PI);

        // Sample equirectangular procedural Earth texture (1024x512)
        half4 texColor = uEarthTex.eval(float2(u * 1024.0, v * 512.0));

        // Directional studio sunlight from upper-left front
        float3 lightDir = normalize(float3(-0.55, 0.58, 0.72));
        float diffuse = max(dot(n, lightDir), 0.0);
        float ambient = 0.42;
        float shade = ambient + diffuse * 0.78;

        // Ocean specular sun glint (stronger where blue > green/red)
        float3 viewDir = float3(0.0, 0.0, 1.0);
        float3 halfVec = normalize(lightDir + viewDir);
        float specAngle = max(dot(n, halfVec), 0.0);
        float isOcean = clamp((texColor.b - texColor.r) * 2.5, 0.0, 1.0);
        float specular = pow(specAngle, 28.0) * 0.48 * isOcean;

        // Edge limb darkening for authentic 3D globe depth
        float limb = pow(z, 0.36);

        float3 finalRgb = (texColor.rgb * shade + float3(specular)) * limb;
        return half4(finalRgb, 1.0);
    }
"""