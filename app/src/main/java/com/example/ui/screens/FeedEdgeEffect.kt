package com.example.ui.screens

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalContext
import android.provider.Settings
import androidx.compose.ui.unit.dp
import com.example.ui.theme.QuickiesChromeOnPrimary
import com.example.ui.theme.QuickiesChromeSurface
import kotlinx.coroutines.delay

@Composable
internal fun FeedEdgeEffect(state: PagerState, lastStory: String?, onRefresh: () -> Unit, content: @Composable () -> Unit) {
    var pull by remember { mutableFloatStateOf(0f) }
    var cracked by remember(lastStory) { mutableStateOf(false) }
    val limit = with(LocalDensity.current) { 48.dp.toPx() }
    val resolver = LocalContext.current.contentResolver
    val motion = Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    val connection = remember(state, lastStory, limit) {
        object : NestedScrollConnection {
            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (source != NestedScrollSource.UserInput || lastStory == null || available.y == 0f) return Offset.Zero
                val atEnd = !state.canScrollForward && available.y < 0f
                val atStart = !state.canScrollBackward && available.y > 0f
                if (!atEnd && !atStart) return Offset.Zero
                pull = (pull + available.y * .32f).coerceIn(-limit, limit)
                if (atEnd && pull <= -limit * .62f) cracked = true
                return Offset(0f, available.y)
            }
        }
    }
    LaunchedEffect(pull) {
        if (pull != 0f) {
            delay(100)
            pull = 0f
        }
    }
    val stretch by animateFloatAsState(pull, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMediumLow), label = "Feed edge")
    val shellRotation by animateFloatAsState(if (cracked) -12f else 0f, spring(), label = "Cracked egg")
    Box(Modifier.fillMaxSize().nestedScroll(connection)) {
        Box(Modifier.fillMaxSize().graphicsLayer { translationY = if (motion) stretch else 0f }) { content() }
        if (cracked && !state.canScrollForward && !state.isScrollInProgress) {
            Column(
                Modifier.align(Alignment.BottomCenter).padding(bottom = 88.dp)
                    .background(QuickiesChromeSurface, RoundedCornerShape(16.dp))
                    .padding(horizontal = 18.dp, vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text("🐣", Modifier.graphicsLayer { rotationZ = shellRotation }, color = QuickiesChromeOnPrimary)
                Text("You’re caught up", color = QuickiesChromeOnPrimary)
                TextButton({ cracked = false; onRefresh() }) { Text("Refresh stories", color = QuickiesChromeOnPrimary) }
            }
        }
    }
}
