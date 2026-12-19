import Foundation

/// 流量健康状态等级
public enum TrafficStatusLevel: Equatable, Sendable {
    case normal      // < 80%
    case warning     // 80% - 95% 或 7 天内到期
    case critical    // >= 95% 或已过期
    case unknown     // 尚未获取到流量信息
}

/// 每日用量条目（用于趋势图展示）
public struct DailyUsagePoint: Identifiable, Equatable, Sendable {
    public var id: String { dateKey }
    public let dateKey: String
    public let shortLabel: String
    public let bytes: Int64

    public init(dateKey: String, shortLabel: String, bytes: Int64) {
        self.dateKey = dateKey
        self.shortLabel = shortLabel
        self.bytes = bytes
    }
}

/// 单个机场订阅数据模型
public struct SubscriptionItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var url: String
    public var userAgent: String = "clash.meta"
    public var websiteURL: String? = nil
    public var resetDay: Int? = nil // 1...31，nil 表示未设置每月重置日

    // 流量信息（单位：字节）
    public var uploadBytes: Int64?
    public var downloadBytes: Int64?
    public var totalBytes: Int64? // nil 或 0 表示不限流量
    public var expireTimestamp: Int64? // Unix 秒级时间戳

    public var lastUpdated: Date?
    public var lastError: String?

    // 每日用量统计字段（保留旧字段以向后兼容）
    public var usageDateKey: String?
    public var todayStartUsedBytes: Int64?
    public var yesterdayUsedBytes: Int64?
    public var lastKnownUsedBytes: Int64?
    /// 近 30 天按日增量记录（"yyyy-MM-dd" -> 当日消耗字节数）
    public var dailyUsageHistory: [String: Int64] = [:]

    public init(
        id: UUID = UUID(),
        name: String,
        url: String,
        userAgent: String = "clash.meta",
        websiteURL: String? = nil,
        resetDay: Int? = nil,
        uploadBytes: Int64? = nil,
        downloadBytes: Int64? = nil,
        totalBytes: Int64? = nil,
        expireTimestamp: Int64? = nil,
        lastUpdated: Date? = nil,
        lastError: String? = nil,
        usageDateKey: String? = nil,
        todayStartUsedBytes: Int64? = nil,
        yesterdayUsedBytes: Int64? = nil,
        lastKnownUsedBytes: Int64? = nil,
        dailyUsageHistory: [String: Int64] = [:]
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.userAgent = userAgent
        self.websiteURL = websiteURL
        self.resetDay = resetDay
        self.uploadBytes = uploadBytes
        self.downloadBytes = downloadBytes
        self.totalBytes = totalBytes
        self.expireTimestamp = expireTimestamp
        self.lastUpdated = lastUpdated
        self.lastError = lastError
        self.usageDateKey = usageDateKey
        self.todayStartUsedBytes = todayStartUsedBytes
        self.yesterdayUsedBytes = yesterdayUsedBytes
        self.lastKnownUsedBytes = lastKnownUsedBytes
        self.dailyUsageHistory = dailyUsageHistory
    }

    enum CodingKeys: String, CodingKey {
        case id, name, url, userAgent, websiteURL, resetDay
        case uploadBytes, downloadBytes, totalBytes, expireTimestamp
        case lastUpdated, lastError
        case usageDateKey, todayStartUsedBytes, yesterdayUsedBytes, lastKnownUsedBytes
        case dailyUsageHistory
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        url = try c.decode(String.self, forKey: .url)
        userAgent = try c.decodeIfPresent(String.self, forKey: .userAgent) ?? "clash.meta"
        websiteURL = try c.decodeIfPresent(String.self, forKey: .websiteURL)
        resetDay = try c.decodeIfPresent(Int.self, forKey: .resetDay)
        uploadBytes = try c.decodeIfPresent(Int64.self, forKey: .uploadBytes)
        downloadBytes = try c.decodeIfPresent(Int64.self, forKey: .downloadBytes)
        totalBytes = try c.decodeIfPresent(Int64.self, forKey: .totalBytes)
        expireTimestamp = try c.decodeIfPresent(Int64.self, forKey: .expireTimestamp)
        lastUpdated = try c.decodeIfPresent(Date.self, forKey: .lastUpdated)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        usageDateKey = try c.decodeIfPresent(String.self, forKey: .usageDateKey)
        todayStartUsedBytes = try c.decodeIfPresent(Int64.self, forKey: .todayStartUsedBytes)
        yesterdayUsedBytes = try c.decodeIfPresent(Int64.self, forKey: .yesterdayUsedBytes)
        lastKnownUsedBytes = try c.decodeIfPresent(Int64.self, forKey: .lastKnownUsedBytes)

        var history = try c.decodeIfPresent([String: Int64].self, forKey: .dailyUsageHistory) ?? [:]
        // 从 v1.3 标量字段平滑迁移
        if history.isEmpty, let dateKey = usageDateKey {
            if let start = todayStartUsedBytes, let last = lastKnownUsedBytes {
                history[dateKey] = max(0, last - start)
            }
            if let yBytes = yesterdayUsedBytes, let prevDate = DailyUsageHelper.previousDayKey(from: dateKey) {
                history[prevDate] = max(0, yBytes)
            }
        }
        dailyUsageHistory = history
    }

    /// 是否为不限流量套餐（有流量响应但 total 为 0 或缺失）
    public var isUnlimitedTraffic: Bool {
        if let total = totalBytes {
            return total <= 0 && (uploadBytes != nil || downloadBytes != nil || expireTimestamp != nil)
        }
        return uploadBytes != nil || downloadBytes != nil || expireTimestamp != nil
    }

    /// 已用流量（上传 + 下载）
    public var usedBytes: Int64? {
        guard let up = uploadBytes, let down = downloadBytes else { return nil }
        return max(0, up + down)
    }

    /// 今日用量
    public var todayUsedBytes: Int64? {
        todayUsedBytes(now: Date())
    }

    public func todayUsedBytes(now: Date) -> Int64? {
        let key = DailyUsageHelper.todayKey(now)
        if let recorded = dailyUsageHistory[key] {
            return max(0, recorded)
        }
        return nil
    }

    /// 昨日用量（严格按昨日日期键查询，跨天未刷新不会误显前天数据）
    public var yesterdayUsedBytesAccurate: Int64? {
        yesterdayUsedBytes(now: Date())
    }

    public func yesterdayUsedBytes(now: Date) -> Int64? {
        let key = DailyUsageHelper.yesterdayKey(now)
        if let recorded = dailyUsageHistory[key] {
            return max(0, recorded)
        }
        return nil
    }

    /// 获取近 N 天用量点（从旧到新）
    public func recentDailyUsage(days: Int = 7, now: Date = Date()) -> [DailyUsagePoint] {
        guard days > 0 else { return [] }
        let cal = Calendar.current
        return (0..<days).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let key = DailyUsageHelper.todayKey(date)
            let label = DailyUsageHelper.shortDayLabel(date)
            return DailyUsagePoint(dateKey: key, shortLabel: label, bytes: max(0, dailyUsageHistory[key] ?? 0))
        }
    }

    /// 近 N 天日均消耗（仅统计有记录且 > 0 的天数）
    public func averageDailyBytes(days: Int = 7, now: Date = Date()) -> Int64? {
        let points = recentDailyUsage(days: days, now: now).filter { $0.bytes > 0 }
        guard !points.isEmpty else { return nil }
        let sum = points.reduce(Int64(0)) { $0 + $1.bytes }
        return sum / Int64(points.count)
    }

    /// 按近 7 天日均预估剩余可用天数
    public func estimatedRemainingDays(now: Date = Date()) -> Int? {
        guard !isUnlimitedTraffic,
              let remaining = remainingBytes, remaining > 0,
              let avg = averageDailyBytes(days: 7, now: now), avg > 0 else {
            return nil
        }
        return Int(remaining / avg)
    }

    /// 修改订阅 URL 时重置所有流量与历史基线，避免新旧机场混算
    public mutating func resetTrafficHistoryForURLChange() {
        uploadBytes = nil
        downloadBytes = nil
        totalBytes = nil
        expireTimestamp = nil
        lastUpdated = nil
        lastError = nil
        usageDateKey = nil
        todayStartUsedBytes = nil
        yesterdayUsedBytes = nil
        lastKnownUsedBytes = nil
        dailyUsageHistory = [:]
    }

    /// 应用一次成功拉取的流量数据，按增量累计当日用量（支持跨天、月度重置分段累加与 30 天滚动裁剪）
    public mutating func applyRefreshedTraffic(_ info: ParsedTrafficInfo, now: Date = Date()) {
        let newUsed = max(0, info.upload + info.download)
        let todayKey = DailyUsageHelper.todayKey(now)
        let yesterdayKey = DailyUsageHelper.yesterdayKey(now)

        if let prevKey = usageDateKey, let prevLast = lastKnownUsedBytes {
            if prevKey == todayKey {
                // 同一天内：若发生月度流量重置（newUsed < prevLast），把重置后的 newUsed 累加到今日已记录用量中，不抹平重置前用量
                let delta = newUsed >= prevLast ? (newUsed - prevLast) : newUsed
                dailyUsageHistory[todayKey] = max(0, (dailyUsageHistory[todayKey] ?? 0) + delta)
                todayStartUsedBytes = min(todayStartUsedBytes ?? newUsed, newUsed)
            } else {
                // 跨天：若此前有跨天未刷新的增量，归入今日（若发生重置则取 newUsed）
                let delta = newUsed >= prevLast ? (newUsed - prevLast) : newUsed
                dailyUsageHistory[todayKey] = max(0, (dailyUsageHistory[todayKey] ?? 0) + delta)
                usageDateKey = todayKey
                todayStartUsedBytes = newUsed
            }
        } else {
            // 首次记录：初始化今日基线，不把历史累计总用量算作今日用量
            usageDateKey = todayKey
            todayStartUsedBytes = newUsed
            if dailyUsageHistory[todayKey] == nil {
                dailyUsageHistory[todayKey] = 0
            }
        }

        // 保留最近 30 天记录
        let cutoffKey = DailyUsageHelper.dayKey(daysAgo: 30, from: now)
        dailyUsageHistory = dailyUsageHistory.filter { $0.key >= cutoffKey }
        yesterdayUsedBytes = dailyUsageHistory[yesterdayKey]

        uploadBytes = info.upload
        downloadBytes = info.download
        totalBytes = info.total
        expireTimestamp = info.expire
        lastUpdated = now
        lastError = nil
        lastKnownUsedBytes = newUsed

        // 若服务端下发了官网链接且用户尚未手填，自动填充
        if (websiteURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
           let web = info.webPageURL, !web.isEmpty {
            websiteURL = web
        }
    }

    /// 剩余流量（不限流套餐返回 nil）
    public var remainingBytes: Int64? {
        guard let total = totalBytes, total > 0, let used = usedBytes else { return nil }
        return max(0, total - used)
    }

    /// 已用比例（0.0 ~ 1.0；不限流套餐返回 nil）
    public var usageRatio: Double? {
        guard let total = totalBytes, total > 0, let used = usedBytes else { return nil }
        return min(1.0, max(0.0, Double(used) / Double(total)))
    }

    /// 距离到期的剩余天数（nil 表示无到期时间或长期有效）
    public var daysUntilExpire: Int? {
        daysUntilExpire(now: Date())
    }

    public func daysUntilExpire(now: Date) -> Int? {
        guard let expire = expireTimestamp, expire > 0 else { return nil }
        let expireDate = Date(timeIntervalSince1970: TimeInterval(expire))
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: expireDate))
        return diff.day
    }

    /// 距离下次月度流量重置的剩余天数
    public func daysUntilReset(now: Date = Date()) -> Int? {
        guard let resetDay = resetDay, (1...31).contains(resetDay) else { return nil }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let comps = cal.dateComponents([.year, .month, .day], from: todayStart)
        guard let year = comps.year, let month = comps.month else { return nil }

        func clampedDate(y: Int, m: Int, d: Int) -> Date? {
            var c = DateComponents(year: y, month: m, day: 1)
            guard let first = cal.date(from: c),
                  let range = cal.range(of: .day, in: .month, for: first) else { return nil }
            c.day = min(d, range.count)
            return cal.date(from: c)
        }

        guard let thisMonthReset = clampedDate(y: year, m: month, d: resetDay) else { return nil }
        if thisMonthReset >= todayStart {
            return cal.dateComponents([.day], from: todayStart, to: thisMonthReset).day
        }
        let nextMonth = month == 12 ? 1 : month + 1
        let nextYear = month == 12 ? year + 1 : year
        guard let nextReset = clampedDate(y: nextYear, m: nextMonth, d: resetDay) else { return nil }
        return cal.dateComponents([.day], from: todayStart, to: nextReset).day
    }

    /// 到期日期格式化
    public var expireDateText: String {
        expireDateText(now: Date())
    }

    public func expireDateText(now: Date) -> String {
        guard let expire = expireTimestamp, expire > 0 else { return "长期有效" }
        let date = Date(timeIntervalSince1970: TimeInterval(expire))
        let dateStr = DailyUsageHelper.todayKey(date)
        if let days = daysUntilExpire(now: now) {
            if days < 0 {
                return "\(dateStr)（已过期）"
            } else if days == 0 {
                return "\(dateStr)（今天到期）"
            } else {
                return "\(dateStr)（剩 \(days) 天）"
            }
        }
        return dateStr
    }

    /// 健康状态
    public var statusLevel: TrafficStatusLevel {
        statusLevel(now: Date())
    }

    public func statusLevel(now: Date) -> TrafficStatusLevel {
        if let days = daysUntilExpire(now: now), days < 0 {
            return .critical
        }
        if isUnlimitedTraffic {
            if let days = daysUntilExpire(now: now), days <= 7 {
                return .warning
            }
            return .normal
        }
        guard let ratio = usageRatio else { return .unknown }
        if ratio >= 0.95 { return .critical }
        if ratio >= 0.80 { return .warning }
        if let days = daysUntilExpire(now: now), days <= 7 { return .warning }
        return .normal
    }
}

