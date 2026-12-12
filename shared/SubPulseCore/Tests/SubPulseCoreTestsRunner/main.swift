import Foundation
import SubPulseCore

private var passed = 0
private var failed = 0

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    if condition() {
        passed += 1
    } else {
        failed += 1
        fputs("❌ FAIL [\(file):\(line)]: \(message)\n", stderr)
    }
}

private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    var comps = DateComponents()
    comps.year = y
    comps.month = m
    comps.day = d
    comps.hour = h
    comps.minute = 0
    comps.second = 0
    return Calendar.current.date(from: comps)!
}

// MARK: - 1. Subscription-Userinfo 解析测试

do {
    let h1 = SubscriptionFetcher.parseUserInfoHeader("upload=100; download=200; total=1000; expire=1735689600")
    expect(h1?.upload == 100, "upload 解析应为 100")
    expect(h1?.download == 200, "download 解析应为 200")
    expect(h1?.total == 1000, "total 解析应为 1000")
    expect(h1?.expire == 1735689600, "expire 秒级时间戳解析应为 1735689600")

    // 逗号/空格分隔 + 大写键 + 浮点 + 13 位毫秒级时间戳
    let h2 = SubscriptionFetcher.parseUserInfoHeader("UPLOAD=1024.5, Download=2048.9 Total=10000 Expire=1735689600000")
    expect(h2?.upload == 1024, "浮点 upload 截断应为 1024")
    expect(h2?.download == 2048, "浮点 download 截断应为 2048")
    expect(h2?.total == 10000, "total 应为 10000")
    expect(h2?.expire == 1735689600, "13 位毫秒时间戳应归一化为秒级")

    // 不限流套餐（无 total 字段或 total=0）
    let h3 = SubscriptionFetcher.parseUserInfoHeader("upload=500; download=1500; expire=1799999999")
    expect(h3 != nil && h3?.total == nil, "无 total 字段应成功解析为不限流")

    let h4 = SubscriptionFetcher.parseUserInfoHeader("upload=500; download=1500; total=0; expire=1799999999")
    expect(h4?.total == 0, "total=0 应成功解析")

    // 无效响应头
    let h5 = SubscriptionFetcher.parseUserInfoHeader("foo=bar; hello=world")
    expect(h5 == nil, "不含任何已知流量键应返回 nil")
}

// MARK: - 2. 每日增量统计、月度重置、跨天与改 URL 重置测试

do {
    var item = SubscriptionItem(name: "测试机场", url: "https://a.example.com/sub")
    let day1Morning = makeDate(2026, 6, 10, 9)
    let day1Noon = makeDate(2026, 6, 10, 12)
    let day1Reset = makeDate(2026, 6, 10, 18)
    let day2 = makeDate(2026, 6, 11, 10)
    let day3 = makeDate(2026, 6, 12, 10)

    // 首次拉取：已用 100 GB -> 今日应从 0 开始
    item.applyRefreshedTraffic(
        ParsedTrafficInfo(upload: 20_000, download: 80_000, total: 500_000, expire: nil, webPageURL: "https://panel.example.com"),
        now: day1Morning
    )
    expect(item.todayUsedBytes(now: day1Morning) == 0, "首次拉取今日用量应为 0")
    expect(item.websiteURL == "https://panel.example.com", "应自动填充 profile-web-page-url")

    // 同日第二次拉取：总已用增至 130_000 -> 今日增量 30_000
    item.applyRefreshedTraffic(
        ParsedTrafficInfo(upload: 30_000, download: 100_000, total: 500_000, expire: nil),
        now: day1Noon
    )
    expect(item.todayUsedBytes(now: day1Noon) == 30_000, "同日增量应为 30_000")

    // 同日发生月度重置：总已用跌至 5_000 -> 应保留重置前 30_000 并累加 5_000 = 35_000
    item.applyRefreshedTraffic(
        ParsedTrafficInfo(upload: 1_000, download: 4_000, total: 500_000, expire: nil),
        now: day1Reset
    )
    expect(item.todayUsedBytes(now: day1Reset) == 35_000, "月度重置后今日用量应分段累加为 35_000")

    // 跨到第二天（未刷新时）：今日为 nil，昨日为 35_000
    expect(item.todayUsedBytes(now: day2) == nil, "跨天未刷新时今日用量应为 nil")
    expect(item.yesterdayUsedBytes(now: day2) == 35_000, "跨天未刷新时昨日用量应准确为 35_000")

    // 跨到第三天（昨天没刷新）：昨日应为 nil，不能把前天当昨天
    expect(item.yesterdayUsedBytes(now: day3) == nil, "跨两天未刷新时昨日用量应为 nil 而非前天数据")

    // 修改 URL 清空历史基线
    item.resetTrafficHistoryForURLChange()
    expect(item.usedBytes == nil && item.dailyUsageHistory.isEmpty, "修改 URL 后应清空历史流量与按日记录")
}

