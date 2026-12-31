import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum SettingsGroup: String, CaseIterable, Identifiable {
    case personalization = "个性化"
    case recording = "记账与规划"
    case privacy = "隐私与安全"
    case storage = "数据管理"

    var id: String { rawValue }
    var items: [SettingsItem] {
        switch self {
        case .personalization: return [.theme, .wallpaper, .layout]
        case .recording: return [.categories, .templates, .plan, .shortcuts, .watch, .excludeAdjustments]
        case .privacy: return [.lock, .hide]
        case .storage: return [.encrypted, .snapshots, .trash, .files, .lan, .health]
        }
    }
    func visible(query: String, watchAvailable: Bool) -> [SettingsItem] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter {
            ($0 != .watch || watchAvailable) &&
            (text.isEmpty || rawValue.localizedCaseInsensitiveContains(text) || $0.matches(text))
        }
    }
}

enum SettingsItem: String, CaseIterable, Identifiable {
    case theme = "主题与外观"
    case wallpaper = "自定义壁纸"
    case layout = "自定义总览"
    case categories = "收支分类与预算"
    case templates = "模板与周期账单"
    case plan = "发薪、预算与通知"
    case shortcuts = "快捷指令与桌面入口"
    case watch = "手表待入账"
    case excludeAdjustments = "统计时排除平账"
    case lock = "应用锁"
    case hide = "隐藏金额"
    case encrypted = "加密备份与恢复"
    case snapshots = "本地备份"
    case trash = "流水回收站"
    case files = "导入与导出"
    case lan = "电脑同步"
    case health = "账本存储与维护"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .theme: return "circle.lefthalf.filled"
        case .wallpaper: return "photo.on.rectangle"
        case .layout: return "square.grid.2x2"
        case .categories: return "tag"
        case .templates: return "calendar.badge.clock"
        case .plan: return "bell"
        case .shortcuts: return "bolt"
        case .watch: return "applewatch"
        case .excludeAdjustments: return "equal.circle"
        case .lock: return "lock"
        case .hide: return "eye.slash"
        case .encrypted: return "lock.icloud"
        case .snapshots: return "clock.arrow.circlepath"
        case .trash: return "trash"
        case .files: return "arrow.up.arrow.down"
        case .lan: return "laptopcomputer.and.iphone"
        case .health: return "internaldrive"
        }
    }
    private var aliases: String {
        switch self {
        case .theme: return "Liquid Glass 液态玻璃 颜色 浅色 深色 暗色 黑色 白色 跟随系统 " +
            AppThemeStyle.customStyles.map(\.title).joined(separator: " ")
        case .wallpaper: return "背景 照片 相册 图片 磨砂 柔化 模糊 透明度 遮罩"
        case .layout: return "首页 卡片 板块 排列 顺序 显示 " +
            HomeModuleID.defaultOrder.map(\.title).joined(separator: " ")
        case .categories: return "支出 收入 图标 类别"
        case .templates: return "固定账单 常用 循环"
        case .plan: return "工资 绩效 提醒 预留 周期 滚存"
        case .shortcuts: return "URL 小组件 Siri 快捷方式"
        case .watch: return "Apple Watch"
        case .excludeAdjustments: return "对账 平帐 报表"
        case .lock: return "面容 Face ID Touch ID 指纹 密码 解锁"
        case .hide: return "隐私眼 显示金额"
        case .encrypted: return "iCloud 云盘 密钥 ledger3"
        case .snapshots: return "时光机 历史 快照 恢复"
        case .trash: return "已删除 撤销 恢复"
        case .files: return "文件 Excel JSON XLSX 报表"
        case .lan: return "Wi-Fi WiFi 局域网 电脑 传输"
        case .health: return "清空 重置 容量 体积 健康 空间 凭证 版本"
        }
    }
    func matches(_ text: String) -> Bool {
        rawValue.localizedCaseInsensitiveContains(text) || aliases.localizedCaseInsensitiveContains(text)
    }
}

public struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var showReloadConfirm = false
    @State private var showLayoutEditor = false

    private var accent: Color { appState.accentColor(for: colorScheme) }

    private var hasWatchCompanionOrPending: Bool {
        let path = Bundle.main.bundleURL.appendingPathComponent("Watch/LedgerWatch.app").path
        return FileManager.default.fileExists(atPath: path) || !PhoneBridge.shared.rows().isEmpty
    }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let showBook = text.isEmpty || ("账本 管理与切换账本 " + state.currentName).localizedCaseInsensitiveContains(text)
        let watch = hasWatchCompanionOrPending
        let groups = SettingsGroup.allCases.filter { !$0.visible(query: text, watchAvailable: watch).isEmpty }

        NavigationStack {
            List {
                if showBook { bookSection }
                if !showBook && groups.isEmpty {
                    ContentUnavailableView.search(text: text)
                        .listRowBackground(Color.clear)
                }
                ForEach(groups) { group in
                    Section {
                        ForEach(group.visible(query: text, watchAvailable: watch)) { item in
                            setting(item)
                        }
                    } header: {
                        Text(group.rawValue)
                    } footer: {
                        if group == .storage && text.isEmpty {
                            Text("记账  " + Self.version)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .ledgerToastOverlay()
        .sheet(item: Binding(
            get: { (state.isUnlocked && state.isLoaded && !showLayoutEditor) ? state.pendingImport : nil },
            set: { if $0 == nil { state.pendingImport = nil } }
        )) { pending in ImportPreviewSheet(pending: pending) }
        .sheet(isPresented: $showLayoutEditor) { HomeLayoutEditorSheet() }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "3.2.4"
        let build = info?["CFBundleVersion"] as? String ?? "15"
        return version + "（" + build + "）"
    }

    private var bookSection: some View {
        Section {
            NavigationLink { BookManager() } label: {
                HStack(spacing: 14) {
                    Image(systemName: "book.closed.fill").font(.title2)
                        .foregroundStyle(accent)
                        .frame(width: 48, height: 48)
                        .background(accent.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(appState.currentName).font(.title3.weight(.semibold))
                        Text("\(appState.document.accounts.count) 个账户 · \(appState.document.transactions.count) 笔流水")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("管理与切换账本 · " + appState.saveStatusText)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            if case .failed(let reason) = appState.saveBannerState {
                Label(reason, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(AppTheme.warningColor)
                if appState.isDirty {
                    Button("重试保存") { Task { await appState.flushPendingSave() } }
                    Button("备份修改并重新载入") { showReloadConfirm = true }
                        .confirmationDialog("先将当前修改另存为快照，再读取磁盘上的账本？",
                                            isPresented: $showReloadConfirm, titleVisibility: .visible) {
                            Button("备份并重新载入") { Task { await appState.backupAndReload() } }
                            Button("取消", role: .cancel) {}
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func setting(_ item: SettingsItem) -> some View {
        @Bindable var state = appState
        switch item {
        case .theme:
            NavigationLink { ThemeStudioView() } label: {
                SettingsLine(item: item, detail: state.themeConfig.style.title)
            }
        case .wallpaper:
            NavigationLink { WallpaperSettingsView() } label: {
                SettingsLine(item: item, detail: state.themeConfig.wallpaperSummary)
            }
        case .layout:
            Button {
                Haptics.selection()
                showLayoutEditor = true
            } label: {
                let total = state.homeModuleOrder.count
                HStack(spacing: 8) {
                    SettingsLine(item: item, detail: "\(total - state.hiddenHomeModules.count) / \(total)")
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        .accessibilityHidden(true)
                }
            }
        case .categories:
            NavigationLink { CategoryManagementView() } label: { SettingsLine(item: item) }
        case .templates:
            NavigationLink { TemplatesAndRecurringView() } label: { SettingsLine(item: item) }
        case .plan:
            NavigationLink { PlanSettings() } label: { SettingsLine(item: item) }
        case .shortcuts:
            NavigationLink { ShortcutsGuideView() } label: { SettingsLine(item: item) }
        case .watch:
            NavigationLink { WatchInbox() } label: { SettingsLine(item: item) }
        case .excludeAdjustments:
            Toggle(isOn: Binding(get: { state.document.settings.hidePing }, set: { state.setHidePing($0) })) {
                SettingsLine(item: item, hint: "仅影响报表，账户余额不变")
            }
        case .lock:
            Toggle(isOn: Binding(
                get: { state.isLockEnabled },
                set: { wantEnable in
                    if wantEnable {
                        guard BiometricLockService.canAuthenticate() else {
                            state.showToast("请先在系统设置中开启面容 ID、触控 ID 或设备密码", isError: true)
                            return
                        }
                        Task {
                            let ok = await BiometricLockService.authenticate(reason: "验证身份以开启应用锁")
                            if ok {
                                state.isLockEnabled = true
                                state.isUnlocked = true
                                state.showToast("已开启应用锁")
                            } else {
                                state.showToast("未通过身份验证，应用锁未开启", isError: true)
                            }
                        }
                    } else {
                        state.isLockEnabled = false
                        state.isUnlocked = true
                    }
                }
            )) {
                SettingsLine(item: item, hint: BiometricLockService.biometryLabel())
            }
        case .hide:
            Toggle(isOn: $state.hideAmounts) { SettingsLine(item: item) }
        case .encrypted:
            NavigationLink { SecureArchiveView() } label: { SettingsLine(item: item, detail: "iCloud 云盘") }
        case .snapshots:
            NavigationLink { BackupHistoryView() } label: { SettingsLine(item: item) }
        case .trash:
            NavigationLink { TrashView() } label: {
                SettingsLine(item: item, detail: state.document.plan.trash.isEmpty ? nil : "\(state.document.plan.trash.count) 笔")
            }
        case .files:
            NavigationLink { FileTransferSettings() } label: { SettingsLine(item: item, detail: "JSON / Excel") }
        case .lan:
            NavigationLink { LanSyncView() } label: { SettingsLine(item: item, detail: "Wi-Fi") }
        case .health:
            NavigationLink { LedgerStorageSettings() } label: { SettingsLine(item: item) }
        }
    }
}

private struct SettingsLine: View {
    let item: SettingsItem
    var detail: String? = nil
    var hint: String? = nil

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                if let detail {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            Text(item.rawValue).foregroundStyle(Color.primary).fixedSize()
                            Spacer(minLength: 4)
                            Text(detail).foregroundStyle(Color.secondary).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.rawValue).foregroundStyle(Color.primary)
                            Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
                        }
                    }
                } else {
                    Text(item.rawValue).foregroundStyle(Color.primary)
                }
                if let hint { Text(hint).font(.caption).foregroundStyle(Color.secondary) }
            }
        } icon: {
            Image(systemName: item.symbol).font(.body.weight(.medium)).foregroundStyle(.tint)
        }
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct LedgerStorageSettings: View {
    @Environment(AppState.self) private var state
    @State private var metrics: LedgerStorageMetrics?
    @State private var showResetConfirm = false

    var body: some View {
        List {
            Section("当前账本") {
                LabeledContent("名称", value: state.currentName)
                LabeledContent("保存状态", value: state.saveStatusText)
                LabeledContent("流水", value: "\(state.document.transactions.count) 笔")
                LabeledContent("账户", value: "\(state.document.accounts.count) 个")
            }
            Section {
                if let info = metrics {
                    LabeledContent("账本体积", value: String(format: "%.2f MB", Double(info.jsonByteCount) / 1048576))
                    if info.receiptCount > 0 {
                        LabeledContent("凭证照片", value: "\(info.receiptCount) 张 · \(Int((info.receiptRatio * 100).rounded()))%")
                    }
                    LabeledContent("本地快照", value: "\(info.backupCount) / 20 份")
                    if info.quarantineCount > 0 {
                        LabeledContent("损坏隔离副本", value: "\(info.quarantineCount) 份")
                        Text("隔离副本单独存放，不占用快照配额。").font(.footnote).foregroundStyle(.secondary)
                    }
                    if info.exceedsPlainImportLimit || info.approachingPlainImportLimit {
                        Label(info.exceedsPlainImportLimit ? "已超过 25 MB 普通 JSON 导入上限，请使用加密备份迁移。" :
                              "接近 25 MB 普通 JSON 导入上限，建议使用加密备份迁移。",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(AppTheme.warningColor).font(.footnote)
                    }
                } else { ProgressView("正在计算容量") }
            } header: {
                Text("存储与备份")
            } footer: {
                Text("账本保存在本机的应用目录中，可在「文件」中查看。")
            }
            Section {
                LabeledContent("应用版本", value: SettingsView.version)
                LabeledContent("数据格式", value: "ledger.json · schema 1")
            }
            Section {
                Button("清空当前账本", role: .destructive) { showResetConfirm = true }
                    .confirmationDialog("确定清空「\(state.currentName)」？", isPresented: $showResetConfirm,
                                        titleVisibility: .visible) {
                        Button("确认清空并自动备份", role: .destructive) {
                            Task {
                                await state.resetToEmpty()
                                metrics = await state.storageMetrics()
                            }
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("清空前会自动备份，可在设置的「本地备份」中恢复。")
                    }
            }
        }
        .navigationTitle("账本存储与维护")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.bookID) {
            metrics = nil
            let value = await state.storageMetrics()
            if !Task.isCancelled { metrics = value }
        }
    }
}

private struct FileTransferSettings: View {
    @Environment(AppState.self) private var appState
    @State private var shareFileItem: ShareFileItem?
    @State private var showLocalFileImporter = false

    var body: some View {
        List {
            Section("从文件导入") {
                Button { showLocalFileImporter = true } label: {
                    Label("导入 JSON 或 Excel", systemImage: "square.and.arrow.down")
                }
            }
            Section {
                Button { exportFile(kind: .json) } label: {
                    Label("导出账本 JSON", systemImage: "doc.badge.arrow.up")
                }
                Button { exportFile(kind: .xlsx) } label: {
                    Label("导出 Excel 明细", systemImage: "tablecells")
                }
            } header: {
                Text("导出到文件")
            } footer: {
                Text("普通导出包含账本数据。需要加密时请使用「加密备份与恢复」。")
            }
            NavigationLink { SecureArchiveView() } label: {
                Label("加密备份与恢复", systemImage: "lock.icloud")
            }
        }
        .navigationTitle("导入与导出")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareFileItem) { item in
            ActivityShareSheet(url: item.url) {
                try? FileManager.default.removeItem(at: item.url)
            }
        }
        .fileImporter(
            isPresented: $showLocalFileImporter,
            allowedContentTypes: Self.supportedImportTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    appState.handleIncomingFileURL(url)
                }
            case .failure(let error):
                appState.showToast("未选择文件：\(error.localizedDescription)", isError: true)
            }
        }
    }

    private enum ExportKind { case json, xlsx }

    private static var supportedImportTypes: [UTType] {
        var list: [UTType] = [.json]
        if let xlsx = UTType(filenameExtension: "xlsx") { list.append(xlsx) }
        return list
    }

    private func exportFile(kind: ExportKind) {
        Haptics.light()
        Task {
            do {
                let data: Data
                let filename: String
                switch kind {
                case .json:
                    data = try await appState.exportJSONData()
                    filename = "ledger.json"
                case .xlsx:
                    data = try await appState.exportXLSXData()
                    filename = "记账导出.xlsx"
                }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let cleanURL = folder.appendingPathComponent(filename)
                try data.write(to: cleanURL, options: .atomic)
                shareFileItem = ShareFileItem(url: cleanURL)
            } catch {
                appState.showToast("导出失败：\(error.localizedDescription)", isError: true)
            }
        }
    }
}

private struct ShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL
    let onDismissCleanup: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.permittedArrowDirections = []
            popover.sourceRect = CGRect(x: 200, y: 200, width: 1, height: 1)
        }
        controller.completionWithItemsHandler = { _, _, _, _ in
            onDismissCleanup()
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        if let popover = uiViewController.popoverPresentationController, popover.sourceView == nil {
            popover.sourceView = uiViewController.view
        }
    }
}

// MARK: - Category Management & Visual Customization View

private struct CategoryEditTarget: Identifiable {
    let id = UUID()
    let isExpense: Bool
    let originalName: String
}

public struct CategoryManagementView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tab: Int = 0
    @State private var newName = ""
    @State private var newBudget = ""
    @State private var editTarget: CategoryEditTarget?

    public var body: some View {
        let stacked = typeSize >= .xxLarge
        let addBarLayout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        List {
            Section {
                Picker("分类类型", selection: $tab) {
                    Text("支出分类").tag(0)
                    Text("收入分类").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section("新增分类") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(tab == 0 ? "新支出分类名" : "新收入分类名", text: $newName)
                    addBarLayout {
                        if tab == 0 {
                            TextField("月预算（选填）", text: $newBudget)
                                .keyboardType(.decimalPad)
                        }
                        if !stacked { Spacer() }
                        Button {
                            if tab == 0 {
                                let parsedBudget = MoneyMath.parseAmount(newBudget) ?? 0
                                appState.addExpenseCategory(name: newName, budget: parsedBudget)
                            } else {
                                appState.addIncomeCategory(name: newName)
                            }
                            newName = ""
                            newBudget = ""
                        } label: {
                            Text("添加")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(appState.onAccentForeground(for: colorScheme))
                                .padding(.horizontal, 10)
                                .frame(minWidth: 44, maxWidth: stacked ? .infinity : nil, minHeight: 30)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(appState.accentColor(for: colorScheme))
                        .lineLimit(1)
                        .fixedSize(horizontal: !stacked, vertical: false)
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }

            if tab == 0 {
                Section("支出分类（点击可改名、换图标/颜色、调预算）") {
                    ForEach(appState.document.expenseCategories) { item in
                        let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                        let iconColor = vis.displayColor(for: colorScheme)
                        let rowLayout = stacked
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
                        Button {
                            Haptics.light()
                            editTarget = CategoryEditTarget(isExpense: true, originalName: item.name)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(iconColor.opacity(0.16)).frame(width: 34, height: 34)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(iconColor)
                                }
                                rowLayout {
                                    Text(item.name).foregroundStyle(Color.primary)
                                    if !stacked { Spacer() }
                                    Text(item.budget > 0 ? "月预算 \(appState.money(item.budget))" : "未设预算")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(Color.secondary)
                                }
                                if stacked { Spacer(minLength: 4) }
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                appState.deleteExpenseCategory(name: item.name)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            } else {
                Section("收入分类（点击可改名、换图标/颜色）") {
                    ForEach(appState.document.incomeCategories, id: \.self) { name in
                        let vis = CategoryVisuals.resolve(category: name, type: .income, customStyles: appState.document.categoryStyles)
                        let iconColor = vis.displayColor(for: colorScheme)
                        Button {
                            Haptics.light()
                            editTarget = CategoryEditTarget(isExpense: false, originalName: name)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(iconColor.opacity(0.16)).frame(width: 34, height: 34)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(iconColor)
                                }
                                Text(name).foregroundStyle(Color.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                appState.deleteIncomeCategory(name: name)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("分类与视觉样式")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editTarget) { target in
            CategoryStyleEditorSheet(isExpense: target.isExpense, originalName: target.originalName)
        }
    }
}

// MARK: - Shortcuts & Quick Entry Guide View

public struct ShortcutsGuideView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    public init() {}

    private let urlLinks: [(title: String, subtitle: String, url: String)] = [
        ("直达记支出", "打开即落在一屏支出面板", "jizhang://add?type=expense"),
        ("直达记收入", "打开即落在收入面板", "jizhang://add?type=income"),
        ("直达记转账", "打开即落在账户转账面板", "jizhang://add?type=transfer"),
        ("直达待报销", "集中查看全账本待报销清单", "jizhang://reimburse"),
        ("直达预算页", "查看本月总预算与日均额度", "jizhang://budget")
    ]

    public var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("推荐组合：快捷指令桌面小组件 + 背面轻点 / 操作按钮")
                        .font(.subheadline.weight(.semibold))
                    Text("在 iOS 桌面长按空白处添加系统自带的「快捷指令」小组件，即可把「打开记一笔」「记支出」「记收入」「模板记账」「查本月结余」直接放到主屏幕，无需额外插件权限，任何自签名证书都 100% 稳定。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("打开系统「快捷指令」App 配置", systemImage: "arrow.up.forward.app.fill")
                        .fontWeight(.semibold)
                }
            } header: {
                Text("最佳实践")
            }

            Section("内置 6 项快捷指令（已支持真实分类与账户选择）") {
                guideRow(icon: "bolt.circle.fill", tint: appState.accentColor(for: colorScheme), title: "打开记一笔（推荐主力）", desc: "0.3 秒直达一屏记账面板，算式/分类/账户/备注/待报销全在一屏完成")
                guideRow(icon: "minus.circle.fill", tint: AppTheme.expenseColor, title: "记支出（完整交互版）", desc: "依次弹窗选金额 → 真实分类（带图标）→ 真实账户（带余额），回执卡片展示剩余预算")
                guideRow(icon: "plus.circle.fill", tint: AppTheme.incomeColor, title: "记收入（完整交互版）", desc: "依次弹窗选金额 → 真实收入分类 → 入账账户，回执卡片展示总净资产")
                guideRow(icon: "arrow.left.arrow.right.circle.fill", tint: AppTheme.transferColor, title: "记转账", desc: "弹窗选金额、转出账户与转入账户，不虚增当月收支")
                guideRow(icon: "star.circle.fill", tint: AppTheme.warningColor, title: "模板记账", desc: "直接从「常用模板」里一键入账（适合咖啡、通勤等高频固定支出）")
                guideRow(icon: "chart.pie.fill", tint: AppTheme.refundColor, title: "查本月结余", desc: "弹出原生可视化卡片，一眼看本月结余、储蓄率、预算进度与待报销")
            }

            Section("桌面长按 App 图标") {
                Text("在 iPhone 主屏幕长按「记账」图标，可直接点选「记一笔支出」「记一笔收入」「记一笔转账」或「查看待报销」。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("自定义 URL Scheme（轻点复制，可用于自动化）") {
                let urlRowLayout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                ForEach(urlLinks, id: \.url) { item in
                    Button {
                        UIPasteboard.general.string = item.url
                        Haptics.selection()
                        appState.showToast("已复制 \(item.url)")
                    } label: {
                        urlRowLayout {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.primary)
                                Text(item.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(Color.secondary)
                            }
                            if typeSize < .xxLarge { Spacer(minLength: 6) }
                            HStack(spacing: 5) {
                                Text(item.url)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(appState.accentColor(for: colorScheme))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(appState.accentColor(for: colorScheme))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("轻点复制链接")
                }
            }
        }
        .navigationTitle("快捷记账与桌面入口")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guideRow(icon: String, tint: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(desc).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct CategoryStyleEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let isExpense: Bool
    let originalName: String

    @State private var name: String = ""
    @State private var budgetText: String = ""
    @State private var originalBudget: Double = 0
    @State private var budgetHidden: Bool = false
    @State private var selectedIcon: String = "sparkles"
    @State private var selectedHex: String = "#007aff"

    var body: some View {
        let previewColor = CategoryVisual(icon: selectedIcon, hex: selectedHex).displayColor(for: colorScheme)
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        ZStack {
                            Circle()
                                .fill(previewColor.opacity(0.18))
                                .frame(width: 68, height: 68)
                            Image(systemName: selectedIcon)
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(previewColor)
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section("名称与预算") {
                    LabeledContent("名称") {
                        TextField("分类名称", text: $name)
                            .multilineTextAlignment(.trailing)
                    }
                    if isExpense {
                        if budgetHidden {
                            Button {
                                Haptics.selection()
                                budgetText = originalBudget > 0 ? String(format: "%.2f", originalBudget) : ""
                                budgetHidden = false
                            } label: {
                                Label("隐私模式已隐藏原预算，点击显示", systemImage: "eye")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                        } else {
                            LabeledContent("每月预算") {
                                TextField("0 表示不设", text: $budgetText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .monospacedDigit()
                            }
                        }
                    }
                }

                Section("专属配色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 10) {
                        ForEach(CategoryVisuals.colorChoices, id: \.self) { hex in
                            let selected = selectedHex.lowercased() == hex.lowercased()
                            Button {
                                Haptics.selection()
                                selectedHex = hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 34, height: 34)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.onHexForeground(hex))
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("专属图标") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 10) {
                        ForEach(CategoryVisuals.iconChoices, id: \.self) { symbol in
                            let active = selectedIcon == symbol
                            Button {
                                Haptics.selection()
                                selectedIcon = symbol
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(active ? Color(hex: selectedHex) : Color.primary.opacity(0.06))
                                        .frame(width: 44, height: 44)
                                    Image(systemName: symbol)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(active ? Color.onHexForeground(selectedHex) : .primary)
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("自定义分类")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                name = originalName
                let vis = CategoryVisuals.resolve(
                    category: originalName,
                    type: isExpense ? .expense : .income,
                    customStyles: appState.document.categoryStyles
                )
                selectedIcon = vis.icon
                selectedHex = vis.hex
                if isExpense {
                    let existing = appState.document.expenseCategories.first(where: { $0.name == originalName })?.budget ?? 0
                    originalBudget = existing
                    if appState.hideAmounts {
                        budgetHidden = true
                        budgetText = ""
                    } else {
                        budgetHidden = false
                        budgetText = existing > 0 ? String(format: "%.2f", existing) : ""
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalName = trimmed.isEmpty ? originalName : trimmed
                        if finalName != originalName {
                            let exists = isExpense ? appState.document.expenseCategories.contains(where: { $0.name == finalName }) : appState.document.incomeCategories.contains(finalName)
                            if exists { name=originalName; appState.showToast("分类名称已存在",isError:true); return }
                            if isExpense { appState.renameExpenseCategory(oldName: originalName, newName: finalName) }
                            else { appState.renameIncomeCategory(oldName: originalName, newName: finalName) }
                        }
                        if isExpense && !budgetHidden {
                            let cleaned = budgetText.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "¥", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let parsed = cleaned.isEmpty ? 0.0 : (Double(cleaned).flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0.0)
                            appState.updateCategoryBudget(name: finalName, budget: parsed)
                        }
                        appState.updateCategoryStyle(name: finalName, style: CategoryStyle(icon: selectedIcon, tint: selectedHex), type: isExpense ? .expense : .income)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .ledgerToastOverlay()
    }
}
