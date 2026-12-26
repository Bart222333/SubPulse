import SwiftUI
import AppKit
import SubPulseCore

enum ActivePanel {
    case list
    case add
    case edit(SubscriptionItem)
    case settings
}

@MainActor
final class ContentUIState: ObservableObject {
    static let shared = ContentUIState()
    @Published var activePanel: ActivePanel = .list
    @Published var hoveredID: UUID? = nil
    @Published var expandedID: UUID? = nil
    @Published var pendingDeleteItem: SubscriptionItem? = nil

    // 表单字段
    @Published var formName: String = ""
    @Published var formURL: String = ""
    @Published var formUA: String = "clash.meta"
    @Published var formWebsiteURL: String = ""
    @Published var formResetDayText: String = ""

    // API 用量模块
    @Published var formWokeyKey: String = ""
    @Published var formDeepseekKey: String = ""
    @Published var expandedApiProvider: ApiProvider? = nil

    // 检查更新状态
    @Published var checkingUpdate: Bool = false
    @Published var updateStatus: String? = nil
    @Published var foundRelease: ReleaseInfo? = nil

    func openAdd() {
        formName = ""
        formURL = ""
        formUA = "clash.meta"
        formWebsiteURL = ""
        formResetDayText = ""
        withAnimation(.snappy(duration: 0.2)) { activePanel = .add }
    }

    func openEdit(_ item: SubscriptionItem) {
        formName = item.name
        formURL = item.url
        formUA = item.userAgent
        formWebsiteURL = item.websiteURL ?? ""
        formResetDayText = item.resetDay.map(String.init) ?? ""
        withAnimation(.snappy(duration: 0.2)) { activePanel = .edit(item) }
    }

    func parsedResetDay() -> Int? {
        guard let v = Int(formResetDayText.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...31).contains(v) else { return nil }
        return v
    }

    func backToList() {
        withAnimation(.snappy(duration: 0.2)) { activePanel = .list }
    }
}

struct ContentView: View {
    @ObservedObject var store: SubscriptionStore
    @ObservedObject var ui = ContentUIState.shared

