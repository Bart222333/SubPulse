import Foundation

/// API 服务商（v1.6 新增：Wokey / DeepSeek 官方）
public enum ApiProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case wokey
    case deepseek

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wokey: return "Wokey"
        case .deepseek: return "DeepSeek"
        }
    }

    /// 余额币种
    public var currency: String {
        switch self {
        case .wokey: return "USD"
        case .deepseek: return "CNY"
        }
    }

    /// 低余额警示阈值（各自币种单位）
    public var lowBalanceThreshold: Double { 5 }
}

/// API 每日花费条目（用于近 7 天小柱状图）
public struct ApiDailySpendPoint: Identifiable, Equatable, Sendable {
    public var id: String { dateKey }
    public let dateKey: String
    public let shortLabel: String
    public let amount: Double

    public init(dateKey: String, shortLabel: String, amount: Double) {
        self.dateKey = dateKey
        self.shortLabel = shortLabel
        self.amount = amount
    }
}

/// 单个 API 服务的余额 / 用量快照（本地持久化，含 30 天每日花费历史）
public struct ApiUsageSnapshot: Codable, Equatable, Sendable {
    public var balance: Double?
    public var currency: String
    /// DeepSeek 的 is_available；Wokey 无此概念，恒为 nil
    public var isAvailable: Bool?
    /// 累计已用金额（Wokey /v1/usage 的 totalUsd；DeepSeek 无此数据）
    public var totalUsed: Double?
    public var requestCount: Int64?
    public var inputTokens: Int64?
    public var outputTokens: Int64?
    /// 服务端给出的今日 / 本周 / 本月花费（Wokey /v1/key；DeepSeek 无）
    public var todayUsed: Double?
    public var weeklyUsed: Double?
    public var monthlyUsed: Double?

    public var lastUpdated: Date?
    public var lastError: String?

    /// 近 30 天按日花费（"yyyy-MM-dd" -> 当日花费金额），由余额差值推算
    public var dailySpendHistory: [String: Double] = [:]
    public var lastKnownBalance: Double?
    public var lastBalanceDateKey: String?

    public init(currency: String) {
        self.currency = currency
    }

    enum CodingKeys: String, CodingKey {
        case balance, currency, isAvailable, totalUsed
        case requestCount, inputTokens, outputTokens
        case todayUsed, weeklyUsed, monthlyUsed
        case lastUpdated, lastError
        case dailySpendHistory, lastKnownBalance, lastBalanceDateKey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        balance = try c.decodeIfPresent(Double.self, forKey: .balance)
        currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? "USD"
        isAvailable = try c.decodeIfPresent(Bool.self, forKey: .isAvailable)
        totalUsed = try c.decodeIfPresent(Double.self, forKey: .totalUsed)
        requestCount = try c.decodeIfPresent(Int64.self, forKey: .requestCount)
        inputTokens = try c.decodeIfPresent(Int64.self, forKey: .inputTokens)
        outputTokens = try c.decodeIfPresent(Int64.self, forKey: .outputTokens)
        todayUsed = try c.decodeIfPresent(Double.self, forKey: .todayUsed)
        weeklyUsed = try c.decodeIfPresent(Double.self, forKey: .weeklyUsed)
        monthlyUsed = try c.decodeIfPresent(Double.self, forKey: .monthlyUsed)
        lastUpdated = try c.decodeIfPresent(Date.self, forKey: .lastUpdated)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        dailySpendHistory = try c.decodeIfPresent([String: Double].self, forKey: .dailySpendHistory) ?? [:]
        lastKnownBalance = try c.decodeIfPresent(Double.self, forKey: .lastKnownBalance)
        lastBalanceDateKey = try c.decodeIfPresent(String.self, forKey: .lastBalanceDateKey)
    }

    /// 按币种区分低余额阈值：USD < $1.0，其他币种（如 CNY）< 5.0
    public var isLowBalance: Bool {
        guard let balance = balance else { return false }
        let threshold = currency.uppercased() == "USD" ? 1.0 : 5.0
        return balance < threshold
    }

