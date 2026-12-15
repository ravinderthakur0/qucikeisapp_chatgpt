package com.example.daily

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin

@Composable
internal fun WeatherGlassIcon(code: Int) {
    val sun = code in setOf(0, 1, 2, 3, 6, 7, 8)
    val night = code in setOf(30, 31, 32, 33, 36, 37, 38, 39)
    val clouds = code in setOf(1, 2, 3, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 32, 33, 36, 37, 38, 39, 46, 47)
    val snow = code in setOf(7, 8, 15, 16, 17, 18, 37, 38)
    val rain = code in setOf(6, 7, 11, 12, 13, 14, 15, 19, 36, 37, 39, 46, 47)
    if (!sun && !night && !clouds) return
    Canvas(Modifier.size(76.dp)) {
        val unit = size.minDimension
        val center = Offset(unit * .44f, unit * .42f)
        if (sun) {
            drawCircle(Brush.radialGradient(listOf(Color(0x6DFFBC61), Color.Transparent), center, unit * .47f), unit * .47f, center)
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
            val y = unit * .59f
            litSphere(Offset(unit * .71f, y), unit * .18f, Color.White, Color(0xFF92A4CA))
            litSphere(Offset(unit * .53f, y - unit * .08f), unit * .23f, Color.White, Color(0xFF8D9EC1))
            litSphere(Offset(unit * .35f, y + unit * .025f), unit * .16f, Color(0xFFFBFCFF), Color(0xFF8FA8CB))
        }
        if (rain || snow) repeat(3) { dot ->
            val x = unit * (.37f + dot * .17f)
            if (rain) drawLine(Color(0xFF4683B7), Offset(x, unit * .78f), Offset(x - unit * .05f, unit * .89f),
                unit * .023f, androidx.compose.ui.graphics.StrokeCap.Round)
            if (snow) drawCircle(Color(0xFFB7D6EF), unit * .027f, Offset(x + unit * .055f, unit * .93f))
        }
    }
}

private fun DrawScope.litSphere(center: Offset, radius: Float, light: Color, shade: Color) {
    drawCircle(Brush.radialGradient(listOf(light, light, shade), center - Offset(radius * .32f, radius * .35f), radius * 1.43f),
        radius, center)
}
