import Foundation
import AppKit

struct MacReleaseInfo {
    let version: String
    let notes: String
    let downloadURL: String
}

enum MacUpdateChecker {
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

    static func fetchLatestRelease() async throws -> MacReleaseInfo {
        guard let url = URL(string: "https://github.com/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.setValue("Mozilla/5.0 SubPulse-macOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let finalURL = response.url?.absoluteString,
              let range = finalURL.range(of: "/releases/tag/") else {
            throw NSError(domain: "MacUpdateChecker", code: 404, userInfo: [NSLocalizedDescriptionKey: "暂无已发布的版本"])
        }
        let rawTag = String(finalURL[range.upperBound...]).components(separatedBy: "?").first ?? ""
        let version = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let dlURL = "https://github.com/\(repo)/releases/download/\(rawTag)/SubPulse-macOS.zip"
        return MacReleaseInfo(version: version, notes: "", downloadURL: dlURL)
    }
}