// MARK: - 3. 不限流状态与到期天数测试

do {
    let now = makeDate(2026, 6, 10, 12)
    let expired12hAgo = Int64(makeDate(2026, 6, 9, 23).timeIntervalSince1970)
    let in5Days = Int64(makeDate(2026, 6, 15, 12).timeIntervalSince1970)
    let in30Days = Int64(makeDate(2026, 7, 10, 12).timeIntervalSince1970)

    var unlimited = SubscriptionItem(name: "不限流", url: "https://u.example.com", uploadBytes: 1000, downloadBytes: 2000, totalBytes: 0, expireTimestamp: in30Days)
    expect(unlimited.isUnlimitedTraffic, "total=0 应识别为不限流")
    expect(unlimited.statusLevel(now: now) == .normal, "未临期不限流状态应为 normal 而非 unknown")

    unlimited.expireTimestamp = in5Days
    expect(unlimited.statusLevel(now: now) == .warning, "5 天内到期不限流应为 warning")

    unlimited.expireTimestamp = expired12hAgo
    expect(unlimited.daysUntilExpire(now: now) == -1, "昨日到期按自然日差应为 -1")
    expect(unlimited.statusLevel(now: now) == .critical, "已过期应为 critical")
}

// MARK: - 4. 每月重置日计算测试

do {
    let item = SubscriptionItem(name: "重置日", url: "https://r.example.com", resetDay: 31)
    let feb10 = makeDate(2026, 2, 10, 12) // 2026 非闰年，2 月 28 天
    expect(item.daysUntilReset(now: feb10) == 18, "2 月 10 日距 31 号（钳位至 28 日）应为 18 天")
}

// MARK: - 5. 版本比较测试

do {
    expect(UpdateChecker.isNewer(remote: "v1.4.0", local: "1.3.0"), "1.4.0 > 1.3.0")
    expect(!UpdateChecker.isNewer(remote: "1.3.0", local: "1.3.0"), "1.3.0 == 1.3.0")
    expect(!UpdateChecker.isNewer(remote: "1.2.9", local: "1.3.0"), "1.2.9 < 1.3.0")
}

// MARK: - 6. WebDAV AES-256-GCM 加解密测试

do {
    let payload = SyncConfigPayload(
        version: 2,
        updatedAt: 1797070000,
        primaryUrl: "https://a.example.com/sub",
        subscriptions: [
            SyncSubscriptionEntry(name: "机场 A", url: "https://a.example.com/sub", userAgent: "clash.meta", websiteURL: "https://a.example.com", resetDay: 15)
        ]
    )
    let raw = try JSONEncoder().encode(payload)
    let encrypted = try SyncCrypto.encrypt(plaintext: raw, passphrase: "my-secret-passphrase")
    expect(encrypted != raw, "密文不应等于明文")

    let decrypted = try SyncCrypto.decrypt(data: encrypted, passphrase: "my-secret-passphrase")
    let decoded = try JSONDecoder().decode(SyncConfigPayload.self, from: decrypted)
    expect(decoded == payload, "解密后应与原始 SyncConfigPayload 完全一致")

    var wrongPassFailed = false
    do {
        _ = try SyncCrypto.decrypt(data: encrypted, passphrase: "wrong-password")
    } catch WebDAVError.decryptionFailed {
        wrongPassFailed = true
    } catch {}
    expect(wrongPassFailed, "错误密码应抛出 decryptionFailed")
}

print("✅ SubPulseCore 测试完成：通过 \(passed) 项，失败 \(failed) 项")
if failed > 0 {
    exit(1)
}
