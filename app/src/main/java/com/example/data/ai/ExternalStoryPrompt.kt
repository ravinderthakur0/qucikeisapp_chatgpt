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

private val providers = listOf("ChatGPT", "Perplexity", "Grok")
private val placeholder = Regex("""\[([A-Z_]+)]""")

private class ResearchInstructions(context: Context, remote: String) {
    private val defaults = context.assets.open("default-research.json").bufferedReader().use { JSONObject(it.readText()) }
    private val configured = runCatching { JSONObject(remote) }.getOrNull()?.takeIf { it.optInt("version") == 2 }
    val legacy = remote.takeIf { configured == null && it.isNotBlank() }
    val fallback = if (remote.isBlank()) {
        context.assets.open("master-prompt.txt").bufferedReader().use { it.readText().trim() }
    } else null

    fun instruction(key: String): String =
        configured?.optString(key)?.takeUnless(String::isBlank) ?: defaults.getString(key)

    fun shared(): List<String> = listOf(instruction("shared"), instruction("evidence"), legacy ?: fallback.orEmpty())
        .filter(String::isNotBlank)
}

fun defaultResearchInstructions(context: Context, remoteMaster: String): String {
    val instructions = ResearchInstructions(context, remoteMaster)
    return (instructions.shared() + providers.map { it + "\n" + instructions.instruction(it) }).joinToString("\n\n")
}

fun buildStoryPrompt(context: Context, article: Article, customPrompt: String, remoteMaster: String, provider: String = ""): String {
    val fields = articlePromptFields(article)
    val instructions = ResearchInstructions(context, remoteMaster)
    fun bind(text: String) = placeholder.replace(text) { match ->
        fields[match.groupValues[1]]?.ifBlank { "Unknown" } ?: match.value
    }
    val selectedProvider = provider.takeIf { it in providers } ?: "Grok"
    val base = instructions.shared() + instructions.instruction(selectedProvider)
    var additional = customPrompt.trim()
    (base + defaultResearchInstructions(context, remoteMaster)).forEach { default ->
        additional = additional.removePrefix(default.trim()).trim()
    }
    return buildString {
        base.forEach { appendLine(bind(it)) }
        if (additional.isNotBlank()) appendLine("Reader preferences: " + additional)
        appendLine("Article context:")
        fields.forEach { (key, value) -> if (value.isNotBlank()) appendLine("$key: $value") }
    }.trim()
}
