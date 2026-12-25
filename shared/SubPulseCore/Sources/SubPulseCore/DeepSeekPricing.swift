import Foundation

/// DeepSeek 官方 API 峰谷时段（2026-12-24 核对现行规则）：
/// 北京时间周一至周五 09:00-12:00、14:00-18:00 为峰时，其余时段（含周末全天）为谷时，谷时半价。
/// 法定节假日官方亦按谷时计费，本实现未内置节假日表，仅按工作日/周末判断。
public enum DeepSeekPeriod: Equatable, Sendable {
    case peak
    case valley

    public var isPeak: Bool { self == .peak }
}

/// 单个模型当前时段单价（人民币 / 百万 token）
public struct DeepSeekModelPrice: Equatable, Sendable {
    public let modelName: String
    /// 输入（缓存命中）
    public let cacheHitInput: Double
    /// 输入（缓存未命中）
    public let input: Double
    /// 输出
    public let output: Double

    public init(modelName: String, cacheHitInput: Double, input: Double, output: Double) {
        self.modelName = modelName
        self.cacheHitInput = cacheHitInput
        self.input = input
        self.output = output
    }
}

/// 某一时刻的峰谷状态快照
public struct DeepSeekPricingStatus: Equatable, Sendable {
    public let period: DeepSeekPeriod
    public let checkedAt: Date
    /// 峰时：下一个谷时段开始时刻；谷时为 nil
    public let nextValleyStart: Date?
    /// 谷时：下一个峰时段开始时刻（半价截止）；峰时为 nil
    public let nextPeakStart: Date?
    /// 当前时段各模型单价（人民币 / 百万 token）
    public let prices: [DeepSeekModelPrice]

    public var isPeak: Bool { period.isPeak }

    /// 距下一个谷时段的秒数（仅峰时有值）
    public var secondsUntilValley: TimeInterval? {
        guard let nextValleyStart else { return nil }
        return max(0, nextValleyStart.timeIntervalSince(checkedAt))
    }
}

public enum DeepSeekPricing {
    public static let timeZone = TimeZone(identifier: "Asia/Shanghai")!

    private static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    /// 峰时单价（人民币 / 百万 token，2026-12-24 核对官方价目）
    public static let peakPrices: [DeepSeekModelPrice] = [
        DeepSeekModelPrice(modelName: "Flash", cacheHitInput: 0.04, input: 2, output: 8),
        DeepSeekModelPrice(modelName: "Pro", cacheHitInput: 0.30, input: 9, output: 27),
    ]

    /// 谷时单价 = 峰时一半
    public static let valleyPrices: [DeepSeekModelPrice] = peakPrices.map {
        DeepSeekModelPrice(
            modelName: $0.modelName,
            cacheHitInput: $0.cacheHitInput / 2,
            input: $0.input / 2,
            output: $0.output / 2
        )
    }

    public static func prices(isPeak: Bool) -> [DeepSeekModelPrice] {
        isPeak ? peakPrices : valleyPrices
    }

    public static func isPeak(at date: Date) -> Bool {
        let cal = calendar
        let weekday = cal.component(.weekday, from: date) // 1=周日 ... 7=周六
        guard (2...6).contains(weekday) else { return false }
        let minuteOfDay = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        return (9 * 60..<12 * 60).contains(minuteOfDay)
            || (14 * 60..<18 * 60).contains(minuteOfDay)
    }

    public static func status(at date: Date = Date()) -> DeepSeekPricingStatus {
        let peak = isPeak(at: date)
        return DeepSeekPricingStatus(
            period: peak ? .peak : .valley,
            checkedAt: date,
            nextValleyStart: peak ? currentPeakEnd(at: date) : nil,
            nextPeakStart: peak ? nil : nextPeakStart(after: date),
            prices: prices(isPeak: peak)
        )
    }

    /// 当前峰时段的结束时刻（即下一个谷时段开始）：上午峰 -> 12:00，下午峰 -> 18:00
    private static func currentPeakEnd(at date: Date) -> Date? {
        let hour = calendar.component(.hour, from: date)
        return dateOnSameDay(as: date, hour: hour < 12 ? 12 : 18)
    }

    /// 谷时之后下一个峰时段开始：跨午间、傍晚与周末逐日寻找工作日 09:00 / 14:00
    private static func nextPeakStart(after date: Date) -> Date? {
        let cal = calendar
        for dayOffset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: dayOffset, to: date) else { continue }
            let weekday = cal.component(.weekday, from: day)
            guard (2...6).contains(weekday) else { continue }
            for hour in [9, 14] {
                if let candidate = dateOnSameDay(as: day, hour: hour), candidate > date {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func dateOnSameDay(as date: Date, hour: Int) -> Date? {
        let cal = calendar
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        comps.hour = hour
        comps.minute = 0
        comps.second = 0
        comps.timeZone = timeZone
        return cal.date(from: comps)
    }

    // MARK: - 展示格式化

    /// 单价格式化：¥2 / ¥4.5 / ¥0.30（去掉无意义的尾随零，最多两位小数）
    public static func formatPrice(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "¥" + text
    }

    /// 倒计时格式化：3小时13分 / 45分 / 不到1分
    public static func formatCountdown(seconds: TimeInterval) -> String {
        let totalMinutes = Int((seconds / 60).rounded(.up))
        if totalMinutes < 1 { return "不到1分" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 { return "\(minutes)分" }
        if minutes == 0 { return "\(hours)小时" }
        return "\(hours)小时\(minutes)分"
    }

    /// 时刻格式化（上海时间）：今天内显示 HH:mm，跨天带星期，如「周一 09:00」
    public static func formatBoundary(_ date: Date, relativeTo now: Date) -> String {
        let cal = calendar
        let time = String(
            format: "%02d:%02d",
            cal.component(.hour, from: date),
            cal.component(.minute, from: date)
        )
        if cal.isDate(date, inSameDayAs: now) { return time }
        let weekdayNames = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekday = cal.component(.weekday, from: date)
        return "\(weekdayNames[weekday]) \(time)"
    }
}
