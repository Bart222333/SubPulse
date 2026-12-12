import Foundation

/// 常用机场订阅 User-Agent 预设
public enum UserAgentPreset: String, CaseIterable, Identifiable, Sendable {
    case clashMeta = "clash.meta"
    case clash = "Clash/1.18.0"
    case shadowrocket = "Shadowrocket/2120"
    case v2rayN = "v2rayN/6.40"
    case stash = "Stash/2.5.0"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clashMeta: return "clash.meta（默认）"
        case .clash: return "Clash/1.18.0"
        case .shadowrocket: return "Shadowrocket"
        case .v2rayN: return "v2rayN"
        case .stash: return "Stash"
        }
    }
}

/// 解析后的订阅流量信息
public struct ParsedTrafficInfo: Equatable, Sendable {
    public var upload: Int64
    public var download: Int64
    /// nil 或 0 表示不限流量套餐
    public var total: Int64?
    /// 归一化后的 Unix 秒级时间戳
    public var expire: Int64?
    /// 从 profile-web-page-url 提取的官网链接
    public var webPageURL: String?

    public init(upload: Int64, download: Int64, total: Int64?, expire: Int64?, webPageURL: String? = nil) {
        self.upload = upload
        self.download = download
        self.total = total
        self.expire = expire
        self.webPageURL = webPageURL
    }
}

public enum FetchError: LocalizedError, Equatable {
    case invalidURL
    case httpError(Int)
    case missingUserInfoHeader
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "订阅链接格式无效"
        case .httpError(let code):
            return "服务器返回错误（HTTP \(code)）"
        case .missingUserInfoHeader:
            return "未返回流量响应头（Subscription-Userinfo）"
        case .networkError(let msg):
            return "网络请求失败：\(msg)"
        }
    }
}

