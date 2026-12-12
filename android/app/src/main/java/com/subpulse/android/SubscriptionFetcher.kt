package com.subpulse.android

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.util.concurrent.TimeUnit
import kotlin.math.max

object UserAgentPresets {
    val all = listOf(
        "clash.meta",
        "Clash/1.18.0",
        "Shadowrocket/2120",
        "v2rayN/6.40",
        "Stash/2.5.0"
    )
}

data class ParsedTrafficInfo(
    val upload: Long,
    val download: Long,
    val total: Long?, // null 或 0 表示不限流量
    val expire: Long?,
    val webPageUrl: String? = null
)

object SubscriptionFetcher {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    suspend fun fetchTraffic(
        urlString: String,
        userAgent: String,
        autoFallbackUA: Boolean = true
    ): Result<ParsedTrafficInfo> = withContext(Dispatchers.IO) {
        val trimmed = urlString.trim()
        if (!trimmed.startsWith("http://") && !trimmed.startsWith("https://")) {
            return@withContext Result.failure(IllegalArgumentException("订阅链接格式无效"))
        }

        val primaryUA = userAgent.trim().ifEmpty { "clash.meta" }
        val candidates = mutableListOf(primaryUA)
        if (autoFallbackUA) {
            listOf("clash.meta", "Shadowrocket/2120", "Clash/1.18.0").forEach { fb ->
                if (candidates.none { it.equals(fb, ignoreCase = true) }) {
                    candidates.add(fb)
                }
            }
        }

        var lastError: Throwable = IllegalStateException("未返回流量响应头（Subscription-Userinfo）")

        for (ua in candidates) {
            val attempt = tryFetchSingleUA(trimmed, ua)
            if (attempt.isSuccess) {
                return@withContext attempt
            }
            val err = attempt.exceptionOrNull()
            if (err != null) {
                lastError = err
                val msg = err.message ?: ""
                if (msg.startsWith("网络请求失败") || msg.contains("HTTP 401") || msg.contains("HTTP 404") || msg.contains("HTTP 5")) {
                    return@withContext Result.failure(err)
                }
            }
        }
        Result.failure(lastError)
    }

    private fun tryFetchSingleUA(url: String, ua: String): Result<ParsedTrafficInfo> {
        // 1. 先尝试轻量 HEAD 请求，避免下载数 MB 节点配置正文
        try {
            val headReq = Request.Builder()
                .url(url)
                .header("User-Agent", ua)
                .header("Accept", "*/*")
                .head()
                .build()
            client.newCall(headReq).execute().use { resp ->
                if (resp.isSuccessful) {
                    parseFromResponse(resp)?.let { return Result.success(it) }
                }
            }
        } catch (_: Exception) {
            // HEAD 失败直接降级 GET
        }

        // 2. 降级 GET（仅读取响应头后立刻关闭流，不读取 body 正文）
        val getReq = Request.Builder()
            .url(url)
            .header("User-Agent", ua)
            .header("Accept", "*/*")
            .get()
            .build()

        return try {
            client.newCall(getReq).execute().use { response ->
                if (!response.isSuccessful) {
                    return Result.failure(IllegalStateException("服务器返回错误（HTTP ${response.code}）"))
                }
                val parsed = parseFromResponse(response)
                    ?: return Result.failure(IllegalStateException("未返回流量响应头（Subscription-Userinfo）"))
                Result.success(parsed)
            }
        } catch (e: Exception) {
            Result.failure(IllegalStateException("网络请求失败：${e.message ?: "未知错误"}"))
        }
    }

    private fun parseFromResponse(response: Response): ParsedTrafficInfo? {
        val header = response.header("Subscription-Userinfo")
            ?: response.header("subscription-userinfo")
            ?: return null
        val parsed = parseUserInfoHeader(header) ?: return null
        val webRaw = (response.header("profile-web-page-url")
            ?: response.header("Profile-Web-Page-Url"))?.trim()
        val validWeb = if (webRaw != null && (webRaw.startsWith("http://") || webRaw.startsWith("https://"))) {
            webRaw
        } else {
            null
        }
        return parsed.copy(webPageUrl = validWeb)
    }

    /**
     * 解析 `Subscription-Userinfo` 响应头
     * 兼容 `;` / `,` / 空白分隔、大小写键名、浮点数值、13 位毫秒级时间戳以及无 total / total=0 不限流套餐
     */
    fun parseUserInfoHeader(header: String): ParsedTrafficInfo? {
        val values = mutableMapOf<String, Long>()
        header.split(';', ',', '\n', '\r').forEach { segment ->
            if (!segment.contains('=')) return@forEach
            segment.trim().split(Regex("\\s+")).forEach { token ->
                val kv = token.split("=", limit = 2)
                if (kv.size == 2) {
                    val key = kv[0].trim().lowercase()
                    val rawVal = kv[1].trim()
                    val parsed = rawVal.toLongOrNull() ?: rawVal.toDoubleOrNull()?.takeIf { it.isFinite() }?.toLong()
                    if (parsed != null) {
                        values[key] = parsed
                    }
                }
            }
        }

        val hasKnownKey = values.containsKey("total")
            || values.containsKey("upload")
            || values.containsKey("download")
            || values.containsKey("expire")
        if (!hasKnownKey) return null

        val upload = max(0L, values["upload"] ?: 0L)
        val download = max(0L, values["download"] ?: 0L)
        val total = values["total"]?.let { max(0L, it) }
        val expire = values["expire"]?.let { raw ->
            if (raw > 10_000_000_000L) raw / 1000L else raw
        }

        return ParsedTrafficInfo(
            upload = upload,
            download = download,
            total = total,
            expire = expire
        )
    }
}
