import SwiftUI

struct ContentView: View {
    @ObservedObject var store: SubscriptionStore
    @State private var showingAddSheet = false
    @State private var editingItem: SubscriptionItem?
    @State private var showingSyncSheet = false

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                Group {
                    if store.items.isEmpty {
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
                                            Text(primary.remainingBytes != nil ? "剩 \(ByteFormatter.format(primary.remainingBytes))" : "等待获取流量")
                                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                                .foregroundColor(AppTheme.forestGreen)
                                                .monospacedDigit()
                                        }
                                        Spacer()
                                        Text("\(store.items.count) 个订阅")
                                            .font(.caption)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(AppTheme.forestGreen.opacity(0.12))
                                            .foregroundColor(AppTheme.forestGreen)
                                            .clipShape(Capsule())
                                    }
                                    .padding(.vertical, 4)
                                }
                            }

                            Section {
                                ForEach(store.items) { item in
                                    SubscriptionCardRow(
                                        item: item,
                                        isPrimary: store.primaryItem?.id == item.id,
                                        isRefreshing: store.refreshingIDs.contains(item.id),
                                        onSetPrimary: {
                                            store.setPrimary(id: item.id)
                                            store.showToast("已将「\(item.name)」设为主机场")
                                        },
                                        onRefresh: { Task { await store.refreshItem(id: item.id) } }
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        editingItem = item
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            store.deleteItem(id: item.id)
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                        Button {
                                            editingItem = item
                                        } label: {
                                            Label("编辑", systemImage: "pencil")
                                        }
                                        .tint(AppTheme.forestGreen)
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
                        .background(AppTheme.forestGreen.opacity(0.95), in: Capsule())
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
                        Image(systemName: "arrow.triangle.2.circlepath.doc.on.clipboard")
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !store.items.isEmpty {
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
            .sheet(isPresented: $showingAddSheet) {
                SubscriptionEditorSheet(title: "添加订阅") { name, url, ua in
                    store.addItem(name: name, url: url, userAgent: ua)
                }
            }
            .sheet(item: $editingItem) { item in
                SubscriptionEditorSheet(
                    title: "编辑订阅",
                    initialName: item.name,
                    initialURL: item.url,
                    initialUA: item.userAgent
                ) { name, url, ua in
                    store.updateItem(id: item.id, name: name, url: url, userAgent: ua)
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
                .foregroundColor(AppTheme.forestGreen)
            Text("还没有添加机场订阅")
                .font(.headline)
            Text("支持标准 Clash / Sing-box / V2Ray 订阅链接，也支持直接从 macOS / Android 剪贴板导入。")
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
                .tint(AppTheme.forestGreen)

                Button {
                    store.importFromClipboard()
                } label: {
                    Label("剪贴板导入", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SubscriptionCardRow: View {
    let item: SubscriptionItem
    let isPrimary: Bool
    let isRefreshing: Bool
    let onSetPrimary: () -> Void
    let onRefresh: () -> Void

    private var statusColor: Color {
        AppTheme.color(for: item.statusLevel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: onSetPrimary) {
                    Image(systemName: isPrimary ? "star.fill" : "star")
                        .font(.system(size: 14))
                        .foregroundColor(isPrimary ? AppTheme.forestGreen : .secondary.opacity(0.5))
                }
                .buttonStyle(.plain)
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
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

                    Text("今日 \(ByteFormatter.format(item.todayUsedBytes))  ·  昨日 \(ByteFormatter.format(item.yesterdayUsedBytes))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
            } else {
                Text("正在等待获取流量数据…")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Label(item.expireDateText, systemImage: "calendar")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if let updated = item.lastUpdated {
                    Text(updated, style: .time)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct SubscriptionEditorSheet: View {
    let title: String
    @State private var name: String
    @State private var url: String
    @State private var userAgent: String
    let onSave: (String, String, String) -> Void

    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        initialName: String = "",
        initialURL: String = "",
        initialUA: String = "clash.meta",
        onSave: @escaping (String, String, String) -> Void
    ) {
        self.title = title
        _name = State(initialValue: initialName)
        _url = State(initialValue: initialURL)
        _userAgent = State(initialValue: initialUA)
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
                        onSave(name, url, userAgent)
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

    var body: some View {
        NavigationView {
            List {
                Section(
                    header: Text("跨端同步"),
                    footer: Text("与 macOS / Android 端 SubPulse 100% 互通，仅同步名称、订阅链接与 User-Agent。")
                ) {
                    Button {
                        store.exportToClipboard()
                        dismiss()
                    } label: {
                        Label("导出订阅到剪贴板", systemImage: "doc.on.doc")
                    }
                    .disabled(store.items.isEmpty)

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
                                let rel = try await UpdateChecker.fetchLatestRelease()
                                if UpdateChecker.isNewer(remote: rel.version, local: UpdateChecker.currentVersion) {
                                    foundRelease = rel
                                    updateMessage = "发现新版本 v\(rel.version)：\(rel.notes)"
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
                        if let ipaURL = rel.ipaDownloadURL, let tsURL = UpdateChecker.trollStoreInstallURL(for: ipaURL) {
                            Button {
                                openURL(tsURL)
                            } label: {
                                Label("用 TrollStore 一键安装 v\(rel.version)", systemImage: "sparkles")
                                    .foregroundColor(AppTheme.forestGreen)
                            }
                        }
                        if let dl = URL(string: rel.ipaDownloadURL ?? rel.htmlURL) {
                            Button {
                                openURL(dl)
                            } label: {
                                Label("在浏览器下载 IPA", systemImage: "safari")
                            }
                        }
                    }
                }
            }
            .navigationTitle("同步与配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
