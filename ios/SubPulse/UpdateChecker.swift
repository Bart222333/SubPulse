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
        guard let url = URL(string: "https://github.com/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.setValue("Mozilla/5.0 SubPulse-iOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let finalURL = response.url?.absoluteString,
              let range = finalURL.range(of: "/releases/tag/") else {
            throw NSError(domain: "UpdateChecker", code: 404, userInfo: [NSLocalizedDescriptionKey: "暂无已发布的版本"])
        }

        let rawTag = String(finalURL[range.upperBound...]).components(separatedBy: "?").first ?? ""
        let version = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let ipaURL = "https://github.com/\(repo)/releases/download/\(rawTag)/SubPulse.ipa"
        let htmlURL = "https://github.com/\(repo)/releases/tag/\(rawTag)"

        return ReleaseInfo(
            version: version,
            notes: "发现新版本 \(rawTag)，可通过 TrollStore 一键安装或浏览器下载。",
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
