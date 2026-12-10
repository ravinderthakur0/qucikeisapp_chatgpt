package com.example.ui.screens

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.research.ResearchStrength
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun StrengthSelector(selected: ResearchStrength, onSelect: (ResearchStrength) -> Unit) {
    var dragging by remember { mutableStateOf(false) }
    var position by remember { mutableFloatStateOf(selected.ordinal.toFloat()) }
    val snapped by animateFloatAsState(selected.ordinal.toFloat(), spring(stiffness = 420f), label = "Strength")
    val value = if (dragging) position else snapped
    Surface(shape = RoundedCornerShape(16.dp), color = Color(0xFF101010), contentColor = Color.White) {
        Column(Modifier.fillMaxWidth().padding(18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text("Quickies ${selected.title}", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(12.dp))
            Box(Modifier.fillMaxWidth().background(Color(0xFF313131), CircleShape).padding(horizontal = 5.dp)) {
                Slider(value = value.coerceIn(0f, 4f), onValueChange = {
                    dragging = true
                    position = it
                    onSelect(ResearchStrength.entries[it.roundToInt().coerceIn(0, 4)])
                }, onValueChangeFinished = { dragging = false }, valueRange = 0f..4f,
                    modifier = Modifier.fillMaxWidth().semantics {
                        contentDescription = "AI strength"
                        stateDescription = selected.title
                    },
                    thumb = { Box(Modifier.size(34.dp).background(Color.White, CircleShape)) },
                    track = {
                        Canvas(Modifier.fillMaxWidth().height(40.dp)) {
                            val knobRadius = 17.dp.toPx()
                            val rtl = layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
                            val active = size.width * value.coerceIn(0f, 4f) / 4f
                            val radius = size.height / 2
                            drawRoundRect(Color(0xFF00A9D6), topLeft = Offset(if (rtl) size.width - active - knobRadius else -knobRadius, 0f),
                                size = Size(active + knobRadius * 2, size.height), cornerRadius = CornerRadius(radius))
                            repeat(5) { index ->
                                val fraction = (if (rtl) 4 - index else index) / 4f
                                drawCircle(if (index <= value) Color(0xFF56C3DE) else Color(0xFF7B7B7B),
                                    radius = 4.dp.toPx(), center = Offset(size.width * fraction, size.height / 2))
                            }
                        }
                    })
            }
        }
    }
}
