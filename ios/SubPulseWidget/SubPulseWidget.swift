import WidgetKit
import SwiftUI
#if canImport(AppIntents)
import AppIntents
#endif

enum SharedWidgetStore {
    static let suiteName = "group.com.subpulse.shared"
    static let itemsKey = "shared_subscriptions_json"
    static let primaryIDKey = "shared_primary_id"

    static func loadPrimary() -> SubscriptionItem? {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: itemsKey),
              let items = try? JSONDecoder().decode([SubscriptionItem].self, from: data),
              !items.isEmpty else {
            return nil
        }
        if let pidStr = defaults.string(forKey: primaryIDKey),
           let pid = UUID(uuidString: pidStr),
           let matched = items.first(where: { $0.id == pid }) {
            return matched
        }
        return items.first
    }

    static func saveItems(_ items: [SubscriptionItem], primaryID: UUID?) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: itemsKey)
        }
        if let pid = primaryID {
            defaults.set(pid.uuidString, forKey: primaryIDKey)
        }
    }

    static func refreshPrimaryInBackground() async {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: itemsKey),
              var items = try? JSONDecoder().decode([SubscriptionItem].self, from: data),
              !items.isEmpty else {
            return
        }
        let pidStr = defaults.string(forKey: primaryIDKey)
        let targetIdx = items.firstIndex(where: { $0.id.uuidString == pidStr }) ?? 0
        let target = items[targetIdx]
        do {
            let info = try await SubscriptionFetcher.shared.fetchTraffic(urlString: target.url, userAgent: target.userAgent)
            items[targetIdx].uploadBytes = info.upload
            items[targetIdx].downloadBytes = info.download
            items[targetIdx].totalBytes = info.total
            items[targetIdx].expireTimestamp = info.expire
            items[targetIdx].lastUpdated = Date()
            items[targetIdx].lastError = nil
            saveItems(items, primaryID: items[targetIdx].id)
        } catch {
            items[targetIdx].lastError = error.localizedDescription
            items[targetIdx].lastUpdated = Date()
            saveItems(items, primaryID: items[targetIdx].id)
        }
    }
}

#if canImport(AppIntents)
@available(iOS 17.0, *)
struct RefreshSubPulseIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新 SubPulse 流量"
    static var description = IntentDescription("立即拉取主机场最新剩余流量")

    func perform() async throws -> some IntentResult {
        await SharedWidgetStore.refreshPrimaryInBackground()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
#endif

struct SubPulseEntry: TimelineEntry {
    let date: Date
    let primary: SubscriptionItem?
}

struct SubPulseTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SubPulseEntry {
        SubPulseEntry(
            date: Date(),
            primary: SubscriptionItem(
                name: "主机场",
                url: "",
                uploadBytes: 10 * 1024 * 1024 * 1024,
                downloadBytes: 30 * 1024 * 1024 * 1024,
                totalBytes: 200 * 1024 * 1024 * 1024
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (SubPulseEntry) -> Void) {
        completion(SubPulseEntry(date: Date(), primary: SharedWidgetStore.loadPrimary()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SubPulseEntry>) -> Void) {
        let entry = SubPulseEntry(date: Date(), primary: SharedWidgetStore.loadPrimary())
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

struct SubPulseWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: SubPulseEntry

    var body: some View {
        content
            .modifier(WidgetContainerBackgroundModifier())
    }

    @ViewBuilder
    private var content: some View {
        if let item = entry.primary {
            let statusColor = AppTheme.color(for: item.statusLevel)
            VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
                HStack(alignment: .center, spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(item.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    refreshButton
                }

                Spacer(minLength: 0)

                Text(item.remainingBytes != nil ? ByteFormatter.format(item.remainingBytes) : "--")
                    .font(.system(size: family == .systemSmall ? 22 : 26, weight: .bold, design: .rounded))
                    .foregroundColor(statusColor)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .monospacedDigit()

                if let ratio = item.usageRatio {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.2))
                            Capsule()
                                .fill(statusColor)
                                .frame(width: max(4, geo.size.width * ratio))
                        }
                    }
                    .frame(height: 6)
                }

                HStack {
                    if family == .systemMedium {
                        Text("已用 \(ByteFormatter.format(item.usedBytes)) / \(ByteFormatter.format(item.totalBytes))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                    }
                    Text(item.expireDateText)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(family == .systemSmall ? 12 : 14)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.title2)
                    .foregroundColor(AppTheme.forestGreen)
                Text("打开 SubPulse 添加订阅")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var refreshButton: some View {
        #if canImport(AppIntents)
        if #available(iOS 17.0, *) {
            Button(intent: RefreshSubPulseIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(5)
                    .background(Color.secondary.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
        } else {
            Link(destination: URL(string: "subpulse://refresh")!) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(5)
                    .background(Color.secondary.opacity(0.14), in: Circle())
            }
        }
        #else
        Link(destination: URL(string: "subpulse://refresh")!) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(5)
                .background(Color.secondary.opacity(0.14), in: Circle())
        }
        #endif
    }
}

struct WidgetContainerBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(.fill.tertiary, for: .widget)
        } else {
            content.background(Color(UIColor.secondarySystemBackground))
        }
    }
}

@main
struct SubPulseWidget: Widget {
    let kind: String = "SubPulseWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SubPulseTimelineProvider()) { entry in
            SubPulseWidgetView(entry: entry)
        }
        .configurationDisplayName("SubPulse 流量卡片")
        .description("显示主机场剩余流量与到期时间，支持一键刷新。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
