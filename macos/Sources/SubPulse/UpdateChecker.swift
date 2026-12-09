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
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SubPulse-macOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "MacUpdateChecker", code: 0, userInfo: [NSLocalizedDescriptionKey: "检查更新失败"])
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let tag = (json["tag_name"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let body = (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var dlURL = json["html_url"] as? String ?? "https://github.com/\(repo)/releases"

        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                let name = (asset["name"] as? String ?? "").lowercased()
                if name.contains("macos") && name.hasSuffix(".zip") {
                    if let urlStr = asset["browser_download_url"] as? String {
                        dlURL = urlStr
                        break
                    }
                }
            }
        }
        return MacReleaseInfo(version: tag, notes: body, downloadURL: dlURL)
    }
}
