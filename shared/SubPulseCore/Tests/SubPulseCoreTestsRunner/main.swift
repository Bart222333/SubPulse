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

// MARK: - 7. API 用量模块（Wokey / DeepSeek）解析与每日花费推算测试

do {
    // Wokey 余额
    let wokeyBalance = try ApiUsageFetcher.parseWokeyBalance(
        Data(#"{"userId":"10734","availableUsd":4.086373,"reservedUsd":0}"#.utf8)
    )
    expect(abs(wokeyBalance.availableUsd - 4.086373) < 0.000001, "Wokey availableUsd 解析")
    expect(wokeyBalance.reservedUsd == 0, "Wokey reservedUsd 解析")

    // Wokey 用量汇总
    let wokeyUsage = try ApiUsageFetcher.parseWokeyUsage(
        Data(#"{"requestCount":347,"succeededCount":343,"failedCount":4,"totalUsd":0.913627,"totalUsageUsd":0.913627,"inputTokens":46820065,"outputTokens":181999}"#.utf8)
    )
    expect(wokeyUsage.requestCount == 347, "Wokey requestCount 解析")
    expect(abs((wokeyUsage.totalUsd ?? 0) - 0.913627) < 0.000001, "Wokey totalUsd 解析")
    expect(wokeyUsage.inputTokens == 46_820_065, "Wokey inputTokens 解析")
    expect(wokeyUsage.outputTokens == 181_999, "Wokey outputTokens 解析")

    // Wokey 今日 / 本周 / 本月花费
    let wokeyKey = try ApiUsageFetcher.parseWokeyKeyUsage(
        Data(#"{"label":"sk-xxxx","usage":0.913627,"usage_daily":0.12,"usage_weekly":0.5,"usage_monthly":0.913627,"limit":null}"#.utf8)
    )
    expect(abs((wokeyKey.todayUsed ?? 0) - 0.12) < 0.000001, "Wokey usage_daily 解析")
    expect(abs((wokeyKey.monthlyUsed ?? 0) - 0.913627) < 0.000001, "Wokey usage_monthly 解析")

    // DeepSeek 余额（金额为字符串）
    let deepseek = try ApiUsageFetcher.parseDeepSeekBalance(
        Data(#"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"4.01","granted_balance":"0.00","topped_up_balance":"4.01"}]}"#.utf8)
    )
    expect(deepseek.isAvailable, "DeepSeek is_available 解析")
    expect(deepseek.currency == "CNY", "DeepSeek currency 解析")
    expect(abs(deepseek.totalBalance - 4.01) < 0.000001, "DeepSeek total_balance 字符串解析")

    // DeepSeek 多币种优先取 CNY
    let deepseekMulti = try ApiUsageFetcher.parseDeepSeekBalance(
        Data(#"{"is_available":false,"balance_infos":[{"currency":"USD","total_balance":"1.00"},{"currency":"CNY","total_balance":"9.90"}]}"#.utf8)
    )
    expect(deepseekMulti.currency == "CNY" && abs(deepseekMulti.totalBalance - 9.90) < 0.000001, "DeepSeek 多币种优先 CNY")
    expect(!deepseekMulti.isAvailable, "DeepSeek is_available=false 解析")

    // 无效 JSON 应抛 parseError
    var parseFailed = false
    do {
        _ = try ApiUsageFetcher.parseWokeyBalance(Data(#"{"foo":1}"#.utf8))
    } catch ApiFetchError.parseError {
        parseFailed = true
    } catch {}
    expect(parseFailed, "缺 availableUsd 应抛 parseError")

    // 每日花费推算：首次建基线 -> 同日下降记花费 -> 充值上涨记 0 -> 跨天下降归入当天
    var snap = ApiUsageSnapshot(currency: "CNY")
    let d1 = makeDate(2026, 6, 10, 9)
    let d1Later = makeDate(2026, 6, 10, 18)
    let d1TopUp = makeDate(2026, 6, 10, 20)
    let d2 = makeDate(2026, 6, 11, 10)

    snap.applyBalance(10.0, now: d1)
    expect(snap.todaySpend(now: d1) == 0, "首次记录今日花费应为 0（只建基线）")
    expect(!snap.isLowBalance, "余额 10 不应警示")

    snap.applyBalance(8.5, now: d1Later)
    expect(abs((snap.todaySpend(now: d1Later) ?? 0) - 1.5) < 0.000001, "同日余额下降 1.5 应记今日花费 1.5")

    snap.applyBalance(20.0, now: d1TopUp)
    expect(abs((snap.todaySpend(now: d1TopUp) ?? 0) - 1.5) < 0.000001, "充值上涨不应增加今日花费")

    snap.applyBalance(19.0, now: d2)
    let points = snap.recentDailySpend(days: 7, now: d2)
    expect(points.count == 7, "近 7 天花费点应为 7 个")
    expect(abs(points[5].amount - 1.5) < 0.000001, "昨日花费应为 1.5")
    expect(abs(points[6].amount - 1.0) < 0.000001, "跨天下降 1.0 应归入今日")

    snap.applyBalance(4.01, now: d2)
    expect(snap.isLowBalance, "余额 4.01 < 5 应警示低余额")

    // 换 key 重置快照
    snap.resetForKeyChange()
    expect(snap.balance == nil && snap.dailySpendHistory.isEmpty && snap.currency == "CNY", "换 key 应清空快照并保留币种")

    // ApiUsageState：key 变化才重置对应快照
    var state = ApiUsageState()
    state.wokey.applyBalance(4.09, now: d1)
    let changed1 = state.updateApiKeys(wokeyKey: "key-a", deepseekKey: "")
    expect(changed1 && state.wokey.balance == nil, "首次填 Wokey key 应重置其快照")
    state.wokey.applyBalance(4.09, now: d1)
    let changed2 = state.updateApiKeys(wokeyKey: "key-a", deepseekKey: "key-b")
    expect(changed2 && state.wokey.balance != nil, "Wokey key 未变时不应重置其快照")
    expect(state.hasAnyKey, "填了 key 后 hasAnyKey 应为 true")

    // 旧版同步 JSON（无 API key 字段）向后兼容
    let legacy = try JSONDecoder().decode(
        SyncConfigPayload.self,
        from: Data(#"{"version":2,"subscriptions":[{"name":"机场 A","url":"https://a.example.com/sub"}]}"#.utf8)
    )
    expect(legacy.wokeyApiKey == nil && legacy.deepseekApiKey == nil, "旧版同步 JSON 应兼容解析为无 API key")
    expect(legacy.subscriptions.count == 1, "旧版同步 JSON 订阅应正常解析")

    // 金额 / Token 格式化
    expect(MoneyFormatter.format(4.086373, currency: "USD") == "$4.09", "USD 金额格式化")
    expect(MoneyFormatter.format(4.01, currency: "CNY") == "¥4.01", "CNY 金额格式化")
    expect(MoneyFormatter.format(nil, currency: "USD") == "--", "空金额格式化")
    expect(MoneyFormatter.formatTokens(46_820_065) == "4682万", "Token 万级格式化")
    expect(MoneyFormatter.formatTokens(181_999) == "18.2万", "Token 小数万格式化")
}


// MARK: - DeepSeek 峰谷时段与单价测试（上海时间）

do {
    var shanghai = Calendar(identifier: .gregorian)
    shanghai.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    func shDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        comps.hour = h; comps.minute = min; comps.second = 0
        comps.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return shanghai.date(from: comps)!
    }
    func hourMinute(_ date: Date?) -> (Int, Int)? {
        guard let date else { return nil }
        return (shanghai.component(.hour, from: date), shanghai.component(.minute, from: date))
    }

    // 2026-12-24 周四 14:47 下午峰时 -> 谷时 18:00，倒计时 3 小时 13 分
    let thuPeak = DeepSeekPricing.status(at: shDate(2026, 12, 24, 14, 47))
    expect(thuPeak.isPeak, "周四 14:47 应为峰时")
    expect(hourMinute(thuPeak.nextValleyStart)?.0 == 18, "下午峰时下一个谷时应为 18:00")
    let secUntilValley: TimeInterval = thuPeak.secondsUntilValley ?? 0
    let expectedSec: TimeInterval = 3 * 3600 + 13 * 60
    expect(abs(secUntilValley - expectedSec) < 1, "距谷时应为 3 小时 13 分")
    expect(DeepSeekPricing.formatCountdown(seconds: thuPeak.secondsUntilValley ?? 0) == "3小时13分", "倒计时格式化")

    // 上午峰时 -> 午间谷时 12:00；边界 09:00 峰、12:00 谷、14:00 峰、18:00 谷
    expect(DeepSeekPricing.isPeak(at: shDate(2026, 12, 24, 9, 0)), "09:00 应为峰时")
    expect(hourMinute(DeepSeekPricing.status(at: shDate(2026, 12, 24, 10, 30)).nextValleyStart)?.0 == 12,
           "上午峰时下一个谷时应为 12:00")
    expect(!DeepSeekPricing.isPeak(at: shDate(2026, 12, 24, 12, 0)), "12:00 应为谷时")
    expect(!DeepSeekPricing.isPeak(at: shDate(2026, 12, 24, 8, 59)), "08:59 应为谷时")
    expect(DeepSeekPricing.isPeak(at: shDate(2026, 12, 24, 14, 0)), "14:00 应为峰时")
    expect(!DeepSeekPricing.isPeak(at: shDate(2026, 12, 24, 18, 0)), "18:00 应为谷时")

    // 午间谷时半价至 14:00；清晨谷时半价至 09:00
    let lunch = DeepSeekPricing.status(at: shDate(2026, 12, 24, 12, 30))
    expect(!lunch.isPeak && hourMinute(lunch.nextPeakStart)?.0 == 14, "午间谷时半价至 14:00")
    let early = DeepSeekPricing.status(at: shDate(2026, 12, 24, 3, 0))
    expect(!early.isPeak && hourMinute(early.nextPeakStart)?.0 == 9, "清晨谷时半价至 09:00")

    // 周五傍晚谷时 -> 跨周末半价至下周一 09:00；周六/周日全天谷时
    let friEvening = DeepSeekPricing.status(at: shDate(2026, 12, 25, 18, 30))
    expect(!friEvening.isPeak, "周五 18:30 应为谷时")
    expect(friEvening.nextPeakStart == shDate(2026, 12, 28, 9, 0), "周五傍晚半价应跨周末至周一 09:00")
    expect(DeepSeekPricing.formatBoundary(friEvening.nextPeakStart!, relativeTo: shDate(2026, 12, 25, 18, 30)) == "周一 09:00",
           "跨天边界格式化应带星期")
    expect(!DeepSeekPricing.isPeak(at: shDate(2026, 12, 26, 10, 0)), "周六 10:00 应为谷时")
    expect(!DeepSeekPricing.isPeak(at: shDate(2026, 12, 27, 15, 0)), "周日 15:00 应为谷时")
    expect(DeepSeekPricing.status(at: shDate(2026, 12, 26, 10, 0)).nextPeakStart == shDate(2026, 12, 28, 9, 0),
           "周六半价应至周一 09:00")

    // 单价：峰时 Flash 输入 ¥2/输出 ¥8、Pro ¥9/¥27；谷时恰为一半
    let peak = DeepSeekPricing.prices(isPeak: true)
    let valley = DeepSeekPricing.prices(isPeak: false)
    expect(peak[0].input == 2 && peak[0].output == 8 && peak[0].cacheHitInput == 0.04, "Flash 峰时单价")
    expect(peak[1].input == 9 && peak[1].output == 27 && peak[1].cacheHitInput == 0.30, "Pro 峰时单价")
    for (p, v) in zip(peak, valley) {
        expect(v.input * 2 == p.input && v.output * 2 == p.output && v.cacheHitInput * 2 == p.cacheHitInput,
               "\(p.modelName) 谷时单价应为峰时一半")
    }
    expect(DeepSeekPricing.formatPrice(2) == "¥2", "单价格式化 ¥2")
    expect(DeepSeekPricing.formatPrice(4.5) == "¥4.5", "单价格式化 ¥4.5")
    expect(DeepSeekPricing.formatPrice(0.15) == "¥0.15", "单价格式化 ¥0.15")
    expect(DeepSeekPricing.formatPrice(0.30) == "¥0.3", "单价格式化去尾零")
}

print("✅ SubPulseCore 测试完成：通过 \(passed) 项，失败 \(failed) 项")
if failed > 0 {
    exit(1)
}
