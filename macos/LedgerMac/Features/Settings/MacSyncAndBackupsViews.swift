import AppKit
import SwiftUI

// MARK: - iPhone Wi-Fi Sync & File Transfer Hub

public struct MacSyncHubView: View {
    @Environment(MacAppState.self) private var appState
    @State private var pairingCode = ""
    @State private var remoteSummary: RemoteIPhoneSummary?
    @State private var isBusy = false
    @State private var syncStatus: String?
    @State private var lanServer = LanSyncServer()
    @State private var bonjour = BonjourSyncBrowser()

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(spacing: 18) {
                // Card 1: Direct iPhone <-> Mac Wi-Fi Sync Client
                MacCard(padding: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Image(systemName: "iphone.and.arrow.left.and.arrow.right")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("直连 iPhone 局域网双向同步").font(.headline)
                                Text("在 iPhone 端打开「设置 → Wi-Fi 电脑局域网同步」，同 Wi-Fi 下 Mac 会自动发现你的 iPhone，点选后输入 4 位配对码即可。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if bonjour.isScanning {
                                HStack(spacing: 5) {
                                    ProgressView().controlSize(.small)
                                    Text("自动发现中")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        // Zero-config Bonjour Auto-Discovered iPhones
                        if !bonjour.devices.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("已自动发现局域网设备（点选自动填入地址）：")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.incomeColor)
                                HStack(spacing: 8) {
                                    ForEach(bonjour.devices) { dev in
                                        let isPicked = state.lastIPhoneAddress == dev.urlString
                                        Button {
                                            state.lastIPhoneAddress = dev.urlString
                                            syncStatus = "已选定「\(dev.name)」，请输入 iPhone 上的 4 位配对码后点击连接。"
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "iphone.radiowaves.left.and.right")
                                                    .foregroundStyle(isPicked ? .white : Color.accentColor)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(dev.name).font(.caption.weight(.semibold))
                                                    Text(dev.urlString).font(.caption2).opacity(0.8)
                                                }
                                            }
                                            .foregroundStyle(isPicked ? .white : .primary)
                                            .padding(.horizontal, 12).padding(.vertical, 7)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(isPicked ? Color.accentColor : Color.accentColor.opacity(0.12))
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Spacer()
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            TextField("iPhone 地址（如 http://192.168.1.20:54321）", text: $state.lastIPhoneAddress)
                                .textFieldStyle(.roundedBorder)
                            TextField("4位配对码", text: $pairingCode)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
                            Button(isBusy ? "连接中…" : "连接 iPhone") {
                                connectIPhone()
                            }
                            .adaptivePrimaryButtonStyle()
                            .disabled(isBusy || state.lastIPhoneAddress.trimmingCharacters(in: .whitespaces).isEmpty || pairingCode.count < 4)
                        }

                        if let status = syncStatus {
                            Text(status)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        if let remote = remoteSummary {
                            Divider()
                            HStack(spacing: 20) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("iPhone 总净资产").font(.caption).foregroundStyle(.secondary)
                                    Text(MoneyMath.format(remote.netWorth, hidden: state.hideAmounts))
                                        .font(.title3.weight(.bold)).monospacedDigit()
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("iPhone 账本规模").font(.caption).foregroundStyle(.secondary)
                                    Text("\(remote.txCount) 笔流水 · \(remote.accountCount) 个账户")
                                        .font(.subheadline.weight(.semibold))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(remote.monthLabel).font(.caption).foregroundStyle(.secondary)
                                    Text("收 \(MoneyMath.format(remote.monthIncome, hidden: state.hideAmounts)) · 支 \(MoneyMath.format(remote.monthExpense, hidden: state.hideAmounts))")
                                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                                }
                                Spacer()
                            }

                            HStack(spacing: 12) {
                                Button {
                                    pullFromIPhone()
                                } label: {
                                    Label("从 iPhone 拉取到 Mac（智能合并）", systemImage: "arrow.down.circle.fill")
                                }
                                .adaptivePrimaryButtonStyle()
                                .disabled(isBusy)

                                Button {
                                    pushToIPhone()
                                } label: {
                                    Label("推送 Mac 账本到 iPhone", systemImage: "arrow.up.circle")
                                }
                                .adaptiveSecondaryButtonStyle()
                                .disabled(isBusy)
                            }
                        }
                    }
                }

                // Card 2: File Import / Export & Finder
                HStack(alignment: .top, spacing: 18) {
                    MacCard(padding: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("文件导入与无损导出", systemImage: "doc.on.doc.fill").font(.headline)
                            Text("支持直接把 .json 或 .xlsx 文件拖进本窗口任意位置导入；与 iOS / Windows 端 100% 互通。")
                                .font(.caption).foregroundStyle(.secondary)

                            HStack(spacing: 10) {
                                Button { state.presentImportPanel() } label: {
                                    Label("导入 JSON / Excel (⌘O)", systemImage: "square.and.arrow.down")
                                }
                                .adaptivePrimaryButtonStyle()

                                Button { state.exportJSONWithPanel() } label: {
                                    Label("导出 JSON (⌘⇧E)", systemImage: "doc.badge.arrow.up")
                                }
                                .adaptiveSecondaryButtonStyle()

                                Button { state.exportXLSXWithPanel() } label: {
                                    Label("导出 Excel (⌘E)", systemImage: "tablecells")
                                }
                                .adaptiveSecondaryButtonStyle()
                            }

                            Button { state.revealLedgerInFinder() } label: {
                                Label("在访达（Finder）中显示本地 ledger.json", systemImage: "folder")
                            }
                            .buttonStyle(.link)
                            .font(.subheadline)
                        }
                    }

                    // Card 3: Optional Mac LAN Server (for Windows/Browser access)
                    MacCard(padding: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("作为局域网共享端（给其他设备访问）", systemImage: "wifi").font(.headline)
                            Text("按需临时开启，方便另一台电脑或手机浏览器直接存取当前 Mac 账本，离开页面自动关闭。")
                                .font(.caption).foregroundStyle(.secondary)

                            if lanServer.isRunning {
                                HStack {
                                    Text(lanServer.serverURLString)
                                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        .textSelection(.enabled)
                                    Spacer()
                                    Text("配对码：\(lanServer.pairingCode)")
                                        .font(.headline.weight(.bold)).monospacedDigit()
                                        .foregroundStyle(Color.accentColor)
                                }
                                .padding(10)
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            Button(lanServer.isRunning ? "停止本机共享" : "开启临时局域网共享") {
                                if lanServer.isRunning {
                                    lanServer.stop()
                                } else {
                                    let app = appState
                                    lanServer.start(
                                        documentProvider: { @Sendable in
                                            await MainActor.run { app.document }
                                        },
                                        onUpload: { @Sendable data, filename in
                                            do {
                                                try await app.stageImport(data: data, filename: filename)
                                            } catch {
                                                await MainActor.run {
                                                    app.showToast("解析上传文件失败：\(error.localizedDescription)", isError: true)
                                                }
                                            }
                                        }
                                    )
                                }
                            }
                            .adaptiveSecondaryButtonStyle()
                        }
                    }
                }
            }
            .padding(24)
        }
        .onAppear {
            bonjour.start()
        }
        .onDisappear {
            bonjour.stop()
            lanServer.stop()
        }
    }

    private func connectIPhone() {
        isBusy = true
        syncStatus = "正在连接 iPhone…"
        let addr = appState.lastIPhoneAddress
        let code = pairingCode
        Task {
            do {
                let summary = try await IPhoneSyncClient.fetchSummary(serverAddress: addr, pairingCode: code)
                remoteSummary = summary
                syncStatus = "已成功连接到 iPhone，可随时拉取或推送。"
            } catch {
                remoteSummary = nil
                syncStatus = error.localizedDescription
                appState.showToast(error.localizedDescription, isError: true)
            }
            isBusy = false
        }
    }

    private func pullFromIPhone() {
        isBusy = true
        let addr = appState.lastIPhoneAddress
        let code = pairingCode
        Task {
            do {
                let data = try await IPhoneSyncClient.pullJSON(serverAddress: addr, pairingCode: code)
                try await appState.stageImport(data: data, filename: "来自 iPhone 的账本.json")
            } catch {
                appState.showToast("拉取失败：\(error.localizedDescription)", isError: true)
            }
            isBusy = false
        }
    }

    private func pushToIPhone() {
        isBusy = true
        let addr = appState.lastIPhoneAddress
        let code = pairingCode
        Task {
            do {
                let data = try await appState.exportJSONData()
                try await IPhoneSyncClient.pushJSON(data, serverAddress: addr, pairingCode: code)
                appState.showToast("已推送到 iPhone，请在手机上点击确认导入")
            } catch {
                appState.showToast("推送失败：\(error.localizedDescription)", isError: true)
            }
            isBusy = false
        }
    }
}

