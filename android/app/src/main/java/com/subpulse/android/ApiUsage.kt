package com.subpulse.android

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.max

/** API 服务商（v1.6 新增：Wokey / DeepSeek 官方） */
enum class ApiProvider(val displayName: String, val currency: String) {
    WOKEY("Wokey", "USD"),
    DEEPSEEK("DeepSeek", "CNY")
}

data class ApiDailySpendPoint(
    val dateKey: String,
    val shortLabel: String,
    val amount: Double
)

/** 单个 API 服务的余额 / 用量快照（本地持久化，含 30 天每日花费历史） */
data class ApiUsageSnapshot(
    val balance: Double? = null,
    val currency: String = "USD",
    val isAvailable: Boolean? = null,
    val totalUsed: Double? = null,
    val requestCount: Long? = null,
    val inputTokens: Long? = null,
    val outputTokens: Long? = null,
    val todayUsed: Double? = null,
    val weeklyUsed: Double? = null,
    val monthlyUsed: Double? = null,
    val lastUpdatedMillis: Long? = null,
    val lastError: String? = null,
    val dailySpendHistory: Map<String, Double> = emptyMap(),
    val lastKnownBalance: Double? = null,
    val lastBalanceDateKey: String? = null
) {
    /** 按币种区分低余额阈值：USD < $1.0，其他币种（如 CNY）< 5.0 */
    val isLowBalance: Boolean
        get() {
            val bal = balance ?: return false
            val threshold = if (currency.equals("USD", ignoreCase = true)) 1.0 else 5.0
            return bal < threshold
        }

    fun todaySpend(nowMillis: Long = System.currentTimeMillis()): Double? =
        dailySpendHistory[DailyUsageHelper.todayKey(nowMillis)]

    fun recentDailySpend(days: Int = 7, nowMillis: Long = System.currentTimeMillis()): List<ApiDailySpendPoint> {
        if (days <= 0) return emptyList()
        return (days - 1 downTo 0).map { offset ->
            val key = DailyUsageHelper.dayKey(offset, nowMillis)
            ApiDailySpendPoint(
                dateKey = key,
                shortLabel = DailyUsageHelper.shortDayLabel(offset, nowMillis),
                amount = max(0.0, dailySpendHistory[key] ?: 0.0)
            )
        }
    }

    /**
     * 应用一次成功拉取的余额，按余额差值累计当日花费并滚动保留 30 天。
     * 余额下降的差值记为花费；余额上涨（充值）或持平时当日花费记 0，
     * 充值当天的实际花费会被低估，这是无用量明细接口时的固有取舍。
     * 跨天未刷新期间的差值统一归入刷新当天（与机场流量统计口径一致）。
     */
    fun withAppliedBalance(newBalance: Double, nowMillis: Long): ApiUsageSnapshot {
        val todayKey = DailyUsageHelper.todayKey(nowMillis)
        val nextHistory = dailySpendHistory.toMutableMap()
        val prevBalance = lastKnownBalance
        if (prevBalance != null && lastBalanceDateKey != null) {
            val delta = prevBalance - newBalance
            if (delta > 0) {
                nextHistory[todayKey] = max(0.0, (nextHistory[todayKey] ?: 0.0) + delta)
            } else if (!nextHistory.containsKey(todayKey)) {
                nextHistory[todayKey] = 0.0
            }
        } else if (!nextHistory.containsKey(todayKey)) {
            // 首次记录只建基线，不把历史花费算进今天
            nextHistory[todayKey] = 0.0
        }
        val cutoffKey = DailyUsageHelper.dayKey(30, nowMillis)
        return copy(
            balance = newBalance,
            lastUpdatedMillis = nowMillis,
            lastError = null,
            dailySpendHistory = nextHistory.filterKeys { it >= cutoffKey },
            lastKnownBalance = newBalance,
            lastBalanceDateKey = todayKey
        )
    }

    /** 换 key（换账号）时清空快照与历史，避免新旧账号混算 */
    fun resetForKeyChange(): ApiUsageSnapshot = ApiUsageSnapshot(currency = currency)
}

