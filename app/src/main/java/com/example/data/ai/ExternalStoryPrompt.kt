package com.example.data.ai

import android.content.Context
import com.example.model.Article
import org.json.JSONObject

private fun articlePromptFields(article: Article) = mapOf(
    "HEADLINE" to article.headline.take(300),
    "RSS_DESCRIPTION" to article.summary.take(2_500),
    "CATEGORY" to article.category.take(80),
    "PUBLISHER" to article.publisher.take(120),
    "AUTHOR" to article.author.orEmpty().take(120),
    "DATE" to article.publishedAtIso.take(64),
    "URL" to article.originalUrl.take(1_000)
)

fun buildStoryPrompt(context: Context, article: Article, customPrompt: String, remoteMaster: String, provider: String = ""): String {
    val fields = articlePromptFields(article)
    val master = remoteMaster.ifBlank { context.assets.open("master-prompt.txt").bufferedReader().use { it.readText() } }
    val template = Regex("""\[([A-Z_]+)]""").replace(master) { match ->
        fields[match.groupValues[1]]?.ifBlank { "Unknown" } ?: match.value
    }
    if (provider.isBlank()) return if (customPrompt.isBlank()) template else "$template\nReader preferences: ${customPrompt.take(1_500)}"
    val defaults = context.assets.open("default-research.json").bufferedReader().use { JSONObject(it.readText()) }
    val configured = runCatching { JSONObject(remoteMaster) }.getOrNull()?.takeIf { it.optInt("version") == 2 }
    fun instruction(key: String) = configured?.optString(key)?.takeUnless(String::isBlank) ?: defaults.getString(key)
    return buildString {
        appendLine(instruction("shared"))
        appendLine(instruction(provider.takeIf { it in listOf("ChatGPT", "Perplexity", "Grok") } ?: "Grok"))
        appendLine(defaults.getString("evidence"))
        appendLine("Article context:")
        fields.forEach { (key, value) -> if (value.isNotBlank()) appendLine("$key: $value") }
        if (configured == null && remoteMaster.isNotBlank()) appendLine("Editorial formatting: ${template.take(1_500)}")
        if (customPrompt.isNotBlank()) appendLine("Reader preferences: ${customPrompt.take(600)}")
    }.trim()
}
