import Foundation

/// 流量健康状态等级
enum TrafficStatusLevel {
    case normal      // < 80%
    case warning     // 80% - 95% 或 7 天内到期
    case critical    // >= 95% 或已过期
    case unknown     // 尚未获取到流量信息
}

/// 单个机场订阅数据模型
struct SubscriptionItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var url: String
    var userAgent: String = "clash.meta"

    // 流量信息（单位：字节）
    var uploadBytes: Int64?
    var downloadBytes: Int64?
    var totalBytes: Int64?
    var expireTimestamp: Int64? // Unix 秒级时间戳

    var lastUpdated: Date?
    var lastError: String?

    // 每日用量统计字段
    var usageDateKey: String?
    var todayStartUsedBytes: Int64?
    var yesterdayUsedBytes: Int64?
    var lastKnownUsedBytes: Int64?

    /// 已用流量（上传 + 下载）
    var usedBytes: Int64? {
        guard let up = uploadBytes, let down = downloadBytes else { return nil }
        return max(0, up + down)
    }

    /// 今日用量
    var todayUsedBytes: Int64? {
        guard let used = usedBytes,
              let start = todayStartUsedBytes,
              usageDateKey == DailyUsageHelper.todayKey() else { return nil }
        return max(0, used - start)
    }

    mutating func applyRefreshedTraffic(_ info: ParsedTrafficInfo, now: Date = Date()) {
        let newUsed = max(0, info.upload + info.download)
        let todayKey = DailyUsageHelper.todayKey(now)
        let yesterdayKey = DailyUsageHelper.yesterdayKey(now)

        if usageDateKey == nil {
            usageDateKey = todayKey
            todayStartUsedBytes = newUsed
        } else if usageDateKey == todayKey {
            let start = todayStartUsedBytes ?? newUsed
            todayStartUsedBytes = newUsed < start ? newUsed : start
        } else if usageDateKey == yesterdayKey {
            let prevStart = todayStartUsedBytes ?? newUsed
            let prevEnd = lastKnownUsedBytes ?? newUsed
            yesterdayUsedBytes = max(0, prevEnd - prevStart)
            usageDateKey = todayKey
            todayStartUsedBytes = newUsed < prevEnd ? newUsed : prevEnd
        } else {
            yesterdayUsedBytes = nil
            usageDateKey = todayKey
            todayStartUsedBytes = newUsed
        }

        uploadBytes = info.upload
        downloadBytes = info.download
        totalBytes = info.total
        expireTimestamp = info.expire
        lastUpdated = now
        lastError = nil
        lastKnownUsedBytes = newUsed
    }

    /// 剩余流量
    var remainingBytes: Int64? {
        guard let total = totalBytes, let used = usedBytes else { return nil }
        return max(0, total - used)
    }

    /// 已用比例（0.0 ~ 1.0）
    var usageRatio: Double? {
        guard let total = totalBytes, total > 0, let used = usedBytes else { return nil }
        return min(1.0, max(0.0, Double(used) / Double(total)))
    }

    /// 距离到期的剩余天数（nil 表示无到期时间或长期有效）
    var daysUntilExpire: Int? {
        guard let expire = expireTimestamp, expire > 0 else { return nil }
        let expireDate = Date(timeIntervalSince1970: TimeInterval(expire))
        let diff = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: expireDate))
        return diff.day
    }

    /// 到期日期格式化
    var expireDateText: String {
        guard let expire = expireTimestamp, expire > 0 else { return "长期有效" }
        let date = Date(timeIntervalSince1970: TimeInterval(expire))
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStr = formatter.string(from: date)
        if let days = daysUntilExpire {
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
    var statusLevel: TrafficStatusLevel {
        if let days = daysUntilExpire, days < 0 {
            return .critical
        }
        guard let ratio = usageRatio else { return .unknown }
        if ratio >= 0.95 { return .critical }
        if ratio >= 0.80 { return .warning }
        if let days = daysUntilExpire, days <= 7 { return .warning }
        return .normal
    }
}

/// 跨端互通的导出/导入配置格式（macOS 与 Android 通用）
struct SyncConfigPayload: Codable {
    var version: Int = 1
    var subscriptions: [SyncSubscriptionEntry]
}

struct SyncSubscriptionEntry: Codable {
    var name: String
    var url: String
    var userAgent: String?
}

enum DailyUsageHelper {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func todayKey(_ date: Date = Date()) -> String {
        formatter.string(from: date)
    }

    static func yesterdayKey(_ date: Date = Date()) -> String {
        let prev = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        return formatter.string(from: prev)
    }
}

/// 字节数格式化工具
enum ByteFormatter {
    static func format(_ bytes: Int64?) -> String {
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

    /// 紧凑格式（用于菜单栏显示）
    static func formatCompact(_ bytes: Int64?) -> String {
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