/// 机场订阅流量拉取与解析器
public final class SubscriptionFetcher: @unchecked Sendable {
    public static let shared = SubscriptionFetcher()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: config)
    }

    /// 请求订阅链接并解析 Subscription-Userinfo 响应头
    /// 策略：优先 HEAD 节省带宽；若未返回流量头再降级 GET（仅读响应头不下载大正文）；
    /// 若仍无流量头且开启 autoFallbackUA，自动尝试常用 UA 预设。
    public func fetchTraffic(
        urlString: String,
        userAgent: String,
        autoFallbackUA: Bool = true
    ) async throws -> ParsedTrafficInfo {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "http" || url.scheme == "https" else {
            throw FetchError.invalidURL
        }

        let primaryUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? UserAgentPreset.clashMeta.rawValue
            : userAgent.trimmingCharacters(in: .whitespacesAndNewlines)

        var candidateUAs = [primaryUA]
        if autoFallbackUA {
            let fallbacks = [
                UserAgentPreset.clashMeta.rawValue,
                UserAgentPreset.shadowrocket.rawValue,
                UserAgentPreset.clash.rawValue
            ]
            for fb in fallbacks where !candidateUAs.contains(where: { $0.caseInsensitiveCompare(fb) == .orderedSame }) {
                candidateUAs.append(fb)
            }
        }

        var lastError: FetchError = .missingUserInfoHeader

        for ua in candidateUAs {
            do {
                if let parsed = try await tryFetchSingleUA(url: url, userAgent: ua) {
                    return parsed
                }
                lastError = .missingUserInfoHeader
            } catch let err as FetchError {
                lastError = err
                // 网络中断或明确 401/404 等直接结束，不盲目重放其他 UA
                if case .networkError = err {
                    throw err
                }
                if case .httpError(let code) = err, code == 401 || code == 404 || code >= 500 {
                    throw err
                }
            } catch {
                throw FetchError.networkError(error.localizedDescription)
            }
        }

        throw lastError
    }

    private func tryFetchSingleUA(url: URL, userAgent: String) async throws -> ParsedTrafficInfo? {
        // 1. 先尝试轻量 HEAD 请求（不下载订阅节点正文）
        if let headResponse = try? await performHeadersOnlyRequest(url: url, method: "HEAD", userAgent: userAgent),
           (200...299).contains(headResponse.statusCode),
           let parsed = Self.parseFromHTTPResponse(headResponse) {
            return parsed
        }

        // 2. 降级 GET（使用 URLSession.bytes 仅等待响应头返回即停止，避免拉取数 MB YAML 正文）
        let getResponse = try await performHeadersOnlyRequest(url: url, method: "GET", userAgent: userAgent)
        guard (200...299).contains(getResponse.statusCode) else {
            throw FetchError.httpError(getResponse.statusCode)
        }
        return Self.parseFromHTTPResponse(getResponse)
    }

    private func performHeadersOnlyRequest(url: URL, method: String, userAgent: String) async throws -> HTTPURLResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")

        let response: URLResponse
        do {
            if method == "HEAD" {
                (_, response) = try await session.data(for: request)
            } else {
                let (bytes, resp) = try await session.bytes(for: request)
                response = resp
                // 拿到响应头后立刻取消底层数据流，避免浪费流量下载完整订阅正文
                bytes.task.cancel()
            }
        } catch {
            throw FetchError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw FetchError.networkError("无效的 HTTP 响应")
        }
        return httpResponse
    }

    private static func parseFromHTTPResponse(_ httpResponse: HTTPURLResponse) -> ParsedTrafficInfo? {
        var userInfoRaw: String?
        var webPageRaw: String?

        for (key, value) in httpResponse.allHeaderFields {
            guard let keyStr = key as? String, let valStr = value as? String else { continue }
            let lower = keyStr.lowercased()
            if lower == "subscription-userinfo" {
                userInfoRaw = valStr
            } else if lower == "profile-web-page-url" {
                webPageRaw = valStr.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        guard let raw = userInfoRaw, var parsed = parseUserInfoHeader(raw) else {
            return nil
        }

        if let web = webPageRaw,
           let parsedURL = URL(string: web),
           parsedURL.scheme == "http" || parsedURL.scheme == "https" {
            parsed.webPageURL = web
        }
        return parsed
    }

    /// 解析 `Subscription-Userinfo` 响应头
    /// 兼容 `;` / `,` / 空白分隔、大小写键名、浮点数值、13 位毫秒级时间戳以及无 total / total=0 不限流套餐
    public static func parseUserInfoHeader(_ header: String) -> ParsedTrafficInfo? {
        var values: [String: Int64] = [:]
        let separators = CharacterSet(charactersIn: ";,\n\r")
        let segments = header.components(separatedBy: separators)

        for seg in segments {
            // 某些机场用空格分隔多个 key=value
            let tokens = seg.contains("=") ? seg.split(whereSeparator: { $0.isWhitespace }) : []
            for token in tokens {
                let kv = token.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                let key = kv[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let valStr = kv[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if let intVal = Int64(valStr) {
                    values[key] = intVal
                } else if let doubleVal = Double(valStr), doubleVal.isFinite {
                    values[key] = Int64(doubleVal)
                }
            }
        }

        // 至少包含 total / upload / download / expire 之一才认为是有效流量头
        let hasAnyKnownKey = values["total"] != nil
            || values["upload"] != nil
            || values["download"] != nil
            || values["expire"] != nil
        guard hasAnyKnownKey else { return nil }

        let upload = max(0, values["upload"] ?? 0)
        let download = max(0, values["download"] ?? 0)
        let total = values["total"].map { max(0, $0) }
        let expire = values["expire"].map { rawExp -> Int64 in
            // 13 位毫秒级时间戳自动归一化为 10 位秒级时间戳
            if rawExp > 10_000_000_000 {
                return rawExp / 1000
            }
            return rawExp
        }

        return ParsedTrafficInfo(upload: upload, download: download, total: total, expire: expire)
    }
}
