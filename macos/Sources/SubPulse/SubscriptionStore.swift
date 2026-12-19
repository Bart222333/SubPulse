import Foundation
import AppKit
import Combine
import ServiceManagement
import SubPulseCore

/// 菜单栏显示样式
enum MenuBarDisplayMode: String, CaseIterable, Identifiable {
    case iconOnly = "iconOnly"
    case primaryRemaining = "primaryRemaining"
    case lowestRemaining = "lowestRemaining"
    case highestUsage = "highestUsage"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .iconOnly: return "仅图标"
        case .primaryRemaining: return "主机场剩余流量"
        case .lowestRemaining: return "最低剩余流量"
        case .highestUsage: return "最高占用比例"
        }
    }
}

/// 刷新间隔（分钟）
enum RefreshInterval: Int, CaseIterable, Identifiable {
    case manual = 0
    case min15 = 15
    case min30 = 30
    case hour1 = 60
    case hour6 = 360

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .manual: return "仅手动"
        case .min15: return "每 15 分钟"
        case .min30: return "每 30 分钟"
        case .hour1: return "每 1 小时"
        case .hour6: return "每 6 小时"
        }
    }
}

@MainActor
final class SubscriptionStore: ObservableObject {
    static let shared = SubscriptionStore()

    @Published var items: [SubscriptionItem] = []
    @Published var refreshingIDs: Set<UUID> = []
    @Published var isRefreshingAll: Bool = false
    @Published var toastMessage: String?

    @Published var isSyncingWebDAV: Bool = false
    @Published var webDAVStatus: String?

    /// API 用量模块状态（key + 余额快照，与 WebDAV 配置同模式存 UserDefaults）
    @Published var apiState: ApiUsageState {
        didSet {
            if let data = try? JSONEncoder().encode(apiState) {
                UserDefaults.standard.set(data, forKey: "apiUsageState")
            }
        }
    }
    @Published var isRefreshingApi: Bool = false

    @Published var themePreset: ThemePreset {
        didSet {
            UserDefaults.standard.set(themePreset.rawValue, forKey: "themePreset")
        }
    }

    @Published var refreshInterval: RefreshInterval {
        didSet {
            UserDefaults.standard.set(refreshInterval.rawValue, forKey: "refreshInterval")
            restartTimer()
        }
    }

    @Published var menuBarDisplayMode: MenuBarDisplayMode {
        didSet {
            UserDefaults.standard.set(menuBarDisplayMode.rawValue, forKey: "menuBarDisplayMode")
        }
    }

    @Published var primarySubscriptionID: UUID? {
        didSet {
            if let id = primarySubscriptionID {
                UserDefaults.standard.set(id.uuidString, forKey: "primarySubscriptionID")
            } else {
                UserDefaults.standard.removeObject(forKey: "primarySubscriptionID")
            }
        }
    }

    @Published var webDAVConfig: WebDAVConfig {
        didSet {
            if let data = try? JSONEncoder().encode(webDAVConfig) {
                UserDefaults.standard.set(data, forKey: "webDAVConfig")
            }
        }
    }

    @Published var launchAtLogin: Bool = false

    private var timer: Timer?
    private let storageURL: URL
    private var lastAutoRefreshDate: Date?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("SubPulse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("subscriptions.json")

        self.themePreset = ThemePreset.fromKey(UserDefaults.standard.string(forKey: "themePreset"))

        // 修复首次安装 UserDefaults.integer 返回 0 误命中 .manual 的 Bug
        if UserDefaults.standard.object(forKey: "refreshInterval") != nil {
            let savedInterval = UserDefaults.standard.integer(forKey: "refreshInterval")
            self.refreshInterval = RefreshInterval(rawValue: savedInterval) ?? .min30
        } else {
            self.refreshInterval = .min30
        }

        let savedMode = UserDefaults.standard.string(forKey: "menuBarDisplayMode") ?? MenuBarDisplayMode.primaryRemaining.rawValue
        self.menuBarDisplayMode = MenuBarDisplayMode(rawValue: savedMode) ?? .primaryRemaining

        if let savedPrimary = UserDefaults.standard.string(forKey: "primarySubscriptionID") {
            self.primarySubscriptionID = UUID(uuidString: savedPrimary)
        } else {
            self.primarySubscriptionID = nil
        }

        if let davData = UserDefaults.standard.data(forKey: "webDAVConfig"),
           let decoded = try? JSONDecoder().decode(WebDAVConfig.self, from: davData) {
            self.webDAVConfig = decoded
        } else {
            self.webDAVConfig = WebDAVConfig()
        }

        if let apiData = UserDefaults.standard.data(forKey: "apiUsageState"),
           let decoded = try? JSONDecoder().decode(ApiUsageState.self, from: apiData) {
            self.apiState = decoded
        } else {
            self.apiState = ApiUsageState()
        }

        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)

