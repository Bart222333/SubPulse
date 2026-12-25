import SwiftUI
import SubPulseCore

struct ContentView: View {
    @ObservedObject var store: SubscriptionStore
    @Environment(\.openURL) private var openURL
    @State private var showingAddSheet = false
    @State private var editingItem: SubscriptionItem?
    @State private var showingSyncSheet = false
    @State private var expandedID: UUID?
    @State private var expandedApiProvider: ApiProvider?
    @State private var pendingDeleteItem: SubscriptionItem?

    private var accentColor: Color { store.themePreset.color }

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                Group {
                    if store.items.isEmpty && !store.apiState.hasAnyKey {
                        emptyStateView
                    } else {
                        List {
                            if let primary = store.primaryItem {
                                Section {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("主机场 · \(primary.name)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                            if primary.isUnlimitedTraffic {
                                                Text("不限流量")
                                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                                    .foregroundColor(accentColor)
                                            } else {
                                                Text(primary.remainingBytes != nil ? "剩 \(ByteFormatter.format(primary.remainingBytes))" : "等待获取流量")
                                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                                    .foregroundColor(accentColor)
                                                    .monospacedDigit()
                                            }
                                        }
                                        Spacer()
                                        Text("\(store.items.count) 个订阅")
                                            .font(.caption)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(accentColor.opacity(0.12))
                                            .foregroundColor(accentColor)
                                            .clipShape(Capsule())
                                    }
                                    .padding(.vertical, 4)
                                }
                            }

                            Section {
                                ForEach(store.items) { item in
                                    SubscriptionCardRow(
                                        item: item,
                                        accentColor: accentColor,
                                        isPrimary: store.primaryItem?.id == item.id,
                                        isRefreshing: store.refreshingIDs.contains(item.id),
                                        isExpanded: expandedID == item.id,
                                        onSetPrimary: {
                                            store.setPrimary(id: item.id)
                                            store.showToast("已将「\(item.name)」设为主机场")
                                        },
                                        onRefresh: { Task { await store.refreshItem(id: item.id) } },
                                        onCopyURL: { store.copySubscriptionURL(id: item.id) },
                                        onOpenWebsite: {
                                            if let web = item.websiteURL, let url = URL(string: web) {
                                                openURL(url)
                                            }
                                        }
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            expandedID = (expandedID == item.id) ? nil : item.id
                                        }
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            pendingDeleteItem = item
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                        Button {
                                            editingItem = item
                                        } label: {
                                            Label("编辑", systemImage: "pencil")
                                        }
                                        .tint(accentColor)
                                    }
                                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                        Button {
                                            store.copySubscriptionURL(id: item.id)
                                        } label: {
                                            Label("复制", systemImage: "link")
                                        }
                                        .tint(accentColor)
                                    }
                                }
                                .onMove { source, destination in
                                    store.moveItems(from: source, to: destination)
                                }
                            }

                            Section(header: Text("API 用量")) {
                                ForEach(ApiProvider.allCases) { provider in
                                    ApiCardRow(
                                        provider: provider,
                                        snapshot: store.apiState.snapshot(for: provider),
                                        hasKey: !store.apiState.apiKey(for: provider).isEmpty,
                                        isRefreshing: store.isRefreshingApi,
                                        accentColor: accentColor,
                                        isExpanded: expandedApiProvider == provider,
                                        onOpenSettings: { showingSyncSheet = true },
                                        onRefresh: { Task { await store.refreshApiUsage() } }
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            expandedApiProvider = (expandedApiProvider == provider) ? nil : provider
                                        }
                                    }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .refreshable {
                            await store.refreshAll()
                        }
                    }
                }

                if let toast = store.toastMessage {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(accentColor.opacity(0.95), in: Capsule())
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("SubPulse")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showingSyncSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if store.items.count > 1 {
                        EditButton()
                    }
                    if !store.items.isEmpty || store.apiState.hasAnyKey {
                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(store.isRefreshingAll)
                    }
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .alert("确认删除订阅", isPresented: Binding(
                get: { pendingDeleteItem != nil },
                set: { if !$0 { pendingDeleteItem = nil } }
            )) {
                Button("取消", role: .cancel) { pendingDeleteItem = nil }
                Button("删除", role: .destructive) {
                    if let target = pendingDeleteItem {
                        store.deleteItem(id: target.id)
                        pendingDeleteItem = nil
                    }
                }
            } message: {
                Text("删除后将移除「\(pendingDeleteItem?.name ?? "")」及其本地统计记录，是否继续？")
            }
            .sheet(isPresented: $showingAddSheet) {
                SubscriptionEditorSheet(title: "添加订阅") { name, url, ua, web, resetDay in
                    store.addItem(name: name, url: url, userAgent: ua, websiteURL: web, resetDay: resetDay)
                }
            }
            .sheet(item: $editingItem) { item in
                SubscriptionEditorSheet(
                    title: "编辑订阅",
                    initialName: item.name,
                    initialURL: item.url,
                    initialUA: item.userAgent,
                    initialWebsiteURL: item.websiteURL ?? "",
                    initialResetDay: item.resetDay
                ) { name, url, ua, web, resetDay in
                    store.updateItem(id: item.id, name: name, url: url, userAgent: ua, websiteURL: web, resetDay: resetDay)
                }
            }
            .sheet(isPresented: $showingSyncSheet) {
                SyncSheetView(store: store)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 46))
                .foregroundColor(accentColor)
            Text("还没有添加机场订阅")
                .font(.headline)
            Text("支持标准 Clash / Sing-box / V2Ray 订阅链接，支持 WebDAV 与剪贴板跨端同步。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            HStack(spacing: 12) {
                Button {
                    showingAddSheet = true
                } label: {
                    Label("添加订阅", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(accentColor)

                Button {
                    store.importFromClipboard()
                } label: {
                    Label("剪贴板导入", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)

            Button {
                showingSyncSheet = true
            } label: {
                Label("填写 Wokey / DeepSeek API Key", systemImage: "key")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SubscriptionCardRow: View {
    let item: SubscriptionItem
    let accentColor: Color
    let isPrimary: Bool
    let isRefreshing: Bool
    let isExpanded: Bool
    let onSetPrimary: () -> Void
    let onRefresh: () -> Void
    let onCopyURL: () -> Void
    let onOpenWebsite: () -> Void

    private var statusColor: Color {
        AppTheme.color(for: item.statusLevel, primary: accentColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: onSetPrimary) {
                    Image(systemName: isPrimary ? "star.fill" : "star")
                        .font(.system(size: 14))
                        .foregroundColor(isPrimary ? accentColor : .secondary.opacity(0.5))
                }
                .buttonStyle(.plain)
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if let web = item.websiteURL, !web.isEmpty {
                    Button(action: onOpenWebsite) {
                        Image(systemName: "safari")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: onCopyURL) {
                    Image(systemName: "link")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                if isRefreshing {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if let error = item.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(AppTheme.criticalRed)
                    .lineLimit(2)
            } else if item.isUnlimitedTraffic {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("不限流量")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(statusColor)
                        Spacer()
                        Text("已用 \(ByteFormatter.format(item.usedBytes))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    dailyLine
                }
            } else if let ratio = item.usageRatio {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.18))
                            Capsule()
                                .fill(statusColor)
                                .frame(width: max(4, geo.size.width * ratio))
                        }
                    }
                    .frame(height: 6)

                    HStack {
                        Text("剩余 \(ByteFormatter.format(item.remainingBytes))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(statusColor)
                            .monospacedDigit()
                        Spacer()
                        Text("\(ByteFormatter.format(item.usedBytes)) / \(ByteFormatter.format(item.totalBytes))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }

                    dailyLine
                }
            } else {
                Text("正在等待获取流量数据…")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if isExpanded {
                miniTrendSection
            }

            HStack {
                Label(item.expireDateText, systemImage: "calendar")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if let updated = item.lastUpdated {
                    Text(DailyUsageHelper.relativeTimeString(for: updated))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var dailyLine: some View {
        HStack {
            Text("今日 \(ByteFormatter.format(item.todayUsedBytes))  ·  昨日 \(ByteFormatter.format(item.yesterdayUsedBytesAccurate))")
                .font(.caption2)
                .foregroundColor(.secondary)
                .monospacedDigit()
            Spacer()
            if let resetDays = item.daysUntilReset() {
                Text(resetDays == 0 ? "今日重置" : "距重置 \(resetDays) 天")
                    .font(.caption2)
                    .foregroundColor(accentColor)
            }
        }
    }

    private var miniTrendSection: some View {
        let points = item.recentDailyUsage(days: 7)
        let maxVal = max(1, points.map(\.bytes).max() ?? 1)
        let avg = item.averageDailyBytes(days: 7)
        let estDays = item.estimatedRemainingDays()

        return VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                Text("近 7 天用量")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                Spacer()
                if let avg = avg {
                    Text("日均 \(ByteFormatter.format(avg))" + (estDays.map { " · 约可用 \($0) 天" } ?? ""))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(points) { pt in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(pt.bytes > 0 ? accentColor.opacity(0.85) : Color.secondary.opacity(0.15))
                            .frame(height: max(3, CGFloat(Double(pt.bytes) / Double(maxVal)) * 34))
                        Text(pt.shortLabel)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 48, alignment: .bottom)
        }
        .padding(.top, 2)
    }
}

struct SubscriptionEditorSheet: View {
    let title: String
    @State private var name: String
    @State private var url: String
    @State private var userAgent: String
    @State private var websiteURL: String
    @State private var resetDayText: String
    let onSave: (String, String, String, String?, Int?) -> Void

    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        initialName: String = "",
        initialURL: String = "",
        initialUA: String = "clash.meta",
        initialWebsiteURL: String = "",
        initialResetDay: Int? = nil,
        onSave: @escaping (String, String, String, String?, Int?) -> Void
    ) {
        self.title = title
        _name = State(initialValue: initialName)
        _url = State(initialValue: initialURL)
        _userAgent = State(initialValue: initialUA)
        _websiteURL = State(initialValue: initialWebsiteURL)
        _resetDayText = State(initialValue: initialResetDay.map(String.init) ?? "")
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("基本信息")) {
                    TextField("机场名称（如：主机场）", text: $name)
                    TextField("订阅链接（https://...）", text: $url)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section(header: Text("请求头 User-Agent")) {
                    TextField("clash.meta", text: $userAgent)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(UserAgentPreset.allCases) { preset in
                                Button(preset.rawValue) {
                                    userAgent = preset.rawValue
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                Section(header: Text("扩展信息（可选）")) {
                    TextField("官网 / 续费链接（支持自动识别）", text: $websiteURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("每月流量重置日（1-31，留空不设置）", text: $resetDayText)
                        .keyboardType(.numberPad)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let parsedDay = Int(resetDayText.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { (1...31).contains($0) ? $0 : nil }
                        onSave(name, url, userAgent, websiteURL, parsedDay)
                        dismiss()
                    }
                    .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct SyncSheetView: View {
    @ObservedObject var store: SubscriptionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var checkingUpdate = false
    @State private var updateMessage: String?
    @State private var foundRelease: ReleaseInfo?
    @State private var formWokeyKey: String = ""
    @State private var formDeepseekKey: String = ""

    private var accentColor: Color { store.themePreset.color }

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("主题配色")) {
                    HStack(spacing: 14) {
                        ForEach(ThemePreset.allCases) { preset in
                            Button {
                                store.themePreset = preset
                            } label: {
                                VStack(spacing: 4) {
                                    ZStack {
                                        Circle()
                                            .fill(preset.color)
                                            .frame(width: 28, height: 28)
                                        if store.themePreset == preset {
                                            Image(systemName: "checkmark")
                                                .font(.caption.bold())
                                                .foregroundColor(.white)
                                        }
                                    }
                                    Text(preset.label)
                                        .font(.caption2)
                                        .foregroundColor(store.themePreset == preset ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }

                Section(
                    header: Text("API 用量（Wokey / DeepSeek）"),
                    footer: Text("填写后主界面显示余额与用量；Key 随 WebDAV / 剪贴板同步到其他设备。")
                ) {
                    SecureField("Wokey API Key", text: $formWokeyKey)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField("DeepSeek API Key", text: $formDeepseekKey)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button {
                        store.updateApiKeys(wokeyKey: formWokeyKey, deepseekKey: formDeepseekKey)
                    } label: {
                        Label("保存 API Key", systemImage: "key")
                    }
                }

                Section(
                    header: Text("WebDAV 云端 / NAS 同步"),
                    footer: store.webDAVStatus.map { Text($0) }
                ) {
                    Toggle("启用 WebDAV 同步", isOn: $store.webDAVConfig.enabled)
                    if store.webDAVConfig.enabled {
                        TextField("WebDAV 地址（https://...）", text: $store.webDAVConfig.serverURL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("用户名", text: $store.webDAVConfig.username)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField("密码", text: $store.webDAVConfig.password)
                        DisclosureGroup("高级选项（远端路径 / 加密）") {
                            TextField("远端路径（SubPulse/sync.json）", text: $store.webDAVConfig.remotePath)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                            SecureField("加密密码（可选）", text: $store.webDAVConfig.encryptionPassphrase)
                            Text("留空则明文同步；填写后使用 AES-256-GCM 加密，三端需填相同密码。")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Toggle("修改配置时自动上传", isOn: $store.webDAVConfig.autoSync)

                        HStack {
                            Button("测试") {
                                Task { await store.testWebDAV() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(store.isSyncingWebDAV)

                            Button("上传") {
                                Task { await store.syncPushWebDAV() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(store.isSyncingWebDAV)

                            Button("拉取同步") {
                                Task { await store.syncPullWebDAV() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(accentColor)
                            .disabled(store.isSyncingWebDAV)
                        }
                    }
                }

                Section(
                    header: Text("剪贴板跨端同步"),
                    footer: Text("与 macOS / Android 端 SubPulse 100% 互通（JSON v2，含主机场、排序、重置日与官网）。")
                ) {
                    Button {
                        store.exportToClipboard()
                        dismiss()
                    } label: {
                        Label("导出订阅到剪贴板", systemImage: "doc.on.doc")
                    }
                    .disabled(store.items.isEmpty && !store.apiState.hasAnyKey)

                    Button {
                        store.importFromClipboard()
                        dismiss()
                    } label: {
                        Label("从剪贴板导入订阅", systemImage: "arrow.down.doc")
                    }
                }

                Section(
                    header: Text("应用更新"),
                    footer: updateMessage.map { Text($0) }
                ) {
                    Button {
                        checkingUpdate = true
                        updateMessage = nil
                        Task {
                            do {
                                let rel = try await UpdateChecker.fetchLatestRelease(
                                    assetName: "SubPulse-iOS.ipa",
                                    userAgent: "Mozilla/5.0 SubPulse-iOS"
                                )
                                if UpdateChecker.isNewer(remote: rel.version, local: UpdateChecker.currentVersion) {
                                    foundRelease = rel
                                    updateMessage = "发现新版本 v\(rel.version)"
                                } else {
                                    updateMessage = "当前已是最新版本（v\(UpdateChecker.currentVersion)）"
                                }
                            } catch {
                                updateMessage = error.localizedDescription
                            }
                            checkingUpdate = false
                        }
                    } label: {
                        HStack {
                            Label(checkingUpdate ? "正在检查更新…" : "检查更新", systemImage: "arrow.down.circle")
                            Spacer()
                            Text("v\(UpdateChecker.currentVersion)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .disabled(checkingUpdate)

                    if let rel = foundRelease {
                        if let encoded = rel.downloadURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                           let tsURL = URL(string: "apple-magnifier://install?url=\(encoded)") {
                            Button {
                                openURL(tsURL)
                            } label: {
                                Label("用 TrollStore 一键安装 v\(rel.version)", systemImage: "sparkles")
                                    .foregroundColor(accentColor)
                            }
                        }
                        if let dl = URL(string: rel.downloadURL) {
                            Button {
                                openURL(dl)
                            } label: {
                                Label("在浏览器下载 IPA", systemImage: "safari")
                            }
                        }
                    }
                }
            }
            .navigationTitle("设置与同步")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                formWokeyKey = store.apiState.wokeyApiKey
                formDeepseekKey = store.apiState.deepseekApiKey
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
