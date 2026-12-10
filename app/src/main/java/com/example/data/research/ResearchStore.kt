package com.example.data.research

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

internal data class ResearchPrompt(val name: String, val instructions: String)

internal val samplePrompts = listOf(
    ResearchPrompt("Independent news analyst",
        "Write a neutral report: about 60 words in simple language; what, when, where, who, why and significance; " +
            "timeline; documented perspectives; Canadian impact where relevant; fact check; confirmed versus unverified; " +
            "missing information and citations. Distinguish allegations, opinions, predictions and evidence."),
    ResearchPrompt("Quick explanation",
        "Explain simply and neutrally what happened, why it happened and matters, who is affected, " +
            "what could happen next, and cite the evidence. Keep it concise."),
    ResearchPrompt("", ""),
    ResearchPrompt("", "")
)

internal data class ResearchTurn(val question: String, val answer: String)
internal data class ResearchRecord(
    val id: String, val topic: String, val articleId: String, val modelId: String, val prompt: String,
    val date: Long, val evidence: ResearchEvidence, val report: String, val settings: String = "",
    val usedSources: Set<Int> = emptySet(), val turns: List<ResearchTurn> = emptyList(),
    val status: String = "Completed", val limited: Boolean = false
)

internal class ResearchStore(context: Context) {
    private val prefs = context.getSharedPreferences("local_research_preferences", Context.MODE_PRIVATE)
    private val history = AtomicFile(File(context.noBackupFilesDir, "local-research.json"))

    fun settings(): ResearchSettings = ResearchSettings(
        mode = runCatching { ResearchMode.valueOf(prefs.getString("mode", "CUSTOM").orEmpty()) }.getOrDefault(ResearchMode.AUTOMATIC),
        count = prefs.getInt("count", 15), historyDays = prefs.getInt("days", 30), seconds = prefs.getInt("seconds", -1),
        length = prefs.getString("length", "Medium").orEmpty(),
        geography = prefs.getString("geography", "Automatic").orEmpty(),
        sourceLanguage = prefs.getString("source_language", "Automatic").orEmpty(),
        outputLanguage = prefs.getString("output_language", "Automatic").orEmpty(),
        batterySaver = prefs.getBoolean("battery_saver", false), offline = prefs.getBoolean("offline", false)
    )

    fun saveSettings(value: ResearchSettings) {
        prefs.edit().putString("mode", value.mode.name).putInt("count", value.count).putInt("days", value.historyDays)
            .putInt("seconds", value.seconds).putString("length", value.length).putString("geography", value.geography)
            .putString("source_language", value.sourceLanguage).putString("output_language", value.outputLanguage)
            .putBoolean("battery_saver", value.batterySaver).putBoolean("offline", value.offline).apply()
    }

    fun importLegacyPrompt(instructions: String) {
        if (!prefs.getBoolean("imported_legacy_prompt", false)) {
            if (instructions.isNotBlank() && !prefs.contains("prompt_text_2")) {
                savePrompt(2, ResearchPrompt("My existing instructions", instructions))
                defaultPrompt = 2
            }
            prefs.edit().putBoolean("imported_legacy_prompt", true).apply()
        }
    }

    fun prompts(): List<ResearchPrompt> = samplePrompts.mapIndexed { index, default ->
        ResearchPrompt(prefs.getString("prompt_name_$index", default.name).orEmpty(),
            prefs.getString("prompt_text_$index", default.instructions).orEmpty())
    }

    fun savePrompt(index: Int, prompt: ResearchPrompt) {
        prefs.edit().putString("prompt_name_$index", prompt.name).putString("prompt_text_$index", prompt.instructions).apply()
    }

    var defaultPrompt: Int
        get() = prefs.getInt("default_prompt", 0).coerceIn(samplePrompts.indices)
        set(value) { prefs.edit().putInt("default_prompt", value).apply() }

    fun savePending(request: ResearchRequest?) {
        val article = request?.article
        val editor = prefs.edit()
        if (request == null || article == null) editor.remove("pending_card_research")
        else editor.putString("pending_card_research", JSONObject()
            .put("article", article.id).put("headline", article.headline).put("summary", article.summary)
            .put("url", article.originalUrl).put("publisher", article.publisher).put("author", article.author)
            .put("category", article.category).put("publishedAtMs", article.publishedAtMs)
            .put("publishedAtIso", article.publishedAtIso).put("model", request.model.id)
            .put("strength", request.strength.name).put("cap", request.settings.articleCap)
            .put("promptName", request.prompt.name).put("prompt", request.prompt.instructions).toString())
        editor.apply()
    }

