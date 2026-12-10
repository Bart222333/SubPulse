import SwiftUI
import AppKit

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

    // 表单字段
    @Published var formName: String = ""
    @Published var formURL: String = ""
    @Published var formUA: String = "clash.meta"

    // 检查更新状态
    @Published var checkingUpdate: Bool = false
    @Published var updateStatus: String? = nil
    @Published var foundRelease: MacReleaseInfo? = nil

    func openAdd() {
        formName = ""
        formURL = ""
        formUA = "clash.meta"
        withAnimation(.snappy(duration: 0.2)) { activePanel = .add }
    }

    func openEdit(_ item: SubscriptionItem) {
        formName = item.name
        formURL = item.url
        formUA = item.userAgent
        withAnimation(.snappy(duration: 0.2)) { activePanel = .edit(item) }
    }

    func backToList() {
        withAnimation(.snappy(duration: 0.2)) { activePanel = .list }
    }
}

struct ContentView: View {
    @ObservedObject var store: SubscriptionStore
    @ObservedObject var ui = ContentUIState.shared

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
                            SubscriptionFormView(ui: ui, isEditing: false) {
                                store.addItem(name: ui.formName, url: ui.formURL, userAgent: ui.formUA)
                                ui.backToList()
                            } onCancel: {
                                ui.backToList()
                            }
                        }
                    case .edit(let item):
                        ScrollView {
                            SubscriptionFormView(ui: ui, isEditing: true) {
                                store.updateItem(id: item.id, name: ui.formName, url: ui.formURL, userAgent: ui.formUA)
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

                if let toast = store.toastMessage {
                    Text(toast)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppTheme.forestGreen.opacity(0.92), in: Capsule())
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 360, height: 420)
        .background(.ultraThinMaterial)
        .onAppear {
            store.refreshIfNeeded(minIntervalSeconds: 30)
        }
    }

    // MARK: - 顶部工具栏
    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.forestGreen)
                VStack(alignment: .leading, spacing: 1) {
                    Text("SubPulse")
                        .font(.system(size: 13, weight: .semibold))
                    if let totalRem = store.totalRemainingBytes {
                        Text("总剩余 \(ByteFormatter.format(totalRem))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("订阅流量监控")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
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
                .disabled(store.isRefreshingAll || store.items.isEmpty)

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
                .foregroundStyle(AppTheme.forestGreen)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - 订阅列表
    @ViewBuilder
    private var subscriptionListView: some View {
        if store.items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 28))
                    .foregroundStyle(AppTheme.forestGreen.opacity(0.8))
                Text("还没有添加机场订阅")
                    .font(.system(size: 13, weight: .medium))
                Text("支持标准 Clash / Sing-box / V2Ray 订阅链接，自动解析剩余流量与到期时间。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)

                Button {
                    ui.openAdd()
                } label: {
                    Label("添加第一个订阅", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.forestGreen)
                .padding(.top, 4)
            }
            .padding(.vertical, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(store.items) { item in
                        SubscriptionCardView(
                            item: item,
                            isPrimary: store.primarySubscriptionID == item.id,
                            isRefreshing: store.refreshingIDs.contains(item.id),
                            isHovering: ui.hoveredID == item.id,
                            onHoverChange: { hovering in
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    ui.hoveredID = hovering ? item.id : (ui.hoveredID == item.id ? nil : ui.hoveredID)
                                }
                            },
                            onSetPrimary: { store.setPrimary(id: item.id) },
                            onRefresh: { Task { await store.refreshItem(id: item.id) } },
                            onEdit: { ui.openEdit(item) },
                            onDelete: { store.deleteItem(id: item.id) }
                        )
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - 单个机场卡片
struct SubscriptionCardView: View {
    let item: SubscriptionItem
    let isPrimary: Bool
    let isRefreshing: Bool
    let isHovering: Bool
    let onHoverChange: (Bool) -> Void
    let onSetPrimary: () -> Void
    let onRefresh: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var statusColor: Color {
        AppTheme.color(for: item.statusLevel)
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
                        .foregroundStyle(AppTheme.forestGreen)
                        .help("当前主机场（菜单栏显示）")
                }

                Spacer()

                if isHovering {
                    HStack(spacing: 8) {
                        Button(action: onSetPrimary) {
                            Image(systemName: isPrimary ? "star.fill" : "star")
                                .font(.system(size: 11))
                                .foregroundStyle(isPrimary ? AppTheme.forestGreen : .secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("设为主机场（在菜单栏显示剩余流量）")

                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("刷新此订阅")
                        .disabled(isRefreshing)

                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .help("编辑")

                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.criticalRed)
                        }
                        .buttonStyle(.borderless)
                        .help("删除")
                    }
                    .transition(.opacity)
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

                Text("今日 \(ByteFormatter.format(item.todayUsedBytes))  ·  昨日 \(ByteFormatter.format(item.yesterdayUsedBytes))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack {
                Label(item.expireDateText, systemImage: "calendar")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if let updated = item.lastUpdated {
                    Text(relativeTime(updated))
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
        .onHover(perform: onHoverChange)
    }

    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - 添加 / 编辑表单
struct SubscriptionFormView: View {
    @ObservedObject var ui: ContentUIState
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
                Text("User-Agent（默认 clash.meta）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("clash.meta", text: $ui.formUA)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存并拉取", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.forestGreen)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("偏好设置")
                .font(.system(size: 13, weight: .semibold))

            HStack {
                Text("自动刷新频率")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $store.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.label).tag(interval)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }

            HStack {
                Text("菜单栏显示")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $store.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
            }

            if store.menuBarDisplayMode == .primaryRemaining, !store.items.isEmpty {
                HStack {
                    Text("指定主机场")
                        .font(.system(size: 12))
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
                    .frame(width: 140)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("与 Android 端同步订阅列表")
                    .font(.system(size: 12, weight: .medium))
                Text("通过 JSON 剪贴板导入导出，不包含敏感流量日志，仅同步名称与订阅链接。")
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
                    .disabled(store.items.isEmpty)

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
                                let rel = try await MacUpdateChecker.fetchLatestRelease()
                                if MacUpdateChecker.isNewer(remote: rel.version, local: MacUpdateChecker.currentVersion) {
                                    ui.foundRelease = rel
                                    ui.updateStatus = "发现新版本 v\(rel.version)"
                                } else {
                                    ui.updateStatus = "已是最新版本（v\(MacUpdateChecker.currentVersion)）"
                                }
                            } catch {
                                ui.updateStatus = "检查更新失败"
                            }
                            ui.checkingUpdate = false
                        }
                    } label: {
                        Label(ui.checkingUpdate ? "正在检查…" : "检查更新（v\(MacUpdateChecker.currentVersion)）", systemImage: "arrow.down.circle")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .disabled(ui.checkingUpdate)

                    if let rel = ui.foundRelease, let url = URL(string: rel.downloadURL) {
                        Button("下载 v\(rel.version)") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.forestGreen)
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
                    .tint(AppTheme.forestGreen)
                    .controlSize(.small)
            }
        }
        .padding(14)
    }
}
