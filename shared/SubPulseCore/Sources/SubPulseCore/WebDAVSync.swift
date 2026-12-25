import Foundation
import CryptoKit
import CommonCrypto

/// WebDAV 同步配置（仅同步订阅配置，不同步历史用量）
public struct WebDAVConfig: Codable, Equatable, Sendable {
    public var enabled: Bool = false
    public var serverURL: String = ""
    public var username: String = ""
    public var password: String = ""
    public var remotePath: String = "SubPulse/sync.json"
    public var encryptionPassphrase: String = ""
    public var autoSync: Bool = true

    public init(
        enabled: Bool = false,
        serverURL: String = "",
        username: String = "",
        password: String = "",
        remotePath: String = "SubPulse/sync.json",
        encryptionPassphrase: String = "",
        autoSync: Bool = true
    ) {
        self.enabled = enabled
        self.serverURL = serverURL
        self.username = username
        self.password = password
        self.remotePath = remotePath
        self.encryptionPassphrase = encryptionPassphrase
        self.autoSync = autoSync
    }

    public var isConfigured: Bool {
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return enabled && (base.hasPrefix("http://") || base.hasPrefix("https://"))
    }
}

public enum WebDAVError: LocalizedError, Equatable {
    case invalidConfig
    case httpError(Int)
    case missingPassphrase
    case decryptionFailed
    case invalidPayload
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfig:
            return "WebDAV 地址未配置或格式无效"
        case .httpError(let code):
            return "WebDAV 服务器返回错误（HTTP \(code)）"
        case .missingPassphrase:
            return "远端配置已加密，请填写解密密码"
        case .decryptionFailed:
            return "解密失败，请检查同步密码是否正确"
        case .invalidPayload:
            return "远端同步文件格式无效"
        case .networkError(let msg):
            return "WebDAV 网络失败：\(msg)"
        }
    }
}

/// 跨端互通的 AES-256-GCM + PBKDF2-HMAC-SHA256 加密信封（macOS / iOS / Android 通用）
public struct EncryptedSyncEnvelope: Codable, Equatable, Sendable {
    public var encrypted: Bool = true
    public var algorithm: String = "AES-256-GCM-PBKDF2-SHA256"
    public var iterations: Int = 100_000
    public var salt: String
    public var nonce: String
    public var ciphertext: String
}

public enum SyncCrypto {
    public static let defaultIterations = 100_000

    public static func encrypt(plaintext: Data, passphrase: String) throws -> Data {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes) == errSecSuccess else {
            throw WebDAVError.decryptionFailed
        }
        let salt = Data(saltBytes)
        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: defaultIterations)

        var nonceBytes = [UInt8](repeating: 0, count: 12)
        guard SecRandomCopyBytes(kSecRandomDefault, nonceBytes.count, &nonceBytes) == errSecSuccess else {
            throw WebDAVError.decryptionFailed
        }
        let nonce = try AES.GCM.Nonce(data: nonceBytes)
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
        // ciphertext + 16-byte tag（与 Android Cipher AES/GCM/NoPadding 输出格式完全一致）
        var combinedCipher = Data()
        combinedCipher.append(sealed.ciphertext)
        combinedCipher.append(sealed.tag)

        let envelope = EncryptedSyncEnvelope(
            encrypted: true,
            algorithm: "AES-256-GCM-PBKDF2-SHA256",
            iterations: defaultIterations,
            salt: salt.base64EncodedString(),
            nonce: Data(nonceBytes).base64EncodedString(),
            ciphertext: combinedCipher.base64EncodedString()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(envelope)
    }

    public static func decrypt(data: Data, passphrase: String) throws -> Data {
        guard let envelope = try? JSONDecoder().decode(EncryptedSyncEnvelope.self, from: data),
              envelope.encrypted else {
            return data
        }
        let trimmedPass = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPass.isEmpty else {
            throw WebDAVError.missingPassphrase
        }
        guard let salt = Data(base64Encoded: envelope.salt),
              let nonceData = Data(base64Encoded: envelope.nonce),
              let combined = Data(base64Encoded: envelope.ciphertext),
              combined.count > 16 else {
            throw WebDAVError.decryptionFailed
        }
        let key = try deriveKey(passphrase: trimmedPass, salt: salt, iterations: max(1000, envelope.iterations))
        let cipherBody = combined.prefix(combined.count - 16)
        let tag = combined.suffix(16)
        do {
            let nonce = try AES.GCM.Nonce(data: nonceData)
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: cipherBody, tag: tag)
            return try AES.GCM.open(box, using: key)
        } catch {
            throw WebDAVError.decryptionFailed
        }
    }

    private static func deriveKey(passphrase: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let passData = Data(passphrase.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = passData.withUnsafeBytes { passPtr in
            salt.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passPtr.baseAddress?.assumingMemoryBound(to: Int8.self),
                    passData.count,
                    saltPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derived,
                    derived.count
                )
            }
        }
        guard status == kCCSuccess else {
            throw WebDAVError.decryptionFailed
        }
        return SymmetricKey(data: derived)
    }
}