/// 跨端互通的导出/导入与 WebDAV 同步配置格式（v2，向后兼容 v1）
public struct SyncConfigPayload: Codable, Equatable, Sendable {
    public var version: Int = 2
    public var updatedAt: Int64?
    public var primaryUrl: String?
    public var subscriptions: [SyncSubscriptionEntry]
    /// v1.6 新增：API 用量模块的 key（可选字段，旧版本数据缺省为 nil，向后兼容）
    public var wokeyApiKey: String?
    public var deepseekApiKey: String?

    public init(
        version: Int = 2,
        updatedAt: Int64? = Int64(Date().timeIntervalSince1970),
        primaryUrl: String? = nil,
        subscriptions: [SyncSubscriptionEntry],
        wokeyApiKey: String? = nil,
        deepseekApiKey: String? = nil
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.primaryUrl = primaryUrl
        self.subscriptions = subscriptions
        self.wokeyApiKey = wokeyApiKey
        self.deepseekApiKey = deepseekApiKey
    }
}

public struct SyncSubscriptionEntry: Codable, Equatable, Sendable {
    public var name: String
    public var url: String
    public var userAgent: String?
    public var websiteURL: String?
    public var resetDay: Int?

    public init(
        name: String,
        url: String,
        userAgent: String? = nil,
        websiteURL: String? = nil,
        resetDay: Int? = nil
    ) {
        self.name = name
        self.url = url
        self.userAgent = userAgent
        self.websiteURL = websiteURL
        self.resetDay = resetDay
    }
}

