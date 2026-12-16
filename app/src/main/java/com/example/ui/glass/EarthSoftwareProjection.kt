package com.example.ui.glass

import android.graphics.Bitmap
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Software sphere for devices without hardware AGSL. Only longitude changes between frames. */
internal class EarthSoftwareProjection(private val texture: Bitmap) {
    private val side = 72
    private val count = side * side
    private val output = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
    private val source = IntArray(texture.width * texture.height).also {
        texture.getPixels(it, 0, texture.width, 0, 0, texture.width, texture.height)
    }
    private val longitude = IntArray(count)
    private val latitude = IntArray(count)
    private val light = IntArray(count)
    private val pixels = IntArray(count)
    private var previous = Int.MIN_VALUE

    init {
        val tilt = -.18
        for (i in 0 until count) {
            val x = (i % side + .5) * 2 / side - 1
            val y = 1 - (i / side + .5) * 2 / side
            val distance = x * x + y * y
            if (distance >= 1) continue
            val z = sqrt(1 - distance)
            val height = y * cos(tilt) - z * sin(tilt)
            val depth = y * sin(tilt) + z * cos(tilt)
            longitude[i] = ((atan2(x, depth) / (2 * PI) + .5) * texture.width).toInt()
            latitude[i] = ((.5 - asin(height.coerceIn(-1.0, 1.0)) / PI) * texture.height)
                .toInt().coerceIn(0, texture.height - 1) * texture.width
            light[i] = ((.55 + .67 * (-.51 * x + .53 * y + .68 * z).coerceAtLeast(0.0)) * 256).toInt()
        }
    }

    fun frame(yaw: Float): Bitmap {
        val shift = (yaw / 360f * texture.width).roundToInt()
        if (shift == previous) return output
        previous = shift
        for (i in 0 until count) {
            val brightness = light[i]
            if (brightness == 0) continue
            val column = (longitude[i] + shift).mod(texture.width)
            val sample = source[latitude[i] + column]
            val red = ((sample shr 16 and 255) * brightness shr 8).coerceAtMost(255)
            val green = ((sample shr 8 and 255) * brightness shr 8).coerceAtMost(255)
            val blue = ((sample and 255) * brightness shr 8).coerceAtMost(255)
            pixels[i] = (255 shl 24) or (red shl 16) or (green shl 8) or blue
        }
        output.setPixels(pixels, 0, side, 0, 0, side, side)
        return output
    }
}
