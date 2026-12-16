package com.example.daily

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin

@Composable
internal fun WeatherGlassIcon(code: Int, animate: Boolean, iconSize: Dp = 98.dp) {
    val sun = code in setOf(0, 1, 2, 3, 6, 7, 8)
    val night = code in setOf(30, 31, 32, 33, 36, 37, 38, 39)
    val clouds = code in setOf(1, 2, 3, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 28, 32, 33, 36, 37, 38, 39, 46, 47)
    val snow = code in setOf(7, 8, 15, 16, 17, 18, 37, 38)
    val rain = weatherIconHasRain(code)
    val fog = code == 24
    if (!sun && !night && !clouds && !fog) return
    val phase = if (animate) {
        val weatherMotion = rememberInfiniteTransition(label = "weather motion")
        weatherMotion.animateFloat(0f, 1f, infiniteRepeatable(tween(1400, easing = LinearEasing)),
            label = "weather phase").value
    } else 0f
    Canvas(Modifier.size(iconSize)) {
        val unit = size.minDimension
        val center = Offset(unit * .44f, unit * .42f)
        if (sun) {
            drawCircle(Brush.radialGradient(listOf(Color(0x6DFFBC61), Color.Transparent), center, unit * .47f), unit * (.44f + .03f * cos(phase * 2f * Math.PI).toFloat()), center)
            repeat(8) { point ->
                val angle = point * Math.PI / 4
                val direction = Offset(cos(angle).toFloat(), sin(angle).toFloat())
                drawLine(Color(0xFFEAA749), center + direction * (unit * .28f),
                    center + direction * (unit * .33f), unit * .028f, androidx.compose.ui.graphics.StrokeCap.Round)
            }
            litSphere(center, unit * .25f, Color(0xFFFFF5B7), Color(0xFFE3963B))
        }
        if (night) litSphere(center, unit * .25f, Color(0xFFFBF2DB), Color(0xFF9BA6CE))
        if (clouds) {
            val y = unit * (.59f + .015f * sin(phase * 2f * Math.PI).toFloat())
            litSphere(Offset(unit * .71f, y), unit * .18f, Color.White, Color(0xFF92A4CA))
            litSphere(Offset(unit * .53f, y - unit * .08f), unit * .23f, Color.White, Color(0xFF8D9EC1))
            litSphere(Offset(unit * .35f, y + unit * .025f), unit * .16f, Color(0xFFFBFCFF), Color(0xFF8FA8CB))
        }
        if (fog) {
            drawCircle(Brush.radialGradient(listOf(Color(0xBECAE3F5), Color.Transparent), center, unit * .47f),
                radius = unit * .47f, center = center)
            repeat(4) { band ->
                val drift = unit * .10f * sin(phase * 2f * Math.PI + band * .9f).toFloat()
                val y = unit * (.29f + .12f * band)
                val start = Offset(unit * (.12f + .08f * (band % 2)) + drift, y)
                val end = start + Offset(unit * (.59f - .07f * (band % 2)), 0f)
                drawLine(Brush.linearGradient(listOf(Color(0x54A6C4DB), Color(0xFFE6F3FA), Color(0x70839FB8)), start, end),
                    start, end, strokeWidth = unit * .065f, cap = androidx.compose.ui.graphics.StrokeCap.Round)
            }
        }
        if (rain || snow) repeat(3) { dot ->
            val x = unit * (.37f + dot * .17f)
            val fall = (phase + dot / 3f) % 1f
            if (rain) drawLine(Color(0xFF4683B7).copy(alpha = 1f - .6f * fall),
                Offset(x, unit * (.75f + .12f * fall)), Offset(x - unit * .05f, unit * (.84f + .12f * fall)),
                unit * .023f, androidx.compose.ui.graphics.StrokeCap.Round)
            if (snow) drawCircle(Color(0xFFB7D6EF), unit * .027f, Offset(x + unit * .055f, unit * (.83f + .10f * fall)))
        }
    }
}

internal fun weatherIconSupported(code: Int): Boolean = code in 0..3 || code in 6..19 ||
    code == 24 || code == 28 || code in 30..33 || code in 36..39 || code in 46..47

internal fun weatherIconHasRain(code: Int): Boolean = code in setOf(6, 7, 9, 11, 12, 13, 14, 15, 19, 28, 36, 37, 39, 46, 47)

private fun DrawScope.litSphere(center: Offset, radius: Float, light: Color, shade: Color) {
    drawCircle(Brush.radialGradient(listOf(light, light, shade), center - Offset(radius * .32f, radius * .35f), radius * 1.43f),
        radius, center)
}

internal fun weatherIllustration(description: String?, fallback: Int?, now: java.time.Instant,
    sunrise: java.time.Instant?, sunset: java.time.Instant?, daylight: Boolean? = null): Int? {
    val night = daylight?.not() ?: (sunrise != null && sunset != null && (now < sunrise || now >= sunset))
    val condition = description.orEmpty().lowercase(java.util.Locale.ROOT)
    return when {
        "thunder" in condition -> if (night) 39 else 19
        "freezing" in condition && ("rain" in condition || "drizzle" in condition) -> 14
        "drizzle" in condition -> 28
        "rain" in condition || "shower" in condition && "snow" !in condition -> 12
        "snow" in condition || "flurr" in condition || "sleet" in condition -> 16
        "fog" in condition || "mist" in condition || "haze" in condition -> 24
        "partly" in condition || "mainly clear" in condition -> if (night) 32 else 2
        "cloud" in condition || "overcast" in condition -> 10
        "sunny" in condition || "clear" in condition || "fair" in condition -> if (night) 30 else 0
        else -> fallback
    }
}