/// 轻量 WebDAV 客户端（适配群晖/威联通 NAS、坚果云等标准 WebDAV）
public final class WebDAVClient: @unchecked Sendable {
    public static let shared = WebDAVClient()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: config)
    }

    public func testConnection(config: WebDAVConfig) async throws {
        guard let baseURL = buildBaseURL(config) else {
            throw WebDAVError.invalidConfig
        }
        var request = makeRequest(url: baseURL, method: "PROPFIND", config: config)
        request.setValue("0", forHTTPHeaderField: "Depth")
        let (_, response) = try await perform(request)
        let code = response.statusCode
        // 207 Multi-Status / 200 OK / 204 No Content 均视为连接成功
        guard (200...299).contains(code) else {
            throw WebDAVError.httpError(code)
        }
    }

    public func upload(payload: SyncConfigPayload, config: WebDAVConfig) async throws {
        guard let targetURL = buildTargetURL(config) else {
            throw WebDAVError.invalidConfig
        }

        // 确保父目录存在（忽略已存在 405 / 301 等常见响应）
        if let parentURL = buildParentDirectoryURL(config) {
            let mkcol = makeRequest(url: parentURL, method: "MKCOL", config: config)
            _ = try? await perform(mkcol)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let rawJSON = try encoder.encode(payload)

        let bodyData: Data
        let pass = config.encryptionPassphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if pass.isEmpty {
            bodyData = rawJSON
        } else {
            bodyData = try SyncCrypto.encrypt(plaintext: rawJSON, passphrase: pass)
        }

        var request = makeRequest(url: targetURL, method: "PUT", config: config)
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        let (_, response) = try await perform(request)
        guard (200...299).contains(response.statusCode) else {
            throw WebDAVError.httpError(response.statusCode)
        }
    }

    public func download(config: WebDAVConfig) async throws -> SyncConfigPayload? {
        guard let targetURL = buildTargetURL(config) else {
            throw WebDAVError.invalidConfig
        }

        let request = makeRequest(url: targetURL, method: "GET", config: config)
        let (data, response) = try await perform(request)

        if response.statusCode == 404 {
            return nil
        }
        guard (200...299).contains(response.statusCode) else {
            throw WebDAVError.httpError(response.statusCode)
        }

        let plainData = try SyncCrypto.decrypt(data: data, passphrase: config.encryptionPassphrase)
        guard let payload = try? JSONDecoder().decode(SyncConfigPayload.self, from: plainData) else {
            throw WebDAVError.invalidPayload
        }
        return payload
    }

    private func buildBaseURL(_ config: WebDAVConfig) -> URL? {
        var raw = config.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.hasPrefix("http://") || raw.hasPrefix("https://") else { return nil }
        if !raw.hasSuffix("/") { raw += "/" }
        return URL(string: raw)
    }

    private func buildTargetURL(_ config: WebDAVConfig) -> URL? {
        guard let base = buildBaseURL(config) else { return nil }
        let cleanedPath = config.remotePath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let finalPath = cleanedPath.isEmpty ? "SubPulse/sync.json" : cleanedPath
        return base.appendingPathComponent(finalPath)
    }

    private func buildParentDirectoryURL(_ config: WebDAVConfig) -> URL? {
        guard let target = buildTargetURL(config) else { return nil }
        let parent = target.deletingLastPathComponent()
        if let base = buildBaseURL(config), parent.absoluteString == base.absoluteString {
            return nil
        }
        return parent
    }

    private func makeRequest(url: URL, method: String, config: WebDAVConfig) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("SubPulse-WebDAV/1.4", forHTTPHeaderField: "User-Agent")
        let user = config.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = config.password.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty || !pass.isEmpty {
            let credential = "\(user):\(pass)"
            if let data = credential.data(using: .utf8) {
                request.setValue("Basic \(data.base64EncodedString())", forHTTPHeaderField: "Authorization")
            }
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, resp) = try await session.data(for: request)
            guard let http = resp as? HTTPURLResponse else {
                throw WebDAVError.networkError("无效的 HTTP 响应")
            }
            return (data, http)
        } catch let err as WebDAVError {
            throw err
        } catch {
            throw WebDAVError.networkError(error.localizedDescription)
        }
    }
}
