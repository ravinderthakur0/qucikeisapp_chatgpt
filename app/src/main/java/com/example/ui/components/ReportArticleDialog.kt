package com.example.ui.components

import android.content.Intent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import com.example.model.Article
import org.json.JSONArray
import org.json.JSONObject

@Composable
internal fun ReportArticleDialog(article: Article, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val reasons = listOf("Incorrect or misleading", "Broken link or image", "Inappropriate content", "Other")
    var reason by rememberSaveable { mutableStateOf(reasons.first()) }
    var note by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Report article") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Text("Choose a reason and a recipient in the share sheet. Quickies keeps a copy on this device.")
                reasons.forEach { option ->
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 48.dp)
                            .selectable(option == reason, role = Role.RadioButton) { reason = option },
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        RadioButton(option == reason, onClick = null)
                        Text(option)
                    }
                }
                OutlinedTextField(note, { note = it.take(500) }, label = { Text("Details (optional)") }, maxLines = 3)
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val report = JSONObject().put("id", article.id).put("url", article.originalUrl)
                    .put("headline", article.headline).put("reason", reason)
                    .put("details", note.trim()).put("time", System.currentTimeMillis())
                val prefs = context.getSharedPreferences("quickies_article_reports", 0)
                val previous = runCatching { JSONArray(prefs.getString("reports", "[]")) }.getOrElse { JSONArray() }
                val history = JSONArray().put(report)
                for (index in 0 until minOf(previous.length(), 49)) history.put(previous.optJSONObject(index))
                prefs.edit { putString("reports", history.toString()) }
                val body = listOf("Article: ${article.headline}", "Publisher: ${article.publisher}",
                    article.originalUrl, "Reason: $reason", note.trim()).filter(String::isNotBlank).joinToString("\n")
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_SUBJECT, "Quickies article report").putExtra(Intent.EXTRA_TEXT, body)
                context.startActivity(Intent.createChooser(send, "Share article report"))
                onDismiss()
            }) { Text("Share report") }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } }
    )
}
