package com.example.ui.glass

import android.graphics.Bitmap
import android.content.res.Resources
import android.graphics.BitmapShader
import android.graphics.Paint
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
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalContext
import android.graphics.BitmapFactory
import com.example.R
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

@Composable
internal fun RecessedGlassEarthButton(
    visible: Boolean,
    modifier: Modifier = Modifier,
    size: Dp = 48.dp,
    contentDescriptionText: String = "AI research",
    onClick: () -> Unit
) {
    val haptics = LocalHapticFeedback.current

    val motion = visible && glassMotionAllowed()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val interaction = remember { MutableInteractionSource() }
    val isPressed by interaction.collectIsPressedAsState()
    val resources = LocalContext.current.resources
    val earthBitmap = remember(resources) { earthTexture(resources) }
    val projection = remember(earthBitmap) { lazy { EarthSoftwareProjection(earthBitmap) } }
    val earthShader = remember(earthBitmap) {
        BitmapShader(earthBitmap, Shader.TileMode.REPEAT, Shader.TileMode.CLAMP)
    }
    val earthPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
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
    var earthYawDeg by remember { mutableFloatStateOf(10f) }   // Starts centered on Atlantic / Africa / South America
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
                .size(size - 8.dp)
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
                // The sphere sits below the edge of the glass socket.
                drawRotatingEarthSphere(
                    center = center,
                    radius = radius * .92f,
                    yawDeg = earthYawDeg,
                    projection = projection,
                    earthShader = earthShader,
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
    projection: Lazy<EarthSoftwareProjection>,
    earthShader: BitmapShader,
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
        val globe = projection.value.frame(yawDeg)
        canvas.drawBitmap(globe, null, android.graphics.RectF(center.x - radius, center.y - radius,
            center.x + radius, center.y + radius), earthPaint)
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
 * Android 13+ (API 33+) AGSL RuntimeShader for true spherical curvature projection,
 * bump-lit continent relief, and directional sunlight shading.
 */
private var cachedEarth: Bitmap? = null

private fun earthTexture(resources: Resources): Bitmap =
    cachedEarth ?: BitmapFactory.decodeResource(resources, R.drawable.quickies_earth).also { cachedEarth = it }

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

        // Sample the equirectangular Natural Earth texture (1024x512)
        half4 texColor = uEarthTex.eval(float2(u * 1024.0, v * 512.0));

        // Directional studio sunlight from upper-left front
        float3 lightDir = normalize(float3(-0.55, 0.58, 0.72));
        float diffuse = max(dot(n, lightDir), 0.0);
        float ambient = 0.59;
        float shade = ambient + diffuse * 0.68;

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