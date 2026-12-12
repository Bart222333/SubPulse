package com.subpulse.android

import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

enum class TrafficStatusLevel {
    NORMAL,
    WARNING,
    CRITICAL,
    UNKNOWN
}

data class DailyUsagePoint(
    val dateKey: String,
    val shortLabel: String,
    val bytes: Long
)

data class SubscriptionItem(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val url: String,
    val userAgent: String = "clash.meta",
    val websiteUrl: String? = null,
    val resetDay: Int? = null,
    val uploadBytes: Long? = null,
    val downloadBytes: Long? = null,
    val totalBytes: Long? = null, // null 或 0 表示不限流量
    val expireTimestamp: Long? = null, // Unix 秒级时间戳
    val lastUpdatedMillis: Long? = null,
    val lastError: String? = null,
    // 每日用量统计字段（保留旧字段兼容迁移）
    val usageDateKey: String? = null,
    val todayStartUsedBytes: Long? = null,
    val yesterdayUsedBytes: Long? = null,
    val lastKnownUsedBytes: Long? = null,
    val dailyUsageHistory: Map<String, Long> = emptyMap()
) {
    val isUnlimitedTraffic: Boolean
        get() {
            val total = totalBytes
            return if (total != null) {
                total <= 0L && (uploadBytes != null || downloadBytes != null || expireTimestamp != null)
            } else {
                uploadBytes != null || downloadBytes != null || expireTimestamp != null
            }
        }

    val usedBytes: Long?
        get() {
            val up = uploadBytes ?: return null
            val down = downloadBytes ?: return null
            return max(0L, up + down)
        }

    val todayUsedBytes: Long?
        get() = todayUsedBytes(System.currentTimeMillis())

    fun todayUsedBytes(nowMillis: Long): Long? {
        val key = DailyUsageHelper.todayKey(nowMillis)
        return dailyUsageHistory[key]?.let { max(0L, it) }
    }

    val yesterdayUsedBytesAccurate: Long?
        get() = yesterdayUsedBytes(System.currentTimeMillis())

    fun yesterdayUsedBytes(nowMillis: Long): Long? {
        val key = DailyUsageHelper.yesterdayKey(nowMillis)
        return dailyUsageHistory[key]?.let { max(0L, it) }
    }

    fun recentDailyUsage(days: Int = 7, nowMillis: Long = System.currentTimeMillis()): List<DailyUsagePoint> {
        if (days <= 0) return emptyList()
        val result = mutableListOf<DailyUsagePoint>()
        for (offset in (days - 1) downTo 0) {
            val key = DailyUsageHelper.dayKey(offset, nowMillis)
            val label = DailyUsageHelper.shortDayLabel(offset, nowMillis)
            result.add(DailyUsagePoint(key, label, max(0L, dailyUsageHistory[key] ?: 0L)))
        }
        return result
    }

    fun averageDailyBytes(days: Int = 7, nowMillis: Long = System.currentTimeMillis()): Long? {
        val active = recentDailyUsage(days, nowMillis).filter { it.bytes > 0L }
        if (active.isEmpty()) return null
        return active.sumOf { it.bytes } / active.size.toLong()
    }

    fun estimatedRemainingDays(nowMillis: Long = System.currentTimeMillis()): Int? {
        if (isUnlimitedTraffic) return null
        val remaining = remainingBytes ?: return null
        if (remaining <= 0L) return null
        val avg = averageDailyBytes(7, nowMillis) ?: return null
        if (avg <= 0L) return null
        return (remaining / avg).toInt()
    }

    fun resetTrafficHistoryForURLChange(): SubscriptionItem = copy(
        uploadBytes = null,
        downloadBytes = null,
        totalBytes = null,
        expireTimestamp = null,
        lastUpdatedMillis = null,
        lastError = null,
        usageDateKey = null,
        todayStartUsedBytes = null,
        yesterdayUsedBytes = null,
        lastKnownUsedBytes = null,
        dailyUsageHistory = emptyMap()
    )

    fun withRefreshedTraffic(info: ParsedTrafficInfo, nowMillis: Long): SubscriptionItem {
        val newUsed = max(0L, info.upload + info.download)
        val todayKey = DailyUsageHelper.todayKey(nowMillis)
        val yesterdayKey = DailyUsageHelper.yesterdayKey(nowMillis)

        val nextHistory = dailyUsageHistory.toMutableMap()
        val prevKey = usageDateKey
        val prevLast = lastKnownUsedBytes
        var nextTodayStart = todayStartUsedBytes

        if (prevKey != null && prevLast != null) {
            val delta = if (newUsed >= prevLast) (newUsed - prevLast) else newUsed
            nextHistory[todayKey] = max(0L, (nextHistory[todayKey] ?: 0L) + delta)
            nextTodayStart = if (prevKey == todayKey) {
                min(todayStartUsedBytes ?: newUsed, newUsed)
            } else {
                newUsed
            }
        } else {
            nextTodayStart = newUsed
            if (!nextHistory.containsKey(todayKey)) {
                nextHistory[todayKey] = 0L
            }
        }

        val cutoffKey = DailyUsageHelper.dayKey(30, nowMillis)
        val pruned = nextHistory.filterKeys { it >= cutoffKey }
        val resolvedWebsite = if (websiteUrl.isNullOrBlank() && !info.webPageUrl.isNullOrBlank()) {
            info.webPageUrl
        } else {
            websiteUrl
        }

        return copy(
            websiteUrl = resolvedWebsite,
            uploadBytes = info.upload,
            downloadBytes = info.download,
            totalBytes = info.total,
            expireTimestamp = info.expire,
            lastUpdatedMillis = nowMillis,
            lastError = null,
            usageDateKey = todayKey,
            todayStartUsedBytes = nextTodayStart,
            yesterdayUsedBytes = pruned[yesterdayKey],
            lastKnownUsedBytes = newUsed,
            dailyUsageHistory = pruned
        )
    }

    val remainingBytes: Long?
        get() {
            val total = totalBytes ?: return null
            if (total <= 0L) return null
            val used = usedBytes ?: return null
            return max(0L, total - used)
        }

    val usageRatio: Float?
        get() {
            val total = totalBytes ?: return null
            val used = usedBytes ?: return null
            if (total <= 0L) return null
            return min(1f, max(0f, used.toFloat() / total.toFloat()))
        }

    /** 与 macOS / iOS 统一口径：按本地自然日 00:00 差计算剩余天数 */
    val daysUntilExpire: Long?
        get() = daysUntilExpire(System.currentTimeMillis())

    fun daysUntilExpire(nowMillis: Long): Long? {
        val exp = expireTimestamp ?: return null
        if (exp <= 0L) return null
        val startOfToday = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val startOfExpire = Calendar.getInstance().apply {
            timeInMillis = exp * 1000L
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val diff = startOfExpire - startOfToday
        return Math.round(diff.toDouble() / 86_400_000.0)
    }

    fun daysUntilReset(nowMillis: Long = System.currentTimeMillis()): Int? {
        val rd = resetDay ?: return null
        if (rd !in 1..31) return null
        val todayCal = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        fun clamped(year: Int, month: Int): Calendar {
            val c = Calendar.getInstance().apply {
                set(Calendar.YEAR, year)
                set(Calendar.MONTH, month)
                set(Calendar.DAY_OF_MONTH, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val maxDay = c.getActualMaximum(Calendar.DAY_OF_MONTH)
            c.set(Calendar.DAY_OF_MONTH, min(rd, maxDay))
            return c
        }
        val thisMonth = clamped(todayCal.get(Calendar.YEAR), todayCal.get(Calendar.MONTH))
        val target = if (!thisMonth.before(todayCal)) {
            thisMonth
        } else {
            val next = (todayCal.clone() as Calendar).apply { add(Calendar.MONTH, 1) }
            clamped(next.get(Calendar.YEAR), next.get(Calendar.MONTH))
        }
        return Math.round((target.timeInMillis - todayCal.timeInMillis).toDouble() / 86_400_000.0).toInt()
    }

    val expireDateText: String
        get() = expireDateText(System.currentTimeMillis())

    fun expireDateText(nowMillis: Long): String {
        val exp = expireTimestamp ?: return "长期有效"
        if (exp <= 0L) return "长期有效"
        val dateStr = DailyUsageHelper.todayKey(exp * 1000L)
        val days = daysUntilExpire(nowMillis) ?: return dateStr
        return when {
            days < 0 -> "$dateStr（已过期）"
            days == 0L -> "$dateStr（今天到期）"
            else -> "$dateStr（剩 $days 天）"
        }
    }

    val statusLevel: TrafficStatusLevel
        get() = statusLevel(System.currentTimeMillis())

    fun statusLevel(nowMillis: Long): TrafficStatusLevel {
        val days = daysUntilExpire(nowMillis)
        if (days != null && days < 0) return TrafficStatusLevel.CRITICAL
        if (isUnlimitedTraffic) {
            return if (days != null && days <= 7) TrafficStatusLevel.WARNING else TrafficStatusLevel.NORMAL
        }
        val ratio = usageRatio ?: return TrafficStatusLevel.UNKNOWN
        if (ratio >= 0.95f) return TrafficStatusLevel.CRITICAL
        if (ratio >= 0.80f) return TrafficStatusLevel.WARNING
        if (days != null && days <= 7) return TrafficStatusLevel.WARNING
        return TrafficStatusLevel.NORMAL
    }
}

object DailyUsageHelper {
    fun todayKey(nowMillis: Long = System.currentTimeMillis()): String {
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(nowMillis))
    }

    fun yesterdayKey(nowMillis: Long = System.currentTimeMillis()): String = dayKey(1, nowMillis)

    fun dayKey(daysAgo: Int, nowMillis: Long = System.currentTimeMillis()): String {
        val cal = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            add(Calendar.DAY_OF_YEAR, -daysAgo)
        }
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(cal.time)
    }

    fun shortDayLabel(daysAgo: Int, nowMillis: Long = System.currentTimeMillis()): String {
        val cal = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            add(Calendar.DAY_OF_YEAR, -daysAgo)
        }
        return SimpleDateFormat("M/d", Locale.US).format(cal.time)
    }

    fun previousDayKey(dateKey: String): String? {
        return try {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val parsed = fmt.parse(dateKey) ?: return null
            val cal = Calendar.getInstance().apply {
                time = parsed
                add(Calendar.DAY_OF_YEAR, -1)
            }
            fmt.format(cal.time)
        } catch (_: Exception) {
            null
        }
    }
}

object ByteFormatter {
    fun format(bytes: Long?): String {
        if (bytes == null) return "--"
        val kb = 1024.0
        val mb = kb * 1024.0
        val gb = mb * 1024.0
        val tb = gb * 1024.0
        val value = bytes.toDouble()
        return when {
            value >= tb -> String.format(Locale.US, "%.2f TB", value / tb)
            value >= gb -> String.format(Locale.US, "%.2f GB", value / gb)
            value >= mb -> String.format(Locale.US, "%.1f MB", value / mb)
            value >= kb -> String.format(Locale.US, "%.0f KB", value / kb)
            else -> "$bytes B"
        }
    }

    fun relativeTime(millis: Long?): String {
        if (millis == null) return ""
        val diffSec = max(0L, (System.currentTimeMillis() - millis) / 1000L)
        return when {
            diffSec < 60 -> "刚刚"
            diffSec < 3600 -> "${diffSec / 60} 分钟前"
            diffSec < 86400 -> "${diffSec / 3600} 小时前"
            else -> "${diffSec / 86400} 天前"
        }
    }
}