        load()
        reconcilePrimaryID()
        restartTimer()

        if !items.isEmpty || apiState.hasAnyKey {
            Task { await refreshAll() }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast(launchAtLogin ? "已开启开机自启" : "已关闭开机自启")
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast("设置登录项失败：请先将 App 拖入应用程序目录")
        }
    }

    /// 菜单栏标题文字
    var menuBarTitle: String {
        switch menuBarDisplayMode {
        case .iconOnly:
            return ""
        case .primaryRemaining:
            let primary = items.first(where: { $0.id == primarySubscriptionID }) ?? items.first
            if let primary = primary, primary.isUnlimitedTraffic {
                return "∞"
            }
            guard let rem = primary?.remainingBytes else { return "" }
            return ByteFormatter.formatCompact(rem)
        case .lowestRemaining:
            let valid = items.compactMap { $0.remainingBytes }
            guard let minRem = valid.min() else { return "" }
            return ByteFormatter.formatCompact(minRem)
        case .highestUsage:
            let valid = items.compactMap { $0.usageRatio }
            guard let maxRatio = valid.max() else { return "" }
            return "\(Int((maxRatio * 100).rounded()))%"
        }
    }

    func setPrimary(id: UUID) {
        primarySubscriptionID = id
        menuBarDisplayMode = .primaryRemaining
        if let name = items.first(where: { $0.id == id })?.name {
            showToast("已将「\(name)」设为主机场")
        }
        triggerAutoWebDAVPush()
    }

    func addItem(name: String, url: String, userAgent: String, websiteURL: String? = nil, resetDay: Int? = nil) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanWeb = websiteURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = SubscriptionItem(
            name: cleanName.isEmpty ? "未命名机场" : cleanName,
            url: cleanURL,
            userAgent: cleanUA.isEmpty ? "clash.meta" : cleanUA,
            websiteURL: (cleanWeb?.isEmpty ?? true) ? nil : cleanWeb,
            resetDay: resetDay
        )
        items.append(item)
        reconcilePrimaryID()
        save()
        triggerAutoWebDAVPush()
        Task { await refreshItem(id: item.id) }
    }

    func updateItem(id: UUID, name: String, url: String, userAgent: String, websiteURL: String? = nil, resetDay: Int? = nil) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanWeb = websiteURL?.trimmingCharacters(in: .whitespacesAndNewlines)

        let urlChanged = items[idx].url != cleanURL
        items[idx].name = cleanName.isEmpty ? "未命名机场" : cleanName
        items[idx].url = cleanURL
        items[idx].userAgent = cleanUA.isEmpty ? "clash.meta" : cleanUA
        items[idx].websiteURL = (cleanWeb?.isEmpty ?? true) ? nil : cleanWeb
        items[idx].resetDay = resetDay
        if urlChanged {
            items[idx].resetTrafficHistoryForURLChange()
        }
        save()
        triggerAutoWebDAVPush()
        Task { await refreshItem(id: id) }
    }

    func deleteItem(id: UUID) {
        items.removeAll { $0.id == id }
        reconcilePrimaryID()
        save()
        triggerAutoWebDAVPush()
    }

    func moveItemUp(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        items.swapAt(idx, idx - 1)
        save()
        triggerAutoWebDAVPush()
    }

    func moveItemDown(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }), idx < items.count - 1 else { return }
        items.swapAt(idx, idx + 1)
        save()
        triggerAutoWebDAVPush()
    }

    func copySubscriptionURL(id: UUID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url, forType: .string)
        showToast("已复制「\(item.name)」订阅链接")
    }

    func refreshItem(id: UUID) async {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let target = items[idx]
        refreshingIDs.insert(id)
        defer { refreshingIDs.remove(id) }

        do {
            let info = try await SubscriptionFetcher.shared.fetchTraffic(urlString: target.url, userAgent: target.userAgent)
            if let currentIdx = items.firstIndex(where: { $0.id == id }) {
                items[currentIdx].applyRefreshedTraffic(info)
                save()
            }
        } catch {
            if let currentIdx = items.firstIndex(where: { $0.id == id }) {
                items[currentIdx].lastError = error.localizedDescription
                items[currentIdx].lastUpdated = Date()
                save()
            }
        }
    }

    func refreshIfNeeded(minIntervalSeconds: TimeInterval = 30) {
        guard !items.isEmpty || apiState.hasAnyKey, !isRefreshingAll else { return }
        if let last = lastAutoRefreshDate, Date().timeIntervalSince(last) < minIntervalSeconds {
            return
        }
        lastAutoRefreshDate = Date()
        Task { await refreshAll() }
    }

    func refreshAll() async {
        guard !items.isEmpty || apiState.hasAnyKey else { return }
        lastAutoRefreshDate = Date()
        isRefreshingAll = true
        defer { isRefreshingAll = false }

        let ids = items.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask {
                    await self.refreshItem(id: id)
                }
            }
            group.addTask {
                await self.refreshApiUsage()
            }
        }
    }

    // MARK: - API 用量模块（Wokey / DeepSeek）

    func updateApiKeys(wokeyKey: String, deepseekKey: String) {
        var next = apiState
        let changed = next.updateApiKeys(wokeyKey: wokeyKey, deepseekKey: deepseekKey)
        guard changed else {
            showToast("API Key 未变化")
            return
        }
        apiState = next
        showToast("已保存 API Key")
        triggerAutoWebDAVPush()
        Task { await refreshApiUsage() }
    }

    func refreshApiUsage() async {
        guard apiState.hasAnyKey, !isRefreshingApi else { return }
        isRefreshingApi = true
        defer { isRefreshingApi = false }

        for provider in ApiProvider.allCases {
            let key = apiState.apiKey(for: provider)
            guard !key.isEmpty else { continue }
            var snapshot = apiState.snapshot(for: provider)
            do {
                switch provider {
                case .wokey:
                    let result = try await ApiUsageFetcher.shared.fetchWokey(apiKey: key)
                    snapshot.currency = ApiProvider.wokey.currency
                    snapshot.totalUsed = result.usage?.totalUsd ?? snapshot.totalUsed
                    snapshot.requestCount = result.usage?.requestCount ?? snapshot.requestCount
                    snapshot.inputTokens = result.usage?.inputTokens ?? snapshot.inputTokens
                    snapshot.outputTokens = result.usage?.outputTokens ?? snapshot.outputTokens
                    snapshot.todayUsed = result.keyUsage?.todayUsed ?? snapshot.todayUsed
                    snapshot.weeklyUsed = result.keyUsage?.weeklyUsed ?? snapshot.weeklyUsed
                    snapshot.monthlyUsed = result.keyUsage?.monthlyUsed ?? snapshot.monthlyUsed
                    snapshot.applyBalance(result.balance.availableUsd)
                case .deepseek:
                    let info = try await ApiUsageFetcher.shared.fetchDeepSeek(apiKey: key)
                    snapshot.currency = info.currency
                    snapshot.isAvailable = info.isAvailable
                    snapshot.applyBalance(info.totalBalance)
                }
            } catch {
                // 刷新失败保留上次数据，仅记录错误状态
                snapshot.lastError = error.localizedDescription
                snapshot.lastUpdated = Date()
            }
            var next = apiState
            next.setSnapshot(snapshot, for: provider)
            apiState = next
        }
    }

    // MARK: - 剪贴板 JSON v2 同步

    func makeSyncPayload() -> SyncConfigPayload {
        let primaryURL = items.first(where: { $0.id == primarySubscriptionID })?.url
        let entries = items.map {
            SyncSubscriptionEntry(
                name: $0.name,
                url: $0.url,
                userAgent: $0.userAgent,
                websiteURL: $0.websiteURL,
                resetDay: $0.resetDay
            )
        }
        return SyncConfigPayload(
            version: 2,
            updatedAt: Int64(Date().timeIntervalSince1970),
            primaryUrl: primaryURL,
            subscriptions: entries,
            wokeyApiKey: apiState.wokeyApiKey.isEmpty ? nil : apiState.wokeyApiKey,
            deepseekApiKey: apiState.deepseekApiKey.isEmpty ? nil : apiState.deepseekApiKey
        )
    }

    func exportToClipboard() {
        let payload = makeSyncPayload()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(payload), let str = String(data: data, encoding: .utf8) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(str, forType: .string)
            showToast("已复制 \(payload.subscriptions.count) 条订阅配置到剪贴板")
        }
    }

    func importFromClipboard() {
        guard let str = NSPasteboard.general.string(forType: .string),
              let data = str.data(using: .utf8) else {
            showToast("剪贴板为空或不是有效文本")
            return
        }
        do {
            let payload = try JSONDecoder().decode(SyncConfigPayload.self, from: data)
            let (added, updated, apiKeysChanged) = mergePayload(payload, replaceOrder: false)
            if added == 0 && updated == 0 {
                showToast("订阅已全部存在，无需重复导入")
            } else {
                showToast("已导入 \(added) 条新订阅" + (updated > 0 ? "，更新 \(updated) 条配置" : ""))
                triggerAutoWebDAVPush()
                if added > 0 || apiKeysChanged {
                    Task { await refreshAll() }
                }
            }
        } catch {
            showToast("JSON 格式不正确，无法导入")
        }
    }

    // MARK: - WebDAV 同步

    func testWebDAV() async {
        isSyncingWebDAV = true
        webDAVStatus = "正在测试连接…"
        defer { isSyncingWebDAV = false }
        do {
            try await WebDAVClient.shared.testConnection(config: webDAVConfig)
            webDAVStatus = "连接成功"
            showToast("WebDAV 连接测试通过")
        } catch {
            webDAVStatus = error.localizedDescription
        }
    }

    func syncPushWebDAV(silent: Bool = false) async {
        guard webDAVConfig.isConfigured else {
            if !silent { webDAVStatus = "请先开启并填写 WebDAV 地址" }
            return
        }
        isSyncingWebDAV = true
        if !silent { webDAVStatus = "正在上传配置…" }
        defer { isSyncingWebDAV = false }
        do {
            try await WebDAVClient.shared.upload(payload: makeSyncPayload(), config: webDAVConfig)
            webDAVStatus = "已上传（\(DailyUsageHelper.relativeTimeString(for: Date()))）"
            if !silent { showToast("已上传配置到 WebDAV") }
        } catch {
            webDAVStatus = "上传失败：\(error.localizedDescription)"
        }
    }

    func syncPullWebDAV() async {
        guard webDAVConfig.isConfigured else {
            webDAVStatus = "请先开启并填写 WebDAV 地址"
            return
        }
        isSyncingWebDAV = true
        webDAVStatus = "正在从 WebDAV 拉取…"
        defer { isSyncingWebDAV = false }
        do {
            guard let payload = try await WebDAVClient.shared.download(config: webDAVConfig) else {
                webDAVStatus = "远端尚无配置文件，可先点击上传"
                return
            }
            let (added, updated, apiKeysChanged) = mergePayload(payload, replaceOrder: true)
            webDAVStatus = "已拉取同步（新增 \(added) / 更新 \(updated)）"
            showToast("WebDAV 配置同步完成")
            if added > 0 || updated > 0 || apiKeysChanged {
                Task { await refreshAll() }
            }
        } catch {
            webDAVStatus = "拉取失败：\(error.localizedDescription)"
        }
    }

    private func triggerAutoWebDAVPush() {
        guard webDAVConfig.isConfigured && webDAVConfig.autoSync else { return }
        Task { await syncPushWebDAV(silent: true) }
    }

    @discardableResult
    private func mergePayload(_ payload: SyncConfigPayload, replaceOrder: Bool) -> (added: Int, updated: Int, apiKeysChanged: Bool) {
        var added = 0
        var updated = 0
        var byURL = Dictionary(uniqueKeysWithValues: items.map { ($0.url, $0) })
        var orderedURLs: [String] = []

        for entry in payload.subscriptions {
            let cleanURL = entry.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanURL.isEmpty else { continue }
            orderedURLs.append(cleanURL)
            let cleanName = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = cleanName.isEmpty ? "未命名机场" : cleanName
            let finalUA = (entry.userAgent?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) ? "clash.meta" : entry.userAgent!.trimmingCharacters(in: .whitespacesAndNewlines)

            if var existing = byURL[cleanURL] {
                var changed = false
                if existing.name != finalName { existing.name = finalName; changed = true }
                if existing.userAgent != finalUA { existing.userAgent = finalUA; changed = true }
                if let web = entry.websiteURL, !web.isEmpty, existing.websiteURL != web { existing.websiteURL = web; changed = true }
                if let rd = entry.resetDay, existing.resetDay != rd { existing.resetDay = rd; changed = true }
                byURL[cleanURL] = existing
                if changed { updated += 1 }
            } else {
                byURL[cleanURL] = SubscriptionItem(
                    name: finalName,
                    url: cleanURL,
                    userAgent: finalUA,
                    websiteURL: entry.websiteURL,
                    resetDay: entry.resetDay
                )
                added += 1
            }
        }

        if replaceOrder {
            var newList: [SubscriptionItem] = []
            var seen = Set<String>()
            for u in orderedURLs where !seen.contains(u) {
                if let item = byURL[u] {
                    newList.append(item)
                    seen.insert(u)
                }
            }
            for item in items where !seen.contains(item.url) {
                if let latest = byURL[item.url] {
                    newList.append(latest)
                }
            }
            items = newList
        } else {
            // 保留现有顺序，末尾追加新增项
            var newList = items.compactMap { byURL[$0.url] }
            let existingSet = Set(items.map(\.url))
            for u in orderedURLs where !existingSet.contains(u) {
                if let item = byURL[u] {
                    newList.append(item)
                }
            }
            items = newList
        }

        if let pUrl = payload.primaryUrl,
           let matched = items.first(where: { $0.url == pUrl }) {
            primarySubscriptionID = matched.id
        } else {
            reconcilePrimaryID()
        }

        // 同步 API key（远端为空时不覆盖本地已有 key）
        var apiKeysChanged = false
        let remoteWokey = payload.wokeyApiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let remoteDeepseek = payload.deepseekApiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !remoteWokey.isEmpty || !remoteDeepseek.isEmpty {
            var next = apiState
            apiKeysChanged = next.updateApiKeys(
                wokeyKey: remoteWokey.isEmpty ? apiState.wokeyApiKey : remoteWokey,
                deepseekKey: remoteDeepseek.isEmpty ? apiState.deepseekApiKey : remoteDeepseek
            )
            if apiKeysChanged {
                apiState = next
                updated += 1
            }
        }

        save()
        return (added, updated, apiKeysChanged)
    }

    private func reconcilePrimaryID() {
        if let pid = primarySubscriptionID, items.contains(where: { $0.id == pid }) {
            return
        }
        primarySubscriptionID = items.first?.id
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = nil
        guard refreshInterval.rawValue > 0 else { return }
        let seconds = TimeInterval(refreshInterval.rawValue * 60)
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshAll()
            }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([SubscriptionItem].self, from: data) else {
            return
        }
        self.items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
