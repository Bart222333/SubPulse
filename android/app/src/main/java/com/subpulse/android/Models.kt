package com.subpulse.android

import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min

enum class TrafficStatusLevel {
    NORMAL,
    WARNING,
    CRITICAL,
    UNKNOWN
}

data class SubscriptionItem(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val url: String,
    val userAgent: String = "clash.meta",
    val uploadBytes: Long? = null,
    val downloadBytes: Long? = null,
    val totalBytes: Long? = null,
    val expireTimestamp: Long? = null, // Unix 秒级时间戳
    val lastUpdatedMillis: Long? = null,
    val lastError: String? = null,
    // 每日用量统计字段
    val usageDateKey: String? = null,
    val todayStartUsedBytes: Long? = null,
    val yesterdayUsedBytes: Long? = null,
    val lastKnownUsedBytes: Long? = null
) {
    val usedBytes: Long?
        get() {
            val up = uploadBytes ?: return null
            val down = downloadBytes ?: return null
            return max(0L, up + down)
        }

    val todayUsedBytes: Long?
        get() {
            val used = usedBytes ?: return null
            val start = todayStartUsedBytes ?: return null
            val todayKey = DailyUsageHelper.todayKey()
            if (usageDateKey != todayKey) return null
            return max(0L, used - start)
        }

    fun withRefreshedTraffic(info: ParsedTrafficInfo, nowMillis: Long): SubscriptionItem {
        val newUsed = max(0L, info.upload + info.download)
        val todayKey = DailyUsageHelper.todayKey(nowMillis)
        val yesterdayKey = DailyUsageHelper.yesterdayKey(nowMillis)

        var nextDateKey = usageDateKey
        var nextTodayStart = todayStartUsedBytes
        var nextYesterday = yesterdayUsedBytes

        when {
            usageDateKey == null -> {
                nextDateKey = todayKey
                nextTodayStart = newUsed
            }
            usageDateKey == todayKey -> {
                val start = todayStartUsedBytes ?: newUsed
                nextTodayStart = if (newUsed < start) newUsed else start
            }
            usageDateKey == yesterdayKey -> {
                val prevStart = todayStartUsedBytes ?: newUsed
                val prevEnd = lastKnownUsedBytes ?: newUsed
                nextYesterday = max(0L, prevEnd - prevStart)
                nextDateKey = todayKey
                nextTodayStart = if (newUsed < prevEnd) newUsed else prevEnd
            }
            else -> {
                nextYesterday = null
                nextDateKey = todayKey
                nextTodayStart = newUsed
            }
        }

        return copy(
            uploadBytes = info.upload,
            downloadBytes = info.download,
            totalBytes = info.total,
            expireTimestamp = info.expire,
            lastUpdatedMillis = nowMillis,
            lastError = null,
            usageDateKey = nextDateKey,
            todayStartUsedBytes = nextTodayStart,
            yesterdayUsedBytes = nextYesterday,
            lastKnownUsedBytes = newUsed
        )
    }

    val remainingBytes: Long?
        get() {
            val total = totalBytes ?: return null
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

    val daysUntilExpire: Long?
        get() {
            val exp = expireTimestamp ?: return null
            if (exp <= 0L) return null
            val diffMillis = exp * 1000L - System.currentTimeMillis()
            return TimeUnit.MILLISECONDS.toDays(diffMillis)
        }

    val expireDateText: String
        get() {
            val exp = expireTimestamp ?: return "长期有效"
            if (exp <= 0L) return "长期有效"
            val dateStr = SimpleDateFormat("yyyy-MM-dd", Locale.CHINA).format(Date(exp * 1000L))
            val days = daysUntilExpire ?: return dateStr
            return when {
                days < 0 -> "$dateStr（已过期）"
                days == 0L -> "$dateStr（今天到期）"
                else -> "$dateStr（剩 $days 天）"
            }
        }

    val statusLevel: TrafficStatusLevel
        get() {
            val days = daysUntilExpire
            if (days != null && days < 0) return TrafficStatusLevel.CRITICAL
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

    fun yesterdayKey(nowMillis: Long = System.currentTimeMillis()): String {
        val cal = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            add(Calendar.DAY_OF_YEAR, -1)
        }
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(cal.time)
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
