import Foundation
import SwiftUI
import UIKit
import WidgetKit

@MainActor
final class SubscriptionStore: ObservableObject {
    static let shared = SubscriptionStore()

    @Published var items: [SubscriptionItem] = []
    @Published var primaryID: UUID?
    @Published var refreshingIDs: Set<UUID> = []
    @Published var isRefreshingAll: Bool = false
    @Published var toastMessage: String?

    private let storageURL: URL
    private let sharedSuiteName = "group.com.subpulse.shared"
    private var lastAutoRefreshDate: Date?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("SubPulse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("subscriptions.json")
        if let savedPrimary = UserDefaults.standard.string(forKey: "primarySubscriptionID") {
            self.primaryID = UUID(uuidString: savedPrimary)
        }
        load()
        if primaryID == nil || !items.contains(where: { $0.id == primaryID }) {
            primaryID = items.first?.id
        }
        syncToWidget()
    }

    var primaryItem: SubscriptionItem? {
        items.first(where: { $0.id == primaryID }) ?? items.first
    }

    func setPrimary(id: UUID) {
        primaryID = id
        UserDefaults.standard.set(id.uuidString, forKey: "primarySubscriptionID")
        syncToWidget()
    }

    func addItem(name: String, url: String, userAgent: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = SubscriptionItem(
            name: cleanName.isEmpty ? "未命名机场" : cleanName,
            url: cleanURL,
            userAgent: cleanUA.isEmpty ? "clash.meta" : cleanUA
        )
        items.append(item)
        save()
        Task { await refreshItem(id: item.id) }
    }

    func updateItem(id: UUID, name: String, url: String, userAgent: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].name = cleanName.isEmpty ? "未命名机场" : cleanName
        items[idx].url = cleanURL
        items[idx].userAgent = cleanUA.isEmpty ? "clash.meta" : cleanUA
        save()
        Task { await refreshItem(id: id) }
    }

    func deleteItem(id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func refreshItem(id: UUID) async {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let url = items[idx].url
        let ua = items[idx].userAgent
        refreshingIDs.insert(id)
        defer { refreshingIDs.remove(id) }

        do {
            let info = try await SubscriptionFetcher.shared.fetchTraffic(urlString: url, userAgent: ua)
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

    /// 导出配置 JSON 到剪贴板（与 macOS / Android 通用）
    func exportToClipboard() {
        let entries = items.map { SyncSubscriptionEntry(name: $0.name, url: $0.url, userAgent: $0.userAgent) }
        let payload = SyncConfigPayload(subscriptions: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload), let str = String(data: data, encoding: .utf8) {
            UIPasteboard.general.string = str
            showToast("已复制 \(entries.count) 条订阅配置到剪贴板")
        }
    }

    /// 从剪贴板导入 JSON 配置
    func importFromClipboard() {
        guard let str = UIPasteboard.general.string,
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
                        name: entry.name,
                        url: cleanURL,
                        userAgent: entry.userAgent ?? "clash.meta"
                    ))
                    addedCount += 1
                }
            }
            save()
            if addedCount > 0 {
                showToast("成功导入 \(addedCount) 条新订阅")
                Task { await refreshAll() }
            } else {
                showToast("订阅已全部存在，无需重复导入")
            }
        } catch {
            showToast("剪贴板内容不是有效的 SubPulse JSON")
        }
    }

    func showToast(_ message: String) {
        withAnimation { toastMessage = message }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toastMessage == message {
                withAnimation { toastMessage = nil }
            }
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(items) {
            try? data.write(to: storageURL, options: .atomic)
        }
        if primaryID == nil || !items.contains(where: { $0.id == primaryID }) {
            primaryID = items.first?.id
            if let pid = primaryID {
                UserDefaults.standard.set(pid.uuidString, forKey: "primarySubscriptionID")
            }
        }
        syncToWidget()
    }

    private func syncToWidget() {
        if let defaults = UserDefaults(suiteName: sharedSuiteName) {
            if let data = try? JSONEncoder().encode(items) {
                defaults.set(data, forKey: "shared_subscriptions_json")
            }
            if let pid = primaryID ?? items.first?.id {
                defaults.set(pid.uuidString, forKey: "shared_primary_id")
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([SubscriptionItem].self, from: data) else {
            return
        }
        items = decoded
    }
}
