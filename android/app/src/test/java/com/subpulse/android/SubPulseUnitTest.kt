package com.subpulse.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

class SubPulseUnitTest {

    private fun makeMillis(year: Int, month: Int, day: Int, hour: Int = 12): Long {
        return Calendar.getInstance().apply {
            set(Calendar.YEAR, year)
            set(Calendar.MONTH, month - 1)
            set(Calendar.DAY_OF_MONTH, day)
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
    }

    @Test
    fun parseUserInfoHeader_handlesVariantsAndUnlimitedAndMilliseconds() {
        val standard = SubscriptionFetcher.parseUserInfoHeader("upload=100; download=200; total=1000; expire=1735689600")
        assertNotNull(standard)
        assertEquals(100L, standard!!.upload)
        assertEquals(200L, standard.download)
        assertEquals(1000L, standard.total)
        assertEquals(1735689600L, standard.expire)

        val flexible = SubscriptionFetcher.parseUserInfoHeader("UPLOAD=1024.5, Download=2048.9 Total=10000 Expire=1735689600000")
        assertNotNull(flexible)
        assertEquals(1024L, flexible!!.upload)
        assertEquals(2048L, flexible.download)
        assertEquals(10000L, flexible.total)
        assertEquals(1735689600L, flexible.expire)

        val unlimitedNoTotal = SubscriptionFetcher.parseUserInfoHeader("upload=500; download=1500; expire=1799999999")
        assertNotNull(unlimitedNoTotal)
        assertNull(unlimitedNoTotal!!.total)

        val invalid = SubscriptionFetcher.parseUserInfoHeader("foo=bar; baz=qux")
        assertNull(invalid)
    }

    @Test
    fun dailyUsage_handlesResetCrossDayAndUrlChange() {
        val day1Morning = makeMillis(2026, 6, 10, 9)
        val day1Noon = makeMillis(2026, 6, 10, 12)
        val day1Reset = makeMillis(2026, 6, 10, 18)
        val day2 = makeMillis(2026, 6, 11, 10)
        val day3 = makeMillis(2026, 6, 12, 10)

        var item = SubscriptionItem(name = "测试机场", url = "https://a.example.com/sub")
        item = item.withRefreshedTraffic(
            ParsedTrafficInfo(20_000, 80_000, 500_000, null, "https://panel.example.com"),
            day1Morning
        )
        assertEquals(0L, item.todayUsedBytes(day1Morning))
        assertEquals("https://panel.example.com", item.websiteUrl)

        item = item.withRefreshedTraffic(
            ParsedTrafficInfo(30_000, 100_000, 500_000, null),
            day1Noon
        )
        assertEquals(30_000L, item.todayUsedBytes(day1Noon))

        // 月度重置导致总已用下降，今日应保留重置前 30_000 并累加 5_000
        item = item.withRefreshedTraffic(
            ParsedTrafficInfo(1_000, 4_000, 500_000, null),
            day1Reset
        )
        assertEquals(35_000L, item.todayUsedBytes(day1Reset))

        // 跨到第二天未刷新：今日为 null，昨日为 35_000
        assertNull(item.todayUsedBytes(day2))
        assertEquals(35_000L, item.yesterdayUsedBytes(day2))

        // 跨到第三天（昨天没刷新）：昨日为 null，避免把前天当昨天
        assertNull(item.yesterdayUsedBytes(day3))

        // 修改 URL 清空历史
        item = item.resetTrafficHistoryForURLChange()
        assertNull(item.usedBytes)
        assertTrue(item.dailyUsageHistory.isEmpty())
    }

    @Test
    fun expireDays_usesCalendarDayDifferenceConsistently() {
        val now = makeMillis(2026, 6, 10, 11)
        // 昨天 23:00 过期（仅过去 12 小时）
        val expired12hAgoSec = makeMillis(2026, 6, 9, 23) / 1000L
        val item = SubscriptionItem(
            name = "测试",
            url = "https://a.example.com",
            uploadBytes = 100,
            downloadBytes = 200,
            totalBytes = 1000,
            expireTimestamp = expired12hAgoSec
        )
        assertEquals(-1L, item.daysUntilExpire(now))
        assertEquals(TrafficStatusLevel.CRITICAL, item.statusLevel(now))
    }

    @Test
    fun resetDay_clampsShortMonths() {
        val item = SubscriptionItem(name = "测试", url = "https://r.example.com", resetDay = 31)
        val feb10 = makeMillis(2026, 2, 10, 12)
        assertEquals(18, item.daysUntilReset(feb10))
    }

    @Test
    fun syncCrypto_roundTripAndWrongPassphrase() {
        val raw = """{"version":2,"subscriptions":[{"name":"A","url":"https://a.com"}]}""".toByteArray(Charsets.UTF_8)
        val encrypted = SyncCrypto.encrypt(raw, "secret-123")
        assertFalse(raw.contentEquals(encrypted))

        val decrypted = SyncCrypto.decrypt(encrypted, "secret-123")
        assertEquals(raw.toString(Charsets.UTF_8), decrypted.toString(Charsets.UTF_8))

        var failed = false
        try {
            SyncCrypto.decrypt(encrypted, "wrong-pass")
        } catch (_: IllegalStateException) {
            failed = true
        }
        assertTrue(failed)
    }

    @Test
    fun versionComparison_works() {
        assertTrue(UpdateChecker.isNewerVersion("v1.4.0", "1.3.0"))
        assertFalse(UpdateChecker.isNewerVersion("1.3.0", "1.3.0"))
        assertFalse(UpdateChecker.isNewerVersion("1.2.9", "1.3.0"))
    }
}
