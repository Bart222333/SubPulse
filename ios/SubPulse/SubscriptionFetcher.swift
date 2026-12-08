import Foundation

/// 解析后的订阅流量信息
struct ParsedTrafficInfo {
    var upload: Int64
    var download: Int64
    var total: Int64
    var expire: Int64?
}

enum FetchError: LocalizedError {
    case invalidURL
    case httpError(Int)
    case missingUserInfoHeader
    case networkError(String)

    var errorDescription: String? {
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
final class SubscriptionFetcher {
    static let shared = SubscriptionFetcher()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: config)
    }

    /// 请求订阅链接并解析 Subscription-Userinfo 响应头
    func fetchTraffic(urlString: String, userAgent: String) async throws -> ParsedTrafficInfo {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "http" || url.scheme == "https" else {
            throw FetchError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let ua = userAgent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "clash.meta" : userAgent
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")

        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request)
        } catch {
            throw FetchError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw FetchError.networkError("无效的 HTTP 响应")
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw FetchError.httpError(httpResponse.statusCode)
        }

        // 大小写不敏感查找 subscription-userinfo
        var headerValue: String?
        for (key, value) in httpResponse.allHeaderFields {
            if let keyStr = key as? String, keyStr.lowercased() == "subscription-userinfo" {
                headerValue = value as? String
                break
            }
        }

        guard let rawHeader = headerValue, let parsed = Self.parseUserInfoHeader(rawHeader) else {
            throw FetchError.missingUserInfoHeader
        }
        return parsed
    }

    /// 解析形如 `upload=123; download=456; total=789; expire=1735689600` 的字符串
    static func parseUserInfoHeader(_ header: String) -> ParsedTrafficInfo? {
        var values: [String: Int64] = [:]
        let parts = header.split(separator: ";")
        for part in parts {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let valStr = kv[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if let intVal = Int64(valStr) {
                values[key] = intVal
            } else if let doubleVal = Double(valStr) {
                values[key] = Int64(doubleVal)
            }
        }

        guard let total = values["total"] else { return nil }
        let upload = values["upload"] ?? 0
        let download = values["download"] ?? 0
        let expire = values["expire"]
        return ParsedTrafficInfo(upload: upload, download: download, total: total, expire: expire)
    }
}