public enum DailyUsageHelper {
    private static let lock = NSLock()
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f
    }()

    public static func todayKey(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(from: date)
    }

    public static func shortDayLabel(_ date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return shortFormatter.string(from: date)
    }

    public static func yesterdayKey(_ date: Date = Date()) -> String {
        let prev = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        return todayKey(prev)
    }

    public static func dayKey(daysAgo: Int, from date: Date = Date()) -> String {
        let target = Calendar.current.date(byAdding: .day, value: -daysAgo, to: date) ?? date
        return todayKey(target)
    }

    public static func previousDayKey(from dateKey: String) -> String? {
        lock.lock()
        let parsed = formatter.date(from: dateKey)
        lock.unlock()
        guard let date = parsed,
              let prev = Calendar.current.date(byAdding: .day, value: -1, to: date) else {
            return nil
        }
        return todayKey(prev)
    }

    public static func relativeTimeString(for date: Date, relativeTo now: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return relativeFormatter.localizedString(for: date, relativeTo: now)
    }
}

/// 字节数格式化工具
public enum ByteFormatter {
    public static func format(_ bytes: Int64?) -> String {
        guard let bytes = bytes else { return "--" }
        let kb = 1024.0
        let mb = kb * 1024.0
        let gb = mb * 1024.0
        let tb = gb * 1024.0
        let val = Double(bytes)
        if val >= tb {
            return String(format: "%.2f TB", val / tb)
        } else if val >= gb {
            return String(format: "%.2f GB", val / gb)
        } else if val >= mb {
            return String(format: "%.1f MB", val / mb)
        } else if val >= kb {
            return String(format: "%.0f KB", val / kb)
        } else {
            return "\(bytes) B"
        }
    }

    /// 紧凑格式（用于菜单栏与小组件）
    public static func formatCompact(_ bytes: Int64?) -> String {
        guard let bytes = bytes else { return "--" }
        let gb = 1024.0 * 1024.0 * 1024.0
        let tb = gb * 1024.0
        let val = Double(bytes)
        if val >= tb {
            return String(format: "%.1fT", val / tb)
        } else if val >= gb {
            return String(format: "%.0fG", val / gb)
        } else {
            let mb = 1024.0 * 1024.0
            return String(format: "%.0fM", val / mb)
        }
    }
}