    fun pending(): ResearchRequest? = runCatching {
        val item = JSONObject(prefs.getString("pending_card_research", null) ?: return null)
        val model = researchModels.firstOrNull { it.id == item.getString("model") } ?: return null
        val strength = ResearchStrength.valueOf(item.getString("strength"))
        val article = com.example.model.Article(id = item.getString("article"), headline = item.getString("headline"),
            summary = item.optString("summary"), originalUrl = item.optString("url"), publisher = item.optString("publisher"),
            author = item.optString("author").takeIf(String::isNotBlank), category = item.optString("category"),
            publishedAtMs = item.optLong("publishedAtMs"), publishedAtIso = item.optString("publishedAtIso"))
        ResearchRequest(article.headline, article, emptyList(), model, strength.settings(model, item.optInt("cap", 40)),
            ResearchPrompt(item.optString("promptName"), item.getString("prompt")), strength = strength)
    }.getOrNull()

    var strength: ResearchStrength
        get() = runCatching { ResearchStrength.valueOf(prefs.getString("research_strength", "HIGH").orEmpty()) }
            .getOrDefault(ResearchStrength.HIGH)
        set(value) { prefs.edit().putString("research_strength", value.name).apply() }

    var selectedModel: String?
        get() = prefs.getString("model", null)
        set(value) { prefs.edit().putString("model", value).apply() }

    var automaticModel: Boolean
        get() = prefs.getBoolean("auto_model", true)
        set(value) { prefs.edit().putBoolean("auto_model", value).apply() }

    var wifiOnly: Boolean
        get() = prefs.getBoolean("wifi_only", true)
        set(value) { prefs.edit().putBoolean("wifi_only", value).apply() }

    @Synchronized
    fun records(): List<ResearchRecord> = runCatching {
        JSONArray(history.readFully().toString(Charsets.UTF_8)).objects().mapNotNull { runCatching { it.record() }.getOrNull() }
    }.getOrDefault(emptyList())

    @Synchronized
    fun save(record: ResearchRecord) {
        write((listOf(record) + records().filterNot { it.id == record.id }).take(12))
    }

    @Synchronized
    fun remove(id: String) = write(records().filterNot { it.id == id })

    @Synchronized
    fun clear() = history.delete()

    private fun write(records: List<ResearchRecord>) {
        val output = history.startWrite()
        try {
            output.write(JSONArray(records.map { it.json() }).toString().toByteArray(Charsets.UTF_8))
            history.finishWrite(output)
        } catch (failure: Exception) {
            history.failWrite(output)
            throw failure
        }
    }
}

private fun JSONArray.objects() = (0 until length()).mapNotNull(::optJSONObject)

private fun ResearchSource.json() = JSONObject().put("url", url).put("title", title).put("publisher", publisher)
    .put("publication", publication).put("text", text).put("status", status.name).put("country", country)
    .put("language", language).put("official", official).put("provider", discoveredBy)

private fun JSONObject.source(): ResearchSource? = canonicalEvidenceUrl(optString("url"))?.let { url ->
    ResearchSource(url, optString("title"), optString("publisher"), optLong("publication"), optString("text"),
        Retrieval.valueOf(getString("status")), optString("country"), optString("language"), optBoolean("official"), optString("provider"))
}

private fun ResearchRecord.json() = JSONObject().put("id", id).put("topic", topic).put("article", articleId)
    .put("model", modelId).put("prompt", prompt).put("date", date).put("report", report).put("settings", settings)
    .put("sources", JSONArray(evidence.sources.map { it.json() })).put("discovered", evidence.discovered)
    .put("retrieved", evidence.retrieved).put("unavailable", evidence.unavailable).put("elapsed", evidence.elapsedMs)
    .put("status", status).put("limited", limited)
    .put("used_sources", JSONArray(usedSources.toList()))
    .put("turns", JSONArray(turns.map { JSONObject().put("question", it.question).put("answer", it.answer) }))

private fun JSONObject.record() = ResearchRecord(
    getString("id"), getString("topic"), optString("article"), getString("model"), getString("prompt"), getLong("date"),
    ResearchEvidence(getJSONArray("sources").objects().mapNotNull { it.source() }, getInt("discovered"), getInt("retrieved"),
        getInt("unavailable"), getLong("elapsed")), getString("report"), optString("settings"),
    optJSONArray("used_sources")?.let { ids -> (0 until ids.length()).map(ids::optInt).toSet() }.orEmpty(),
    optJSONArray("turns")?.objects().orEmpty().map { ResearchTurn(it.getString("question"), it.getString("answer")) },
    optString("status", "Completed"), optBoolean("limited")
)