    /// 本地推算的今日花费（无记录时 nil）
    public func todaySpend(now: Date = Date()) -> Double? {
        dailySpendHistory[DailyUsageHelper.todayKey(now)]
    }

    /// 近 N 天每日花费（从旧到新，缺失天补 0）
    public func recentDailySpend(days: Int = 7, now: Date = Date()) -> [ApiDailySpendPoint] {
        guard days > 0 else { return [] }
        let cal = Calendar.current
        return (0..<days).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let key = DailyUsageHelper.todayKey(date)
            return ApiDailySpendPoint(
                dateKey: key,
                shortLabel: DailyUsageHelper.shortDayLabel(date),
                amount: max(0, dailySpendHistory[key] ?? 0)
            )
        }
    }

    /// 应用一次成功拉取的余额，按余额差值累计当日花费并滚动保留 30 天。
    /// 逻辑：余额下降的差值记为花费；余额上涨（充值）或持平时当日花费记 0，
    /// 充值当天的实际花费会被低估，这是无用量明细接口时的固有取舍。
    /// 跨天未刷新期间的差值统一归入刷新当天（与机场流量统计口径一致）。
    public mutating func applyBalance(_ newBalance: Double, now: Date = Date()) {
        let todayKey = DailyUsageHelper.todayKey(now)
        if let prevBalance = lastKnownBalance, lastBalanceDateKey != nil {
            let delta = prevBalance - newBalance
            if delta > 0 {
                dailySpendHistory[todayKey] = max(0, (dailySpendHistory[todayKey] ?? 0) + delta)
            } else if dailySpendHistory[todayKey] == nil {
                dailySpendHistory[todayKey] = 0
            }
        } else if dailySpendHistory[todayKey] == nil {
            // 首次记录只建基线，不把历史花费算进今天
            dailySpendHistory[todayKey] = 0
        }

        let cutoffKey = DailyUsageHelper.dayKey(daysAgo: 30, from: now)
        dailySpendHistory = dailySpendHistory.filter { $0.key >= cutoffKey }

        balance = newBalance
        lastKnownBalance = newBalance
        lastBalanceDateKey = todayKey
        lastUpdated = now
        lastError = nil
    }

    /// 换 key（换账号）时清空快照与历史，避免新旧账号混算
    public mutating func resetForKeyChange() {
        let keptCurrency = currency
        self = ApiUsageSnapshot(currency: keptCurrency)
    }
}

/// API 模块本地状态：两把 key + 两份快照（与 WebDAV 配置同模式存 UserDefaults / SharedPreferences）
public struct ApiUsageState: Codable, Equatable, Sendable {
    public var wokeyApiKey: String = ""
    public var deepseekApiKey: String = ""
    public var wokey: ApiUsageSnapshot = ApiUsageSnapshot(currency: ApiProvider.wokey.currency)
    public var deepseek: ApiUsageSnapshot = ApiUsageSnapshot(currency: ApiProvider.deepseek.currency)

    public init() {}

    enum CodingKeys: String, CodingKey {
        case wokeyApiKey, deepseekApiKey, wokey, deepseek
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wokeyApiKey = try c.decodeIfPresent(String.self, forKey: .wokeyApiKey) ?? ""
        deepseekApiKey = try c.decodeIfPresent(String.self, forKey: .deepseekApiKey) ?? ""
        wokey = try c.decodeIfPresent(ApiUsageSnapshot.self, forKey: .wokey)
            ?? ApiUsageSnapshot(currency: ApiProvider.wokey.currency)
        deepseek = try c.decodeIfPresent(ApiUsageSnapshot.self, forKey: .deepseek)
            ?? ApiUsageSnapshot(currency: ApiProvider.deepseek.currency)
    }

