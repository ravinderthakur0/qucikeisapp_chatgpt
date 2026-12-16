package com.example.daily

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import com.example.ui.theme.MapleCrimson

@Composable
internal fun DailySectionPreferences(dark: Boolean, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val data = remember(context) { DailyData(context.applicationContext) }
    val sections = remember { mutableStateMapOf<String, Boolean>().apply { dailySections.forEach { put(it, data.enabled(it)) } } }
    val text = if (dark) Color(0xFFF5F5F7) else Color(0xFF18212E)
    val background = if (dark) Color(0xFF222329) else Color(0xFFFAFAFC)
    val offTrack = if (dark) Color(0xFF41444F) else Color(0xFFE2E4EB)
    val offThumb = if (dark) Color(0xFFCDD1DC) else Color(0xFF616979)

    Dialog(onDismissRequest = onDismiss) {
        BoxWithConstraints(Modifier.windowInsetsPadding(WindowInsets.safeDrawing)) {
            Surface(Modifier.fillMaxWidth().heightIn(max = maxHeight), shape = RoundedCornerShape(24.dp),
                color = background, contentColor = text) {
                Column(Modifier.padding(horizontal = 16.dp)) {
                    Text("Quickies Daily", Modifier.padding(top = 16.dp, bottom = 5.dp),
                        style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
                        dailySections.forEach { name ->
                            val checked = sections.getValue(name)
                            val label = if (name == "Public holiday") "Holidays and festivals" else name
                            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                .toggleable(checked, role = Role.Switch, onValueChange = {
                                    sections[name] = it
                                    data.setEnabled(name, it)
                                }),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                                Switch(checked, onCheckedChange = null, colors = SwitchDefaults.colors(
                                    checkedThumbColor = Color.White, checkedTrackColor = MapleCrimson,
                                    uncheckedThumbColor = offThumb, uncheckedTrackColor = offTrack,
                                    uncheckedBorderColor = offThumb))
                            }
                        }
                    }
                    HorizontalDivider(color = offTrack)
                    Row(Modifier.fillMaxWidth().padding(vertical = 5.dp),
                        horizontalArrangement = Arrangement.End) {
                        TextButton(onClick = onDismiss, colors = ButtonDefaults.textButtonColors(
                            contentColor = if (dark) Color(0xFFFF8A91) else MapleCrimson)) {
                            Text("Done", fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
        }
    }
}
