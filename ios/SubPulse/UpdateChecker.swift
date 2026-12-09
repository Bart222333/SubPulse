import Foundation

struct ReleaseInfo: Identifiable {
    var id: String { version }
    let version: String
    let notes: String
    let ipaDownloadURL: String?
    let htmlURL: String
}

enum UpdateChecker {
    static let repo = "Bart222333/SubPulse"

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static func isNewer(remote: String, local: String) -> Bool {
        let r = remote.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0) ?? 0 }
        let l = local.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    static func fetchLatestRelease() async throws -> ReleaseInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SubPulse-iOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 404 {
            throw NSError(domain: "UpdateChecker", code: 404, userInfo: [NSLocalizedDescriptionKey: "暂无已发布的版本"])
        }
        guard (200...299).contains(http.statusCode) else {
            throw NSError(domain: "UpdateChecker", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "检查更新失败（HTTP \(http.statusCode)）"])
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let tag = (json["tag_name"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let body = (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let htmlURL = json["html_url"] as? String ?? "https://github.com/\(repo)/releases"

        var ipaURL: String?
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                let name = asset["name"] as? String ?? ""
                if name.lowercased().hasSuffix(".ipa") {
                    ipaURL = asset["browser_download_url"] as? String
                    break
                }
            }
        }
        return ReleaseInfo(
            version: tag,
            notes: body.isEmpty ? "常规优化与修复" : body,
            ipaDownloadURL: ipaURL,
            htmlURL: htmlURL
        )
    }

    static func trollStoreInstallURL(for ipaURL: String) -> URL? {
        guard let encoded = ipaURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        return URL(string: "apple-magnifier://install?url=\(encoded)")
    }
}
