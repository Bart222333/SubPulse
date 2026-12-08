package com.subpulse.android

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit

data class ParsedTrafficInfo(
    val upload: Long,
    val download: Long,
    val total: Long,
    val expire: Long?
)

object SubscriptionFetcher {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    suspend fun fetchTraffic(urlString: String, userAgent: String): Result<ParsedTrafficInfo> =
        withContext(Dispatchers.IO) {
            val trimmed = urlString.trim()
            if (!trimmed.startsWith("http://") && !trimmed.startsWith("https://")) {
                return@withContext Result.failure(IllegalArgumentException("订阅链接格式无效"))
            }

            val ua = userAgent.trim().ifEmpty { "clash.meta" }
            val request = Request.Builder()
                .url(trimmed)
                .header("User-Agent", ua)
                .header("Accept", "*/*")
                .get()
                .build()

            try {
                client.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) {
                        return@withContext Result.failure(
                            IllegalStateException("服务器返回错误（HTTP ${response.code}）")
                        )
                    }
                    val header = response.header("Subscription-Userinfo")
                        ?: response.header("subscription-userinfo")
                        ?: return@withContext Result.failure(
                            IllegalStateException("未返回流量响应头（Subscription-Userinfo）")
                        )
                    val parsed = parseUserInfoHeader(header)
                        ?: return@withContext Result.failure(
                            IllegalStateException("无法解析流量响应头")
                        )
                    Result.success(parsed)
                }
            } catch (e: Exception) {
                Result.failure(IllegalStateException("网络请求失败：${e.message ?: "未知错误"}"))
            }
        }

    fun parseUserInfoHeader(header: String): ParsedTrafficInfo? {
        val values = mutableMapOf<String, Long>()
        header.split(";").forEach { part ->
            val kv = part.split("=", limit = 2)
            if (kv.size == 2) {
                val key = kv[0].trim().lowercase()
                val rawVal = kv[1].trim()
                val parsed = rawVal.toLongOrNull() ?: rawVal.toDoubleOrNull()?.toLong()
                if (parsed != null) {
                    values[key] = parsed
                }
            }
        }
        val total = values["total"] ?: return null
        return ParsedTrafficInfo(
            upload = values["upload"] ?: 0L,
            download = values["download"] ?: 0L,
            total = total,
            expire = values["expire"]
        )
    }
}