/** API 模块本地状态：两把 key + 两份快照 */
data class ApiUsageState(
    val wokeyApiKey: String = "",
    val deepseekApiKey: String = "",
    val wokey: ApiUsageSnapshot = ApiUsageSnapshot(currency = ApiProvider.WOKEY.currency),
    val deepseek: ApiUsageSnapshot = ApiUsageSnapshot(currency = ApiProvider.DEEPSEEK.currency)
) {
    val hasAnyKey: Boolean
        get() = wokeyApiKey.isNotBlank() || deepseekApiKey.isNotBlank()

    fun apiKey(provider: ApiProvider): String = when (provider) {
        ApiProvider.WOKEY -> wokeyApiKey.trim()
        ApiProvider.DEEPSEEK -> deepseekApiKey.trim()
    }

    fun snapshot(provider: ApiProvider): ApiUsageSnapshot = when (provider) {
        ApiProvider.WOKEY -> wokey
        ApiProvider.DEEPSEEK -> deepseek
    }

    fun withSnapshot(provider: ApiProvider, snapshot: ApiUsageSnapshot): ApiUsageState = when (provider) {
        ApiProvider.WOKEY -> copy(wokey = snapshot)
        ApiProvider.DEEPSEEK -> copy(deepseek = snapshot)
    }

    /** 更新 key；key 变化时重置对应快照。返回新状态与是否有变化。 */
    fun withUpdatedApiKeys(wokeyKey: String, deepseekKey: String): Pair<ApiUsageState, Boolean> {
        val newWokey = wokeyKey.trim()
        val newDeepseek = deepseekKey.trim()
        var next = this
        var changed = false
        if (newWokey != wokeyApiKey) {
            next = next.copy(wokeyApiKey = newWokey, wokey = next.wokey.resetForKeyChange())
            changed = true
        }
        if (newDeepseek != deepseekApiKey) {
            next = next.copy(deepseekApiKey = newDeepseek, deepseek = next.deepseek.resetForKeyChange())
            changed = true
        }
        return next to changed
    }
}

data class WokeyBalanceInfo(val availableUsd: Double, val reservedUsd: Double?)
data class WokeyUsageInfo(
    val requestCount: Long?,
    val totalUsd: Double?,
    val inputTokens: Long?,
    val outputTokens: Long?
)
data class WokeyKeyUsageInfo(val todayUsed: Double?, val weeklyUsed: Double?, val monthlyUsed: Double?)
data class DeepSeekBalanceInfo(
    val isAvailable: Boolean,
    val currency: String,
    val totalBalance: Double,
    val grantedBalance: Double?,
    val toppedUpBalance: Double?
)
data class WokeyFetchResult(
    val balance: WokeyBalanceInfo,
    val usage: WokeyUsageInfo?,
    val keyUsage: WokeyKeyUsageInfo?
)

/** Wokey / DeepSeek 余额与用量拉取器 */
object ApiUsageFetcher {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .build()

    /** 拉取 Wokey 余额（必需）+ 用量汇总 / 今日花费（尽力而为，失败不丢余额） */
    suspend fun fetchWokey(apiKey: String): Result<WokeyFetchResult> = withContext(Dispatchers.IO) {
        runCatching {
            val balance = parseWokeyBalance(getJson("https://api.wokey.ai/v1/dashboard/balance", apiKey, ApiProvider.WOKEY))
            val usage = runCatching {
                parseWokeyUsage(getJson("https://api.wokey.ai/v1/usage", apiKey, ApiProvider.WOKEY))
            }.getOrNull()
            val keyUsage = runCatching {
                parseWokeyKeyUsage(getJson("https://api.wokey.ai/v1/key", apiKey, ApiProvider.WOKEY))
            }.getOrNull()
            WokeyFetchResult(balance, usage, keyUsage)
        }
    }

    /** 拉取 DeepSeek 官方余额（仅余额，无用量明细） */
    suspend fun fetchDeepSeek(apiKey: String): Result<DeepSeekBalanceInfo> = withContext(Dispatchers.IO) {
        runCatching {
            parseDeepSeekBalance(getJson("https://api.deepseek.com/user/balance", apiKey, ApiProvider.DEEPSEEK))
        }
    }

    private fun getJson(url: String, apiKey: String, provider: ApiProvider): String {
        val request = Request.Builder()
            .url(url)
            .header("Authorization", "Bearer $apiKey")
            .header("Accept", "application/json")
            .header("User-Agent", "SubPulse/1.6")
            .build()
        try {
            client.newCall(request).execute().use { response ->
                if (response.code == 401 || response.code == 403) {
                    throw IllegalStateException("${provider.displayName} API Key 无效或已过期")
                }
                if (!response.isSuccessful) {
                    throw IllegalStateException("服务器返回错误（HTTP ${response.code}）")
                }
                return response.body?.string() ?: throw IllegalStateException("接口返回格式无法解析")
            }
        } catch (e: IllegalStateException) {
            throw e
        } catch (e: Exception) {
            throw IllegalStateException("网络请求失败：${e.message ?: "未知错误"}")
        }
    }

