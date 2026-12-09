package com.example.data.research

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.coroutines.coroutineContext

internal data class ExternalResearchConfig(val endpoint: String, val model: String, val key: String)

internal class ExternalResearchSettings(context: Context) {
    private val prefs = context.getSharedPreferences("external_research_api", Context.MODE_PRIVATE)
    private val alias = "quickies-external-research"

    fun metadata() = prefs.getString("endpoint", "").orEmpty() to prefs.getString("model", "").orEmpty()

    fun configured() = prefs.getString("secret", null) != null

    fun save(config: ExternalResearchConfig) {
        val endpoint = requireNotNull(canonicalEvidenceUrl(config.endpoint)) { "Enter a public HTTPS API URL." }
        require(config.model.isNotBlank()) { "Enter the provider’s model identifier." }
        val secret = if (config.key.isNotBlank()) encrypt(config.key)
            else prefs.getString("secret", null).takeIf { metadata().first == endpoint }
        require(secret != null) { "Enter your provider API key." }
        prefs.edit().putString("endpoint", endpoint).putString("model", config.model.trim()).putString("secret", secret).apply()
    }

    fun read(): ExternalResearchConfig {
        val (endpoint, model) = metadata()
        val secret = checkNotNull(prefs.getString("secret", null)) { "Configure an optional API first." }
        val (iv, data) = secret.split(':', limit = 2)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
        return ExternalResearchConfig(endpoint, model, cipher.doFinal(Base64.decode(data, Base64.NO_WRAP)).toString(Charsets.UTF_8))
    }

    fun clear() {
        prefs.edit().clear().apply()
        KeyStore.getInstance("AndroidKeyStore").apply { load(null); deleteEntry(alias) }
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" +
            Base64.encodeToString(cipher.doFinal(value.toByteArray(Charsets.UTF_8)), Base64.NO_WRAP)
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        return store.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build())
            }.generateKey()
    }
}

internal class ExternalResearchApi(private val config: ExternalResearchConfig) {
    val modelLabel get() = "External · ${config.model}"
    private val client = OkHttpClient.Builder().followRedirects(false).followSslRedirects(false)
        .connectTimeout(12, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).callTimeout(100, TimeUnit.SECONDS).build()

    suspend fun generate(instructions: String, prompt: String, onText: (String) -> Unit): String = withContext(Dispatchers.IO) {
        val endpoint = requireNotNull(canonicalEvidenceUrl(config.endpoint)) { "Enter a public HTTPS API URL." }
        val payload = JSONObject().put("model", config.model).put("stream", true).put("max_tokens", 400)
            .put("messages", JSONArray(listOf(
                JSONObject().put("role", "system").put("content", instructions),
                JSONObject().put("role", "user").put("content", prompt)
            )))
        val request = Request.Builder().url(endpoint).header("Authorization", "Bearer ${config.key}")
            .header("Accept", "text/event-stream")
            .post(payload.toString().toRequestBody("application/json".toMediaType())).build()
        client.newCall(request).useWhileActive { call ->
            call.execute().use { response ->
                check(response.isSuccessful) { "The external API returned HTTP ${response.code}." }
                val body = checkNotNull(response.body)
                val lines = body.source()
                val output = StringBuilder()
                var received = 0L
                while (received < 384_000L) {
                    coroutineContext.ensureActive()
                    if (lines.exhausted()) break
                    val line = lines.readUtf8LineStrict(32_000L)
                    received += line.length + 1
                    if (!line.startsWith("data:")) continue
                    val event = line.removePrefix("data:").trim()
                    if (event == "[DONE]") break
                    val segment = JSONObject(event).optJSONArray("choices")?.optJSONObject(0)?.optJSONObject("delta")
                    if (segment?.isNull("content") == false) {
                        output.append(segment.optString("content"))
                        onText(output.toString())
                    }
                }
                output.toString()
            }
        }
    }
}