// MARK: - Time Machine Backup History View

public struct MacBackupHistoryView: View {
    @Environment(MacAppState.self) private var appState
    @State private var backups: [BackupInfo] = []
    @State private var restoring: BackupInfo?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                MacCard(padding: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("时光机本地快照").font(.headline)
                            Text("系统会在每日首次改动以及每次导入/清空前自动留存快照，最多保留最近 20 份。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task {
                                await appState.createManualBackup()
                                backups = await appState.listBackups()
                            }
                        } label: {
                            Label("立即创建快照", systemImage: "plus.circle.fill")
                        }
                        .adaptivePrimaryButtonStyle()
                    }
                }

                MacCard {
                    if backups.isEmpty {
                        Text("还没有本地快照").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(backups) { info in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(info.reason).font(.subheadline.weight(.semibold))
                                        Text(info.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(info.byteCount), countStyle: .file))
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                    Button("恢复") { restoring = info }
                                        .adaptiveSecondaryButtonStyle()
                                        .controlSize(.small)
                                    Button(role: .destructive) {
                                        Task {
                                            await appState.deleteBackup(info)
                                            backups = await appState.listBackups()
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                if info.id != backups.last?.id { Divider() }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .task { backups = await appState.listBackups() }
        .alert("确认恢复此快照？", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } })) {
            Button("取消", role: .cancel) { restoring = nil }
            Button("确认恢复", role: .destructive) {
                if let target = restoring {
                    Task {
                        await appState.restoreBackup(target)
                        backups = await appState.listBackups()
                    }
                }
                restoring = nil
            }
        } message: {
            Text("恢复前系统会自动备份当前账本，不会丢失现有数据。")
        }
    }
}