    private var accentColor: Color { store.themePreset.color }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            ZStack(alignment: .bottom) {
                Group {
                    switch ui.activePanel {
                    case .list:
                        subscriptionListView
                    case .add:
                        ScrollView {
                            SubscriptionFormView(ui: ui, accentColor: accentColor, isEditing: false) {
                                store.addItem(
                                    name: ui.formName,
                                    url: ui.formURL,
                                    userAgent: ui.formUA,
                                    websiteURL: ui.formWebsiteURL,
                                    resetDay: ui.parsedResetDay()
                                )
                                ui.backToList()
                            } onCancel: {
                                ui.backToList()
                            }
                        }
                    case .edit(let item):
                        ScrollView {
                            SubscriptionFormView(ui: ui, accentColor: accentColor, isEditing: true) {
                                store.updateItem(
                                    id: item.id,
                                    name: ui.formName,
                                    url: ui.formURL,
                                    userAgent: ui.formUA,
                                    websiteURL: ui.formWebsiteURL,
                                    resetDay: ui.parsedResetDay()
                                )
                                ui.backToList()
                            } onCancel: {
                                ui.backToList()
                            }
                        }
                    case .settings:
                        ScrollView {
                            SettingsView(store: store) {
                                ui.backToList()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if let target = ui.pendingDeleteItem {
                    deleteConfirmBanner(for: target)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let toast = store.toastMessage {
                    Text(toast)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(accentColor.opacity(0.92), in: Capsule())
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 420, height: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            store.refreshIfNeeded(minIntervalSeconds: 30)
        }
    }

    private func deleteConfirmBanner(for target: SubscriptionItem) -> some View {
        HStack(spacing: 8) {
            Text("确认删除「\(target.name)」？")
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
            Spacer()
            Button("取消") {
                withAnimation(.easeInOut(duration: 0.15)) { ui.pendingDeleteItem = nil }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("删除") {
                store.deleteItem(id: target.id)
                withAnimation(.easeInOut(duration: 0.15)) { ui.pendingDeleteItem = nil }
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.criticalRed)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(AppTheme.criticalRed.opacity(0.35), lineWidth: 0.8)
        )
        .shadow(radius: 4, y: 2)
    }

    // MARK: - 顶部工具栏
    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accentColor)
                Text("SubPulse")
                    .font(.system(size: 14, weight: .semibold))
            }

            Spacer()

            if case .list = ui.activePanel {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .medium))
                        .rotationEffect(.degrees(store.isRefreshingAll ? 360 : 0))
                        .animation(
                            store.isRefreshingAll
                                ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                                : .default,
                            value: store.isRefreshingAll
                        )
                }
                .buttonStyle(.borderless)
                .help("刷新全部订阅")
                .disabled(store.isRefreshingAll || (store.items.isEmpty && !store.apiState.hasAnyKey))

                Button {
                    ui.openAdd()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help("添加订阅")

                Button {
                    withAnimation(.snappy(duration: 0.2)) { ui.activePanel = .settings }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help("设置与同步")
            } else {
                Button("返回") {
                    ui.backToList()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))
                .foregroundStyle(accentColor)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - 订阅列表 + API 用量区块
    private var subscriptionListView: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if store.items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 24))
                            .foregroundStyle(accentColor.opacity(0.8))
                        Text("还没有添加机场订阅")
                            .font(.system(size: 13, weight: .medium))
                        Button {
                            ui.openAdd()
                        } label: {
                            Label("添加第一个订阅", systemImage: "plus")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accentColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                } else {
                    ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                        SubscriptionCardView(
                            item: item,
                            accentColor: accentColor,
                            isPrimary: store.primarySubscriptionID == item.id,
                            isRefreshing: store.refreshingIDs.contains(item.id),
                            isHovering: ui.hoveredID == item.id,
                            isExpanded: ui.expandedID == item.id,
                            canMoveUp: index > 0,
                            canMoveDown: index < store.items.count - 1,
                            onHoverChange: { hovering in
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    ui.hoveredID = hovering ? item.id : (ui.hoveredID == item.id ? nil : ui.hoveredID)
                                }
                            },
                            onToggleExpand: {
                                withAnimation(.snappy(duration: 0.2)) {
                                    ui.expandedID = (ui.expandedID == item.id) ? nil : item.id
                                }
                            },
                            onSetPrimary: { store.setPrimary(id: item.id) },
                            onMoveUp: { store.moveItemUp(id: item.id) },
                            onMoveDown: { store.moveItemDown(id: item.id) },
                            onCopyURL: { store.copySubscriptionURL(id: item.id) },
                            onOpenWebsite: {
                                if let web = item.websiteURL, let url = URL(string: web) {
                                    NSWorkspace.shared.open(url)
                                }
                            },
                            onRefresh: { Task { await store.refreshItem(id: item.id) } },
                            onEdit: { ui.openEdit(item) },
                            onRequestDelete: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    ui.pendingDeleteItem = item
                                }
                            }
                        )
                    }
                }

                // API 用量区块
                HStack {
                    Text("API 用量")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.top, 4)

                ForEach(ApiProvider.allCases) { provider in
                    ApiCardView(
                        provider: provider,
                        snapshot: store.apiState.snapshot(for: provider),
                        hasKey: !store.apiState.apiKey(for: provider).isEmpty,
                        isRefreshing: store.isRefreshingApi,
                        accentColor: accentColor,
                        isExpanded: ui.expandedApiProvider == provider,
                        onToggleExpand: {
                            withAnimation(.snappy(duration: 0.2)) {
                                ui.expandedApiProvider = (ui.expandedApiProvider == provider) ? nil : provider
                            }
                        },
                        onOpenSettings: {
                            withAnimation(.snappy(duration: 0.2)) { ui.activePanel = .settings }
                        },
                        onRefresh: { Task { await store.refreshApiUsage() } }
                    )
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 单个机场卡片
struct SubscriptionCardView: View {
    let item: SubscriptionItem
    let accentColor: Color
    let isPrimary: Bool
    let isRefreshing: Bool
    let isHovering: Bool
    let isExpanded: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onHoverChange: (Bool) -> Void
    let onToggleExpand: () -> Void
    let onSetPrimary: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onCopyURL: () -> Void
    let onOpenWebsite: () -> Void
    let onRefresh: () -> Void
    let onEdit: () -> Void
    let onRequestDelete: () -> Void

    private var statusColor: Color {
        AppTheme.color(for: item.statusLevel, primary: accentColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)

                Text(item.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                if isPrimary {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(accentColor)
                        .help("当前主机场（菜单栏显示）")
                }

                Spacer()

                if isHovering {
                    HStack(spacing: 7) {
                        Button(action: onSetPrimary) {
                            Image(systemName: isPrimary ? "star.fill" : "star")
                                .font(.system(size: 10.5))
                                .foregroundStyle(isPrimary ? accentColor : .secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("设为主机场")

                        if canMoveUp {
                            Button(action: onMoveUp) {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.borderless)
                            .help("上移")
                        }

                        if canMoveDown {
                            Button(action: onMoveDown) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.borderless)
                            .help("下移")
                        }

                        Button(action: onCopyURL) {
                            Image(systemName: "link")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.borderless)
                        .help("复制订阅链接")

                        if let web = item.websiteURL, !web.isEmpty {
                            Button(action: onOpenWebsite) {
                                Image(systemName: "safari")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.borderless)
                            .help("打开机场官网")
                        }

                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.borderless)
                        .help("刷新此订阅")
                        .disabled(isRefreshing)

                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.borderless)
                        .help("编辑")

                        Button(action: onRequestDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5))
                                .foregroundStyle(AppTheme.criticalRed)
                        }
                        .buttonStyle(.borderless)
                        .help("删除")
                    }
                    .transition(.opacity)
                } else if item.isUnlimitedTraffic {
                    Text("不限流")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(statusColor)
                } else if let ratio = item.usageRatio {
                    Text("\(Int((ratio * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .monospacedDigit()
                } else if isRefreshing {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            if !item.isUnlimitedTraffic {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(statusColor)
                            .frame(width: max(4, geo.size.width * CGFloat(item.usageRatio ?? 0)))
                            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: item.usageRatio)
                    }
                }
                .frame(height: 6)
            }

            if let err = item.lastError {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.warningAmber)
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } else {
                HStack {
                    if item.isUnlimitedTraffic {
                        Text("已用 \(ByteFormatter.format(item.usedBytes))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        Text("不限流量")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(statusColor)
                    } else {
                        Text("已用 \(ByteFormatter.format(item.usedBytes)) / \(ByteFormatter.format(item.totalBytes))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        Text("剩 \(ByteFormatter.format(item.remainingBytes))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                    }
                }

                HStack {
                    Text("今日 \(ByteFormatter.format(item.todayUsedBytes))  ·  昨日 \(ByteFormatter.format(item.yesterdayUsedBytesAccurate))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    if let resetDays = item.daysUntilReset() {
                        Text(resetDays == 0 ? "今日重置" : "距重置 \(resetDays) 天")
                            .font(.system(size: 10))
                            .foregroundStyle(accentColor)
                    }
                }
            }

            if isExpanded {
                miniTrendSection
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack {
                Label(item.expireDateText, systemImage: "calendar")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if let updated = item.lastUpdated {
                    Text(DailyUsageHelper.relativeTimeString(for: updated))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.065 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggleExpand)
        .onHover(perform: onHoverChange)
    }

    private var miniTrendSection: some View {
        let points = item.recentDailyUsage(days: 7)
        let maxVal = max(1, points.map(\.bytes).max() ?? 1)
        let avg = item.averageDailyBytes(days: 7)
        let estDays = item.estimatedRemainingDays()

        return VStack(alignment: .leading, spacing: 6) {
            Divider().opacity(0.5)
            HStack {
                Text("近 7 天用量")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if let avg = avg {
                    Text("日均 \(ByteFormatter.format(avg))" + (estDays.map { " · 约可用 \($0) 天" } ?? ""))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(points) { pt in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(pt.bytes > 0 ? accentColor.opacity(0.85) : Color.primary.opacity(0.1))
                            .frame(height: max(3, CGFloat(Double(pt.bytes) / Double(maxVal)) * 32))
                        Text(pt.shortLabel)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(pt.dateKey)：\(ByteFormatter.format(pt.bytes))")
                }
            }
            .frame(height: 46, alignment: .bottom)
        }
        .padding(.top, 2)
    }
}

// MARK: - 添加 / 编辑表单
struct SubscriptionFormView: View {
    @ObservedObject var ui: ContentUIState
    let accentColor: Color
    let isEditing: Bool
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isEditing ? "编辑订阅" : "添加订阅")
                .font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 4) {
                Text("机场名称")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("例如：主力机场", text: $ui.formName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("订阅链接（URL）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("https://...", text: $ui.formURL)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("User-Agent（默认 clash.meta）")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("预设") {
                        ForEach(UserAgentPreset.allCases) { preset in
                            Button(preset.displayName) {
                                ui.formUA = preset.rawValue
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .font(.system(size: 11))
                    .fixedSize()
                }
                TextField("clash.meta", text: $ui.formUA)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("官网 / 续费链接（可选，支持自动识别）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("https://...", text: $ui.formWebsiteURL)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("每月流量重置日（可选，1-31）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("留空表示不设置", text: $ui.formResetDayText)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存并拉取", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .tint(accentColor)
                    .disabled(ui.formName.trimmingCharacters(in: .whitespaces).isEmpty || ui.formURL.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(14)
    }
}

// MARK: - 设置与跨端同步
struct SettingsView: View {
    @ObservedObject var store: SubscriptionStore
    @ObservedObject var ui = ContentUIState.shared
    let onDone: () -> Void

    private var accentColor: Color { store.themePreset.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("偏好设置")
                .font(.system(size: 14.5, weight: .semibold))

            // 5 套低饱和度主题色
            VStack(alignment: .leading, spacing: 8) {
                Text("主题配色")
                    .font(.system(size: 13, weight: .medium))
                HStack(spacing: 14) {
                    ForEach(ThemePreset.allCases) { preset in
                        Button {
                            store.themePreset = preset
                        } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    Circle()
                                        .fill(preset.color)
                                        .frame(width: 24, height: 24)
                                    if store.themePreset == preset {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                Text(preset.label)
                                    .font(.system(size: 11, weight: store.themePreset == preset ? .medium : .regular))
                                    .foregroundStyle(store.themePreset == preset ? .primary : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("自动刷新频率")
                        .font(.system(size: 13))
                    Spacer()
                    Picker("", selection: $store.refreshInterval) {
                        ForEach(RefreshInterval.allCases) { interval in
                            Text(interval.label).tag(interval)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.regular)
                    .frame(width: 152)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8)
                    )
                }

                HStack {
                    Text("菜单栏显示")
                        .font(.system(size: 13))
                    Spacer()
                    Picker("", selection: $store.menuBarDisplayMode) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.regular)
                    .frame(width: 152)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8)
                    )
                }

                if store.menuBarDisplayMode == .primaryRemaining, !store.items.isEmpty {
                    HStack {
                        Text("指定主机场")
                            .font(.system(size: 13))
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.primarySubscriptionID ?? store.items.first?.id ?? UUID() },
                            set: { store.primarySubscriptionID = $0 }
                        )) {
                            ForEach(store.items) { item in
                                Text(item.name).tag(item.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.regular)
                        .frame(width: 152)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8)
                        )
                    }
                }

                Toggle("开机自动启动", isOn: Binding(
                    get: { store.launchAtLogin },
                    set: { store.setLaunchAtLogin($0) }
                ))
                .font(.system(size: 13))
                .tint(accentColor)
                .padding(.top, 2)
            }

            Divider()

            // API 用量模块 key
            VStack(alignment: .leading, spacing: 10) {
                Text("API 用量（Wokey / DeepSeek）")
                    .font(.system(size: 13, weight: .semibold))
                SecureField("Wokey API Key", text: $ui.formWokeyKey)
                    .textFieldStyle(.roundedBorder)
                SecureField("DeepSeek API Key", text: $ui.formDeepseekKey)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 10) {
                    Button("保存 API Key") {
                        store.updateApiKeys(wokeyKey: ui.formWokeyKey, deepseekKey: ui.formDeepseekKey)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accentColor)
                    .controlSize(.regular)
                    Text("Key 随 WebDAV / 剪贴板同步到其他设备")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .onAppear {
                ui.formWokeyKey = store.apiState.wokeyApiKey
                ui.formDeepseekKey = store.apiState.deepseekApiKey
            }

            Divider()

            // WebDAV 云端/NAS 同步
            VStack(alignment: .leading, spacing: 10) {
                Toggle("WebDAV 订阅配置同步", isOn: $store.webDAVConfig.enabled)
                    .font(.system(size: 13, weight: .semibold))
                    .tint(accentColor)

                if store.webDAVConfig.enabled {
                    TextField("WebDAV 地址（如 https://nas:5006/dav）", text: $store.webDAVConfig.serverURL)
                        .textFieldStyle(.roundedBorder)
                    HStack(spacing: 8) {
                        TextField("用户名", text: $store.webDAVConfig.username)
                            .textFieldStyle(.roundedBorder)
                        SecureField("密码", text: $store.webDAVConfig.password)
                            .textFieldStyle(.roundedBorder)
                    }
                    DisclosureGroup("高级选项（远端路径 / 加密）") {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("远端路径（默认 SubPulse/sync.json）", text: $store.webDAVConfig.remotePath)
                                .textFieldStyle(.roundedBorder)
                            SecureField("加密密码（可选）", text: $store.webDAVConfig.encryptionPassphrase)
                                .textFieldStyle(.roundedBorder)
                            Text("留空则明文同步；填写后使用 AES-256-GCM 加密，三端需填相同密码。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 6)
                    }
                    .font(.system(size: 12.5))

                    Toggle("修改配置时自动上传", isOn: $store.webDAVConfig.autoSync)
                        .font(.system(size: 12.5))
                        .tint(accentColor)

                    HStack(spacing: 6) {
                        Button("测试") {
                            Task { await store.testWebDAV() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.isSyncingWebDAV)

                        Button("上传配置") {
                            Task { await store.syncPushWebDAV() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.isSyncingWebDAV)

                        Button("拉取同步") {
                            Task { await store.syncPullWebDAV() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accentColor)
                        .controlSize(.small)
                        .disabled(store.isSyncingWebDAV)
                    }

                    if let status = store.webDAVStatus {
                        Text(status)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("剪贴板跨端同步（macOS / iOS / Android）")
                    .font(.system(size: 12, weight: .medium))
                Text("导出 JSON v2（含主机场、排序、重置日与官网），向后兼容旧版。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button {
                        store.exportToClipboard()
                    } label: {
                        Label("导出到剪贴板", systemImage: "doc.on.doc")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.items.isEmpty && !store.apiState.hasAnyKey)

                    Button {
                        store.importFromClipboard()
                    } label: {
                        Label("从剪贴板导入", systemImage: "arrow.down.doc")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button {
                        ui.checkingUpdate = true
                        ui.updateStatus = nil
                        Task {
                            do {
                                let rel = try await UpdateChecker.fetchLatestRelease(
                                    assetName: "SubPulse-macOS.zip",
                                    userAgent: "Mozilla/5.0 SubPulse-macOS"
                                )
                                if UpdateChecker.isNewer(remote: rel.version, local: UpdateChecker.currentVersion) {
                                    ui.foundRelease = rel
                                    ui.updateStatus = "发现新版本 v\(rel.version)"
                                } else {
                                    ui.updateStatus = "已是最新版本（v\(UpdateChecker.currentVersion)）"
                                }
                            } catch {
                                ui.updateStatus = "检查更新失败"
                            }
                            ui.checkingUpdate = false
                        }
                    } label: {
                        Label(ui.checkingUpdate ? "正在检查…" : "检查更新（v\(UpdateChecker.currentVersion)）", systemImage: "arrow.down.circle")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .disabled(ui.checkingUpdate)

                    if let rel = ui.foundRelease, let url = URL(string: rel.downloadURL) {
                        Button("下载 v\(rel.version)") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accentColor)
                        .controlSize(.small)
                    }
                }
                if let status = ui.updateStatus {
                    Text(status)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                Button("退出 SubPulse") {
                    NSApplication.shared.terminate(nil)
                }
                .foregroundStyle(AppTheme.criticalRed)
                .buttonStyle(.borderless)
                .font(.system(size: 12))

                Spacer()

                Button("完成", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .tint(accentColor)
                    .controlSize(.small)
            }
        }
        .padding(14)
    }
}
