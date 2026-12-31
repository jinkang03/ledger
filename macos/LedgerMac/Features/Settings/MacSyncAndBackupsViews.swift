import AppKit
import SwiftUI

// MARK: - iPhone Wi-Fi Sync & File Transfer Hub

public struct MacSyncHubView: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @State private var pairingCode = ""
    @State private var remoteSummary: RemoteIPhoneSummary?
    @State private var isBusy = false
    @State private var syncStatus: String?
    @State private var lanServer = LanSyncServer()
    @State private var bonjour = BonjourSyncBrowser()

    public init() {}

    private var accent: Color { appState.accentColor(for: colorScheme) }
    private var onAccent: Color { appState.onAccentForeground(for: colorScheme) }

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
                                .foregroundStyle(accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("直连 iPhone 局域网双向同步").font(.headline)
                                Text("在 iPhone 端打开「设置 → 电脑同步」，同 Wi-Fi 下 Mac 会自动发现你的 iPhone，点选后输入 6 位配对码即可。")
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
                                            syncStatus = "已选定「\(dev.name)」，请输入 iPhone 上的 6 位配对码后点击连接。"
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "iphone.radiowaves.left.and.right")
                                                    .foregroundStyle(isPicked ? onAccent : accent)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(dev.name).font(.caption.weight(.semibold))
                                                    Text(dev.urlString).font(.caption2).opacity(0.8)
                                                }
                                            }
                                            .foregroundStyle(isPicked ? onAccent : .primary)
                                            .padding(.horizontal, 12).padding(.vertical, 7)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(isPicked ? accent : accent.opacity(0.12))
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
                            SecureField("6 位配对码", text: $pairingCode)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
                            Button(isBusy ? "连接中…" : "连接 iPhone") {
                                connectIPhone()
                            }
                            .adaptivePrimaryButtonStyle()
                            .disabled(isBusy || state.lastIPhoneAddress.trimmingCharacters(in: .whitespaces).isEmpty || pairingCode.count != 6 || !pairingCode.allSatisfy(\.isNumber) || appState.hideAmounts)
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

                // Card 2 & 3: File Import / Export & Optional Mac LAN Server (equal-height cards)
                HStack(alignment: .top, spacing: 18) {
                    MacCard(padding: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("文件导入与导出", systemImage: "doc.on.doc.fill").font(.headline)
                            Text("拖入 JSON 或 Excel 文件，核对差异后再合并。跨设备备份推荐使用 JSON。")
                                .font(.caption).foregroundStyle(.secondary)

                            VStack(alignment: .leading, spacing: 10) {
                                Button { state.presentImportPanel() } label: {
                                    Label("导入 JSON / Excel (⌘O)", systemImage: "square.and.arrow.down")
                                }
                                .adaptivePrimaryButtonStyle()

                                HStack(spacing: 10) {
                                    Button { state.exportJSONWithPanel() } label: {
                                        Label("导出 JSON (⌘⇧E)", systemImage: "doc.badge.arrow.up")
                                    }
                                    .adaptiveSecondaryButtonStyle()

                                    Button { state.exportXLSXWithPanel() } label: {
                                        Label("导出 Excel (⌘E)", systemImage: "tablecells")
                                    }
                                    .adaptiveSecondaryButtonStyle()
                                }
                            }

                            Spacer(minLength: 4)

                            Button { state.revealLedgerInFinder() } label: {
                                Label("在访达（Finder）中显示本地 ledger.json", systemImage: "folder")
                            }
                            .buttonStyle(.link)
                            .font(.subheadline)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                    // Card 3: Optional Mac LAN Server (for Windows/Browser access)
                    MacCard(padding: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("临时共享给其他设备", systemImage: "wifi").font(.headline)
                            Text("仅在可信局域网使用。浏览器输入配对码后可下载当前账本，上传后需在 Mac 确认。离开本页或 15 分钟后自动停止。")
                                .font(.caption).foregroundStyle(.secondary)

                            if lanServer.isRunning {
                                HStack {
                                    Text(lanServer.serverURLString)
                                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        .textSelection(.enabled)
                                    Spacer()
                                    Text("配对码：\(lanServer.pairingCode)")
                                        .font(.headline.weight(.bold)).monospacedDigit()
                                        .foregroundStyle(accent)
                                }
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 0.75)
                                        )
                                )
                            }

                            Button(lanServer.isRunning ? "停止本机共享" : "开启临时局域网共享") {
                                if lanServer.isRunning {
                                    lanServer.stop()
                                } else {
                                    let state = appState
                                    let servingBook = state.bookID
                                    lanServer.start(
                                        documentProvider: { @Sendable in
                                            await MainActor.run { state.bookID == servingBook && state.canUseBook && !state.hideAmounts ? state.document : LedgerDocument.empty() }
                                        },
                                        statusProvider: { @Sendable id in
                                            await MainActor.run { () -> String? in
                                                guard state.bookID == servingBook && state.canUseBook, !state.isSceneInactive, !state.hideAmounts else { return nil }
                                                return state.importStatus(id)
                                            }
                                        },
                                        onUpload: { @Sendable data, filename in
                                            do {
                                                guard await MainActor.run(body: { state.bookID == servingBook && state.canUseBook && state.pendingImport == nil && !state.isSceneInactive && !state.hideAmounts }) else { return nil }
                                                try await state.stageImport(data: data, filename: filename, fromNetwork: true)
                                                return await MainActor.run { state.pendingImport?.id.uuidString }
                                            } catch {
                                                await MainActor.run {
                                                    state.showToast("解析上传文件失败：\(error.localizedDescription)", isError: true)
                                                }
                                                return nil
                                            }
                                        }
                                    )

                                }
                            }
                            .adaptiveSecondaryButtonStyle()
                            .disabled(state.hideAmounts || !state.canUseBook)
                            if state.hideAmounts { Text("金额已隐藏，临时共享已停用。").font(.caption).foregroundStyle(.secondary) }
                            else { Text(lanServer.statusMessage).font(.caption).foregroundStyle(.secondary) }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 1240)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            #if !LEDGER_TESTING
            bonjour.start()
            #endif
        }
        .onChange(of:appState.lanSyncStopNonce) { _,_ in lanServer.stop() }
        .onChange(of:appState.hideAmounts) { _,hidden in
            if hidden { lanServer.stop(); remoteSummary=nil; pairingCode="" }
        }
        .onChange(of:pairingCode) { _,_ in remoteSummary=nil }
        .onChange(of:appState.lastIPhoneAddress) { _,_ in remoteSummary=nil }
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
        let sourceBook = appState.bookID
        Task {
            do {
                let summary = try await IPhoneSyncClient.fetchSummary(serverAddress: addr, pairingCode: code)
                guard sourceBook == appState.bookID && appState.canUseBook && !appState.hideAmounts && addr == appState.lastIPhoneAddress && code == pairingCode else { isBusy=false;return }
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
        let sourceBook = appState.bookID
        Task {
            do {
                let data = try await IPhoneSyncClient.pullJSON(serverAddress: addr, pairingCode: code)
                guard sourceBook == appState.bookID && appState.canUseBook && !appState.hideAmounts else { isBusy=false;return }
                try await appState.stageImport(data: data, filename: "来自 iPhone 的账本.json", fromNetwork: true)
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
        let sourceBook = appState.bookID
        Task {
            do {
                let data = try await appState.exportJSONData()
                guard sourceBook == appState.bookID && appState.canUseBook && !appState.hideAmounts else { isBusy=false;return }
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
                                            .frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                    .macHoverHighlight(cornerRadius: 6)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .macHoverHighlight(cornerRadius: 10)
                                if info.id != backups.last?.id { Divider() }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 1240)
            .padding(24)
            .frame(maxWidth: .infinity)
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
                        .disabled(!state.isLockEnabled && !BiometricLockService.available)
                    if !BiometricLockService.available { Text("请先在系统设置中启用 Mac 登录密码。").foregroundStyle(.secondary) }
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
                        Button("打开主题与自定义背景") {
                            state.selectedSection = .theme
                            state.activeSheet = nil
                        }
                        .adaptiveSecondaryButtonStyle()
                        .controlSize(.small)
                        Spacer()
                        Button("自定义总览板块顺序") { state.activeSheet = .homeLayout }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                    }
                }

                Section("本地数据") {
                    LabeledContent("账本格式", value: "ledger.json (schema 1)")
                    LabeledContent("当前记录", value: "\(state.document.transactions.count) 笔流水 · \(state.document.accounts.count) 个账户")
                    HStack {
                        Button("在访达中打开数据目录") { state.revealLedgerInFinder() }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                        Spacer()
                        Button("清空为空白账本", role: .destructive) { showResetAlert = true }
                            .macTintedButtonStyle(AppTheme.expenseColor)
                            .controlSize(.small)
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
                    .labelsHidden()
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
                    .adaptivePrimaryButtonStyle()
                    .controlSize(.small)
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
                                Text(item.budget > 0 ? "月预算 \(state.money(item.budget))" : "未设预算")
                                    .font(.caption).foregroundStyle(.secondary)
                                Button("编辑") {
                                    editCategoryTarget = MacCategoryEditTarget(isExpense: true, originalName: item.name)
                                }
                                .adaptiveSecondaryButtonStyle()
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
                                .adaptiveSecondaryButtonStyle()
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.small)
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
                .controlSize(.small)
            }
            .padding(16)
            .background(.bar)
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