// MARK: - Import Diff Preview Sheet

public struct MacImportPreviewSheet: View {
    @Environment(MacAppState.self) private var appState
    public let pending: PendingImport
    @State private var mode: ImportMode = .merge
    @State private var isApplying = false

    public var body: some View {
        let diff = pending.diff
        let isCurrentEmpty = diff.currentTransactionCount == 0 && appState.document.accounts.isEmpty

        VStack(spacing: 0) {
            HStack {
                Text("确认导入账本").font(.title3.weight(.bold))
                Spacer()
                Button("取消") { appState.pendingImport = nil }
                Button(isApplying ? "导入中…" : "确认导入") {
                    isApplying = true
                    Task {
                        await appState.applyPendingImport(mode: mode)
                        isApplying = false
                    }
                }
                .adaptivePrimaryButtonStyle()
                .disabled(isApplying)
            }
            .padding(18)

            Divider()

            Form {
                Section("文件信息") {
                    LabeledContent("来源文件", value: diff.sourceName)
                    LabeledContent("日期范围", value: diff.dateRangeText)
                    LabeledContent("文件内流水", value: "\(diff.incomingTransactionCount) 笔")
                    if diff.incomingAllocationsCount > 0 { LabeledContent("资金分配", value: "\(diff.incomingAllocationsCount) 笔") }
                    if diff.incomingGoalsCount > 0 { LabeledContent("储蓄目标", value: "\(diff.incomingGoalsCount) 个") }
                }

                Section("差异预览") {
                    LabeledContent("当前已有流水", value: "\(diff.currentTransactionCount) 笔")
                    LabeledContent("预计新增流水") {
                        Text("+\(diff.newTransactionsCount) 笔").fontWeight(.semibold).foregroundStyle(AppTheme.incomeColor)
                    }
                    if diff.updatedTransactionsCount > 0 {
                        LabeledContent("将更新已有流水", value: "\(diff.updatedTransactionsCount) 笔")
                    }
                    LabeledContent("重复自动跳过", value: "\(diff.unchangedTransactionsCount) 笔")
                }

                Section("导入策略") {
                    Picker("方式", selection: $mode) {
                        ForEach(ImportMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 480, height: 470)
        .onAppear {
            if isCurrentEmpty { mode = .overwrite }
        }
    }
}

// MARK: - Native macOS Settings Window (⌘,)

private struct MacCategoryEditTarget: Identifiable {
    let id = UUID()
    let isExpense: Bool
    let originalName: String
}

public struct MacSettingsView: View {
    @Environment(MacAppState.self) private var appState
    @State private var catTab = 0
    @State private var newCatName = ""
    @State private var newCatBudget = ""
    @State private var editCategoryTarget: MacCategoryEditTarget?
    @State private var showResetAlert = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        TabView {
            // General & Privacy
            Form {
                Section("统计规则") {
                    Toggle("统计报表中隐藏「平账」", isOn: Binding(
                        get: { state.document.settings.hidePing },
                        set: { state.setHidePing($0) }
                    ))
                    Text("不影响各账户真实余额，仅在收支与预算统计中排除平账记录。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("隐私与锁定") {
                    Toggle("启用 \(BiometricLockService.biometryLabel()) / 系统密码应用锁（息屏自动重锁，支持 ⌘L）", isOn: $state.isLockEnabled)
                    Toggle("默认隐藏金额（隐私眼模式）", isOn: $state.hideAmounts)
                }

                Section("外观与布局") {
                    LabeledContent("当前主题", value: "\(state.themeConfig.style.code) · \(state.themeConfig.style.title)")
                    Picker("外观模式", selection: $state.themeConfig.appearance) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    HStack {
                        Button("打开主题与自定义背景") { state.selectedSection = .theme }
                        Spacer()
                        Button("自定义总览板块顺序") { state.activeSheet = .homeLayout }
                    }
                }

                Section("本地数据") {
                    LabeledContent("账本格式", value: "ledger.json (schema 1)")
                    LabeledContent("当前记录", value: "\(state.document.transactions.count) 笔流水 · \(state.document.accounts.count) 个账户")
                    HStack {
                        Button("在访达中打开数据目录") { state.revealLedgerInFinder() }
                        Spacer()
                        Button("清空为空白账本", role: .destructive) { showResetAlert = true }
                    }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("通用与隐私", systemImage: "gearshape") }

            // Category Manager (Full Parity: Rename, Budget, Custom SF Symbol Icon & Color)
            VStack(spacing: 12) {
                HStack {
                    Picker("类型", selection: $catTab) {
                        Text("支出分类").tag(0)
                        Text("收入分类").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                    Spacer()
                    TextField(catTab == 0 ? "新支出分类" : "新收入分类", text: $newCatName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                    if catTab == 0 {
                        TextField("月预算", text: $newCatBudget)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 72)
                    }
                    Button("添加") {
                        if catTab == 0 {
                            state.addExpenseCategory(name: newCatName, budget: Double(newCatBudget) ?? 0)
                        } else {
                            state.addIncomeCategory(name: newCatName)
                        }
                        newCatName = ""
                        newCatBudget = ""
                    }
                    .disabled(newCatName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding([.horizontal, .top], 16)

                List {
                    if catTab == 0 {
                        ForEach(state.document.expenseCategories) { item in
                            let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: state.document.categoryStyles)
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle().fill(vis.color.opacity(0.16)).frame(width: 28, height: 28)
                                    Image(systemName: vis.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(vis.color)
                                }
                                Text(item.name).fontWeight(.medium)
                                Spacer()
                                Text(item.budget > 0 ? "月预算 \(MoneyMath.format(item.budget))" : "未设预算")
                                    .font(.caption).foregroundStyle(.secondary)
                                Button("编辑") {
                                    editCategoryTarget = MacCategoryEditTarget(isExpense: true, originalName: item.name)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button(role: .destructive) {
                                    state.deleteExpenseCategory(name: item.name)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        ForEach(state.document.incomeCategories, id: \.self) { name in
                            let vis = CategoryVisuals.resolve(category: name, type: .income, customStyles: state.document.categoryStyles)
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle().fill(vis.color.opacity(0.16)).frame(width: 28, height: 28)
                                    Image(systemName: vis.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(vis.color)
                                }
                                Text(name).fontWeight(.medium)
                                Spacer()
                                Button("编辑") {
                                    editCategoryTarget = MacCategoryEditTarget(isExpense: false, originalName: name)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button(role: .destructive) {
                                    state.deleteIncomeCategory(name: name)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .tabItem { Label("分类与图标", systemImage: "tag") }
        }
        .frame(width: 560, height: 430)
        .sheet(item: $editCategoryTarget) { target in
            MacCategoryStyleEditorSheet(isExpense: target.isExpense, originalName: target.originalName)
        }
        .alert("确定清空当前账本？", isPresented: $showResetAlert) {
            Button("取消", role: .cancel) {}
            Button("确认清空（自动备份）", role: .destructive) {
                Task { await state.resetToEmpty() }
            }
        } message: {
            Text("清空前系统会在「时光机备份」自动保存当前账本副本。")
        }
    }
}

private struct MacCategoryStyleEditorSheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let isExpense: Bool
    let originalName: String

    @State private var name = ""
    @State private var budgetText = ""
    @State private var selectedIcon = "sparkles"
    @State private var selectedHex = "#007aff"

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("自定义分类样式与名称").font(.headline)
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = trimmed.isEmpty ? originalName : trimmed
                    if finalName != originalName {
                        if isExpense { appState.renameExpenseCategory(oldName: originalName, newName: finalName) }
                        else { appState.renameIncomeCategory(oldName: originalName, newName: finalName) }
                    }
                    if isExpense {
                        appState.updateCategoryBudget(name: finalName, budget: max(0, Double(budgetText) ?? 0))
                    }
                    appState.updateCategoryStyle(name: finalName, style: CategoryStyle(icon: selectedIcon, tint: selectedHex))
                    dismiss()
                }
                .adaptivePrimaryButtonStyle()
            }
            .padding(16)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(Color(hex: selectedHex).opacity(0.18)).frame(width: 48, height: 48)
                            Image(systemName: selectedIcon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Color(hex: selectedHex))
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("分类名称（改名将联动历史流水）", text: $name)
                                .textFieldStyle(.roundedBorder)
                            if isExpense {
                                TextField("每月预算（0 表示不设）", text: $budgetText)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    Text("专属配色").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(CategoryVisuals.colorChoices, id: \.self) { hex in
                            Button { selectedHex = hex } label: {
                                ZStack {
                                    Circle().fill(Color(hex: hex)).frame(width: 24, height: 24)
                                    if selectedHex.lowercased() == hex.lowercased() {
                                        Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text("专属图标").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 8) {
                        ForEach(CategoryVisuals.iconChoices, id: \.self) { sym in
                            let active = selectedIcon == sym
                            Button { selectedIcon = sym } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(active ? Color(hex: selectedHex) : Color.primary.opacity(0.06))
                                        .frame(width: 34, height: 34)
                                    Image(systemName: sym).font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(active ? .white : .primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 440, height: 420)
        .onAppear {
            name = originalName
            let vis = CategoryVisuals.resolve(category: originalName, type: isExpense ? .expense : .income, customStyles: appState.document.categoryStyles)
            selectedIcon = vis.icon
            selectedHex = vis.hex
            if isExpense, let b = appState.document.expenseCategories.first(where: { $0.name == originalName })?.budget, b > 0 {
                budgetText = String(format: "%.0f", b)
            }
        }
    }
}
