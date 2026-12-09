
package com.example.util

import android.content.Context
import com.example.BuildConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okio.BufferedSink
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

object ApkPushHelper {

    private const val MAX_APK_SIZE = 50_000_000L

    private val client = OkHttpClient.Builder()
        .connectTimeout(30, TimeUnit.SECONDS)
        .writeTimeout(300, TimeUnit.SECONDS)
        .readTimeout(180, TimeUnit.SECONDS)
        .retryOnConnectionFailure(false)
        .build()

    suspend fun pushInstalledApkToTelegram(
        context: Context,
        onProgress: (Long, Long) -> Unit = { _, _ -> },
        onStatus: (String) -> Unit = {}
    ): Result<String> = withContext(Dispatchers.IO) {

        val token = BuildConfig.TELEGRAM_BOT_TOKEN.trim()
        val chatId = BuildConfig.TELEGRAM_CHAT_ID.trim()

        try {
            require(token.isNotBlank() &&
                !token.contains("DEFAULT_VALUE")) {
                "Telegram bot token is missing."
            }

            require(chatId.isNotBlank() &&
                !chatId.contains("DEFAULT_VALUE")) {
                "Telegram Chat ID is missing."
            }

            withContext(Dispatchers.Main) {
                onStatus("Preparing APK...")
            }

            val apk = File(context.applicationInfo.sourceDir)

            require(apk.exists() && apk.canRead()) {
                "Cannot read installed APK."
            }

            require(
                context.applicationInfo.splitSourceDirs.isNullOrEmpty()
            ) {
                "Split APK detected. Standalone APK required."
            }

            val totalBytes = apk.length()

            require(totalBytes > 0) {
                "APK file is empty."
            }

            require(totalBytes <= MAX_APK_SIZE) {
                "APK exceeds Telegram's 50 MB upload limit."
            }

            val sizeMb = "%.2f".format(
                totalBytes / 1048576.0
            )

            val fileName =
                "Quickies-v${BuildConfig.VERSION_NAME}.apk"

            onProgress(0L, totalBytes)

            val apkBody = object : RequestBody() {

                override fun contentType() =
                    "application/vnd.android.package-archive"
                        .toMediaType()

                override fun contentLength() = totalBytes

                override fun writeTo(sink: BufferedSink) {

                    apk.inputStream().use { input ->

                        val buffer = ByteArray(65536)
                        var uploaded = 0L
                        var lastPercent = -1

                        while (true) {

                            val count = input.read(buffer)

                            if (count == -1) break

                            sink.write(buffer, 0, count)

                            uploaded += count

                            val percent =
                                (uploaded * 100 / totalBytes).toInt()

                            if (percent != lastPercent) {
                                lastPercent = percent
                                onProgress(uploaded, totalBytes)
                            }
                        }
                    }

                    sink.flush()
                }
            }

            val multipart = MultipartBody.Builder()
                .setType(MultipartBody.FORM)
                .addFormDataPart("chat_id", chatId)
                .addFormDataPart(
                    "caption",
                    "Quickies APK Update\n" +
                    "Version: ${BuildConfig.VERSION_NAME}\n" +
                    "Build: ${BuildConfig.VERSION_CODE}\n" +
                    "Size: $sizeMb MB"
                )
                .addFormDataPart(
                    "document",
                    fileName,
                    apkBody
                )
                .build()

            withContext(Dispatchers.Main) {
                onStatus(
                    "Uploading directly to Telegram...\n" +
                    "APK size: $sizeMb MB"
                )
            }

            val request = Request.Builder()
                .url(
                    "https://api.telegram.org/bot$token/sendDocument"
                )
                .post(multipart)
                .build()

            val messageId = client.newCall(request)
                .execute().use { response ->

                    val body = response.body
                        ?.string().orEmpty()

                    val json = try {
                        JSONObject(body)
                    } catch (_: Exception) {
                        null
                    }

                    if (!response.isSuccessful ||
                        json?.optBoolean("ok", false) != true
                    ) {

                        val description = json
                            ?.optString("description")
                            ?.takeIf { it.isNotBlank() }
                            ?: body.take(250)

                        throw IllegalStateException(
                            "Telegram HTTP ${response.code}: " +
                            description
                        )
                    }

                    json?.optJSONObject("result")
                        ?.optInt("message_id") ?: 0
                }

            withContext(Dispatchers.Main) {

                onProgress(totalBytes, totalBytes)

                onStatus(
                    "SUCCESS: APK sent directly to Telegram.\n" +
                    "File: $fileName\n" +
                    "Size: $sizeMb MB\n" +
                    "Message ID: $messageId\n" +
                    "Open your Telegram bot to install."
                )
            }

            Result.success(fileName)

        } catch (e: CancellationException) {

            throw e

        } catch (e: Exception) {

            val error = (
                "${e.javaClass.simpleName}: ${e.message}"
            ).let {
                if (token.isNotBlank()) {
                    it.replace(token, "[REDACTED]")
                } else {
                    it
                }
            }

            withContext(Dispatchers.Main) {
                onStatus("ERROR: $error")
            }

            Result.failure(IllegalStateException(error))
        }
    }
}
