import Foundation
import AppKit
import Combine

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
            UserDefaults.standard.set(primarySubscriptionID?.uuidString, forKey: "primarySubscriptionID")
        }
    }

    private var timer: Timer?
    private let storageURL: URL
    private var lastAutoRefreshDate: Date?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("SubPulse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("subscriptions.json")

        let savedInterval = UserDefaults.standard.integer(forKey: "refreshInterval")
        self.refreshInterval = RefreshInterval(rawValue: savedInterval) ?? .min30

        let savedMode = UserDefaults.standard.string(forKey: "menuBarDisplayMode") ?? MenuBarDisplayMode.primaryRemaining.rawValue
        self.menuBarDisplayMode = MenuBarDisplayMode(rawValue: savedMode) ?? .primaryRemaining

        if let savedPrimary = UserDefaults.standard.string(forKey: "primarySubscriptionID") {
            self.primarySubscriptionID = UUID(uuidString: savedPrimary)
        } else {
            self.primarySubscriptionID = nil
        }

        load()
        if primarySubscriptionID == nil, let first = items.first {
            primarySubscriptionID = first.id
        }
        restartTimer()

        if !items.isEmpty {
            Task { await refreshAll() }
        }
    }

    /// 菜单栏标题文字
    var menuBarTitle: String {
        switch menuBarDisplayMode {
        case .iconOnly:
            return ""
        case .primaryRemaining:
            let primary = items.first(where: { $0.id == primarySubscriptionID }) ?? items.first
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
    }

    /// 总体剩余流量
    var totalRemainingBytes: Int64? {
        let valid = items.compactMap { $0.remainingBytes }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +)
    }

    func addItem(name: String, url: String, userAgent: String) {
        let item = SubscriptionItem(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            url: url.trimmingCharacters(in: .whitespacesAndNewlines),
            userAgent: userAgent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "clash.meta" : userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        items.append(item)
        save()
        Task { await refreshItem(id: item.id) }
    }

    func updateItem(id: UUID, name: String, url: String, userAgent: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].userAgent = userAgent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "clash.meta" : userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
        Task { await refreshItem(id: id) }
    }

    func deleteItem(id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func refreshItem(id: UUID) async {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let target = items[idx]
        refreshingIDs.insert(id)
        defer { refreshingIDs.remove(id) }

        do {
            let info = try await SubscriptionFetcher.shared.fetchTraffic(urlString: target.url, userAgent: target.userAgent)
            if let currentIdx = items.firstIndex(where: { $0.id == id }) {
                items[currentIdx].uploadBytes = info.upload
                items[currentIdx].downloadBytes = info.download
                items[currentIdx].totalBytes = info.total
                items[currentIdx].expireTimestamp = info.expire
                items[currentIdx].lastUpdated = Date()
                items[currentIdx].lastError = nil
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
        guard !items.isEmpty, !isRefreshingAll else { return }
        if let last = lastAutoRefreshDate, Date().timeIntervalSince(last) < minIntervalSeconds {
            return
        }
        lastAutoRefreshDate = Date()
        Task { await refreshAll() }
    }

    func refreshAll() async {
        guard !items.isEmpty else { return }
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
        }
    }

    /// 导出配置 JSON 到剪贴板（可直接粘贴到 Android 端导入）
    func exportToClipboard() {
        let entries = items.map { SyncSubscriptionEntry(name: $0.name, url: $0.url, userAgent: $0.userAgent) }
        let payload = SyncConfigPayload(subscriptions: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(payload), let str = String(data: data, encoding: .utf8) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(str, forType: .string)
            showToast("已复制 \(entries.count) 条订阅配置到剪贴板")
        }
    }

    /// 从剪贴板导入 JSON 配置
    func importFromClipboard() {
        guard let str = NSPasteboard.general.string(forType: .string),
              let data = str.data(using: .utf8) else {
            showToast("剪贴板为空或不是有效文本")
            return
        }
        do {
            let payload = try JSONDecoder().decode(SyncConfigPayload.self, from: data)
            var addedCount = 0
            for entry in payload.subscriptions {
                let cleanURL = entry.url.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanURL.isEmpty else { continue }
                if !items.contains(where: { $0.url == cleanURL }) {
                    items.append(SubscriptionItem(
                        name: entry.name.isEmpty ? "未命名机场" : entry.name,
                        url: cleanURL,
                        userAgent: entry.userAgent ?? "clash.meta"
                    ))
                    addedCount += 1
                }
            }
            save()
            showToast("成功导入 \(addedCount) 条新订阅")
            if addedCount > 0 {
                Task { await refreshAll() }
            }
        } catch {
            showToast("JSON 格式不正确，无法导入")
        }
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