    // 解析（纯函数，便于单测；数值兼容数字与字符串两种写法）

    fun parseWokeyBalance(jsonText: String): WokeyBalanceInfo {
        val obj = JSONObject(jsonText)
        val available = doubleValue(obj, "availableUsd")
            ?: throw IllegalStateException("接口返回格式无法解析")
        return WokeyBalanceInfo(available, doubleValue(obj, "reservedUsd"))
    }

    fun parseWokeyUsage(jsonText: String): WokeyUsageInfo {
        val obj = JSONObject(jsonText)
        return WokeyUsageInfo(
            requestCount = longValue(obj, "requestCount"),
            totalUsd = doubleValue(obj, "totalUsd") ?: doubleValue(obj, "totalUsageUsd"),
            inputTokens = longValue(obj, "inputTokens"),
            outputTokens = longValue(obj, "outputTokens")
        )
    }

    fun parseWokeyKeyUsage(jsonText: String): WokeyKeyUsageInfo {
        val obj = JSONObject(jsonText)
        return WokeyKeyUsageInfo(
            todayUsed = doubleValue(obj, "usage_daily"),
            weeklyUsed = doubleValue(obj, "usage_weekly"),
            monthlyUsed = doubleValue(obj, "usage_monthly")
        )
    }

    fun parseDeepSeekBalance(jsonText: String): DeepSeekBalanceInfo {
        val obj = JSONObject(jsonText)
        val isAvailable = obj.optBoolean("is_available", false)
        val infos = obj.optJSONArray("balance_infos")
            ?: throw IllegalStateException("接口返回格式无法解析")
        if (infos.length() == 0) throw IllegalStateException("接口返回格式无法解析")
        // 优先取 CNY 条目，没有则取第一条
        var picked = infos.getJSONObject(0)
        for (i in 0 until infos.length()) {
            val entry = infos.getJSONObject(i)
            if (entry.optString("currency").equals("CNY", ignoreCase = true)) {
                picked = entry
                break
            }
        }
        val total = doubleValue(picked, "total_balance")
            ?: throw IllegalStateException("接口返回格式无法解析")
        return DeepSeekBalanceInfo(
            isAvailable = isAvailable,
            currency = picked.optString("currency", "CNY"),
            totalBalance = total,
            grantedBalance = doubleValue(picked, "granted_balance"),
            toppedUpBalance = doubleValue(picked, "topped_up_balance")
        )
    }

    private fun doubleValue(obj: JSONObject, key: String): Double? {
        if (!obj.has(key) || obj.isNull(key)) return null
        return when (val v = obj.opt(key)) {
            is Number -> v.toDouble()
            is String -> v.trim().toDoubleOrNull()
            else -> null
        }
    }

    private fun longValue(obj: JSONObject, key: String): Long? {
        if (!obj.has(key) || obj.isNull(key)) return null
        return when (val v = obj.opt(key)) {
            is Number -> v.toLong()
            is String -> v.trim().toLongOrNull()
            else -> null
        }
    }
}

/** 金额 / Token 格式化 */
object MoneyFormatter {
    fun format(amount: Double?, currency: String): String {
        if (amount == null) return "--"
        val symbol = when (currency.uppercase()) {
            "USD" -> "$"
            "CNY" -> "¥"
            else -> currency.uppercase() + " "
        }
        return symbol + String.format(Locale.US, "%.2f", amount)
    }

    /** Token 数紧凑格式：46820065 -> 4682万，181999 -> 18.2万 */
    fun formatTokens(tokens: Long?): String {
        if (tokens == null) return "--"
        val value = tokens.toDouble()
        return when {
            value >= 100_000_000 -> trimZero(String.format(Locale.US, "%.2f", value / 100_000_000)) + "亿"
            value >= 10_000 -> trimZero(String.format(Locale.US, "%.1f", value / 10_000)) + "万"
            else -> tokens.toString()
        }
    }

    private fun trimZero(text: String): String {
        var result = text
        while (result.endsWith("0")) result = result.dropLast(1)
        if (result.endsWith(".")) result = result.dropLast(1)
        return result
    }
}