    public var hasAnyKey: Bool {
        !wokeyApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !deepseekApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func apiKey(for provider: ApiProvider) -> String {
        switch provider {
        case .wokey: return wokeyApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .deepseek: return deepseekApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public func snapshot(for provider: ApiProvider) -> ApiUsageSnapshot {
        switch provider {
        case .wokey: return wokey
        case .deepseek: return deepseek
        }
    }

    public mutating func setSnapshot(_ snapshot: ApiUsageSnapshot, for provider: ApiProvider) {
        switch provider {
        case .wokey: wokey = snapshot
        case .deepseek: deepseek = snapshot
        }
    }

    /// 更新 key；key 变化时重置对应快照。返回是否有变化。
    @discardableResult
    public mutating func updateApiKeys(wokeyKey: String, deepseekKey: String) -> Bool {
        let newWokey = wokeyKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let newDeepseek = deepseekKey.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = false
        if newWokey != wokeyApiKey {
            wokeyApiKey = newWokey
            wokey.resetForKeyChange()
            changed = true
        }
        if newDeepseek != deepseekApiKey {
            deepseekApiKey = newDeepseek
            deepseek.resetForKeyChange()
            changed = true
        }
        return changed
    }
}

// MARK: - 接口返回解析

public struct WokeyBalanceInfo: Equatable, Sendable {
    public var availableUsd: Double
    public var reservedUsd: Double?
}

public struct WokeyUsageInfo: Equatable, Sendable {
    public var requestCount: Int64?
    public var totalUsd: Double?
    public var inputTokens: Int64?
    public var outputTokens: Int64?
}

public struct WokeyKeyUsageInfo: Equatable, Sendable {
    public var todayUsed: Double?
    public var weeklyUsed: Double?
    public var monthlyUsed: Double?
}

public struct DeepSeekBalanceInfo: Equatable, Sendable {
    public var isAvailable: Bool
    public var currency: String
    public var totalBalance: Double
    public var grantedBalance: Double?
    public var toppedUpBalance: Double?
}

public enum ApiFetchError: LocalizedError, Equatable {
    case invalidKey(String)
    case httpError(Int)
    case parseError
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidKey(let provider):
            return "\(provider) API Key 无效或已过期"
        case .httpError(let code):
            return "服务器返回错误（HTTP \(code)）"
        case .parseError:
            return "接口返回格式无法解析"
        case .networkError(let msg):
            return "网络请求失败：\(msg)"
        }
    }
}

/// Wokey / DeepSeek 余额与用量拉取器
public final class ApiUsageFetcher: @unchecked Sendable {
    public static let shared = ApiUsageFetcher()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: config)
    }

    /// 拉取 Wokey 余额（必需）+ 用量汇总 / 今日花费（尽力而为，失败不丢余额）
    public func fetchWokey(apiKey: String) async throws -> (balance: WokeyBalanceInfo, usage: WokeyUsageInfo?, keyUsage: WokeyKeyUsageInfo?) {
        let balanceData = try await get(
            urlString: "https://api.wokey.ai/v1/dashboard/balance",
            apiKey: apiKey,
            provider: .wokey
        )
        let balance = try Self.parseWokeyBalance(balanceData)

        var usage: WokeyUsageInfo? = nil
        if let data = try? await get(urlString: "https://api.wokey.ai/v1/usage", apiKey: apiKey, provider: .wokey) {
            usage = try? Self.parseWokeyUsage(data)
        }
        var keyUsage: WokeyKeyUsageInfo? = nil
        if let data = try? await get(urlString: "https://api.wokey.ai/v1/key", apiKey: apiKey, provider: .wokey) {
            keyUsage = try? Self.parseWokeyKeyUsage(data)
        }
        return (balance, usage, keyUsage)
    }

    /// 拉取 DeepSeek 官方余额（仅余额，无用量明细）
    public func fetchDeepSeek(apiKey: String) async throws -> DeepSeekBalanceInfo {
        let data = try await get(
            urlString: "https://api.deepseek.com/user/balance",
            apiKey: apiKey,
            provider: .deepseek
        )
        return try Self.parseDeepSeekBalance(data)
    }

    private func get(urlString: String, apiKey: String, provider: ApiProvider) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw ApiFetchError.networkError("接口地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SubPulse/1.6", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ApiFetchError.networkError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw ApiFetchError.networkError("无效的 HTTP 响应")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ApiFetchError.invalidKey(provider.displayName)
        }
        guard (200...299).contains(http.statusCode) else {
            throw ApiFetchError.httpError(http.statusCode)
        }
        return data
    }

    // MARK: 解析（纯函数，便于单测；数值兼容数字与字符串两种写法）

    public static func parseWokeyBalance(_ data: Data) throws -> WokeyBalanceInfo {
        let obj = try jsonObject(data)
        guard let available = doubleValue(obj["availableUsd"]) else {
            throw ApiFetchError.parseError
        }
        return WokeyBalanceInfo(availableUsd: available, reservedUsd: doubleValue(obj["reservedUsd"]))
    }

    public static func parseWokeyUsage(_ data: Data) throws -> WokeyUsageInfo {
        let obj = try jsonObject(data)
        return WokeyUsageInfo(
            requestCount: int64Value(obj["requestCount"]),
            totalUsd: doubleValue(obj["totalUsd"]) ?? doubleValue(obj["totalUsageUsd"]),
            inputTokens: int64Value(obj["inputTokens"]),
            outputTokens: int64Value(obj["outputTokens"])
        )
    }

    public static func parseWokeyKeyUsage(_ data: Data) throws -> WokeyKeyUsageInfo {
        let obj = try jsonObject(data)
        return WokeyKeyUsageInfo(
            todayUsed: doubleValue(obj["usage_daily"]),
            weeklyUsed: doubleValue(obj["usage_weekly"]),
            monthlyUsed: doubleValue(obj["usage_monthly"])
        )
    }

    public static func parseDeepSeekBalance(_ data: Data) throws -> DeepSeekBalanceInfo {
        let obj = try jsonObject(data)
        let isAvailable = (obj["is_available"] as? Bool) ?? false
        guard let infos = obj["balance_infos"] as? [[String: Any]], !infos.isEmpty else {
            throw ApiFetchError.parseError
        }
        // 优先取 CNY 条目，没有则取第一条
        let picked = infos.first(where: { ($0["currency"] as? String)?.uppercased() == "CNY" }) ?? infos[0]
        guard let total = doubleValue(picked["total_balance"]) else {
            throw ApiFetchError.parseError
        }
        return DeepSeekBalanceInfo(
            isAvailable: isAvailable,
            currency: (picked["currency"] as? String) ?? "CNY",
            totalBalance: total,
            grantedBalance: doubleValue(picked["granted_balance"]),
            toppedUpBalance: doubleValue(picked["topped_up_balance"])
        )
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let obj = raw as? [String: Any] else {
            throw ApiFetchError.parseError
        }
        return obj
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let num = value as? NSNumber { return num.doubleValue }
        if let str = value as? String { return Double(str.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let num = value as? NSNumber { return num.int64Value }
        if let str = value as? String { return Int64(str.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }
}

/// 金额 / Token 格式化
public enum MoneyFormatter {
    public static func symbol(for currency: String) -> String {
        switch currency.uppercased() {
        case "USD": return "$"
        case "CNY": return "¥"
        default: return currency.uppercased() + " "
        }
    }

    public static func format(_ amount: Double?, currency: String) -> String {
        guard let amount = amount else { return "--" }
        return "\(symbol(for: currency))\(String(format: "%.2f", amount))"
    }

    /// Token 数紧凑格式：46820065 -> 4682万，181999 -> 18.2万
    public static func formatTokens(_ tokens: Int64?) -> String {
        guard let tokens = tokens else { return "--" }
        let value = Double(tokens)
        if value >= 100_000_000 {
            return trimZero(String(format: "%.2f", value / 100_000_000)) + "亿"
        } else if value >= 10_000 {
            return trimZero(String(format: "%.1f", value / 10_000)) + "万"
        }
        return "\(tokens)"
    }

    private static func trimZero(_ text: String) -> String {
        var result = text
        while result.hasSuffix("0") { result.removeLast() }
        if result.hasSuffix(".") { result.removeLast() }
        return result
    }
}
