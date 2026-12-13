import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var shareFileItem: ShareFileItem?
    @State private var showResetConfirm = false
    @State private var showLocalFileImporter = false
    @State private var showLayoutEditor = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        NavigationStack {
            List {
                Section("外观与个性化") {
                    NavigationLink {
                        ThemeStudioView()
                    } label: {
                        HStack {
                            Label("软件主题与自定义背景", systemImage: "paintpalette.fill")
                            Spacer()
                            Text("\(state.themeConfig.style.code) · \(state.themeConfig.style.title)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        Haptics.light()
                        showLayoutEditor = true
                    } label: {
                        Label("自定义总览板块顺序", systemImage: "square.grid.2x2")
                    }
                }

                Section("账本与分类") {
                    NavigationLink {
                        CategoryManagementView()
                    } label: {
                        Label("收支分类、图标与预算", systemImage: "tag.fill")
                    }

                    NavigationLink {
                        TemplatesAndRecurringView()
                    } label: {
                        Label("常用模板与周期账单", systemImage: "bolt.circle.fill")
                    }

                    Toggle(isOn: Binding(
                        get: { state.document.settings.hidePing },
                        set: { state.setHidePing($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("统计中隐藏「平账」")
                            Text("不影响真实账户余额，仅在收支/预算报表中排除平账")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("导入、导出与电脑同步") {
                    Button {
                        Haptics.light()
                        showLocalFileImporter = true
                    } label: {
                        Label("从文件导入 JSON / Excel", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        exportFile(kind: .json)
                    } label: {
                        Label("导出 ledger.json 备份", systemImage: "doc.badge.arrow.up")
                    }

                    Button {
                        exportFile(kind: .xlsx)
                    } label: {
                        Label("导出无损 Excel（.xlsx）", systemImage: "tablecells.badge.ellipsis")
                    }

                    NavigationLink {
                        LanSyncView()
                    } label: {
                        Label("Wi-Fi 电脑局域网同步", systemImage: "laptopcomputer.and.iphone")
                    }
                }

                Section("隐私与数据安全") {
                    NavigationLink {
                        BackupHistoryView()
                    } label: {
                        Label("时光机本地备份", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    }

                    Toggle(isOn: $state.isLockEnabled) {
                        Label("\(BiometricLockService.biometryLabel()) 应用锁", systemImage: "faceid")
                    }
                    .onChange(of: state.isLockEnabled) { _, newValue in
                        if newValue {
                            Task {
                                let ok = await BiometricLockService.authenticate(reason: "验证身份以开启应用锁")
                                if !ok { state.isLockEnabled = false }
                            }
                        }
                    }

                    Toggle(isOn: $state.hideAmounts) {
                        Label("隐私眼模式（隐藏金额）", systemImage: "eye.slash")
                    }
                }

                Section {
                    LabeledContent("数据格式", value: "ledger.json (schema 1)")
                    LabeledContent("同步状态", value: state.saveStatusText)
                    LabeledContent("总记录数", value: "\(state.document.transactions.count) 笔流水 · \(state.document.accounts.count) 个账户")
                } header: {
                    Text("本地账本")
                } footer: {
                    Text("账本保存在系统「文件」App 的本应用目录中，100% 离线，无云端追踪。")
                }

                Section {
                    Button("清空为空白账本", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            // Presents ImportPreviewSheet cleanly even when Settings / LanSyncView is open (no double-sheet conflict!).
            .sheet(item: $state.pendingImport) { pending in
                ImportPreviewSheet(pending: pending)
            }
            .sheet(isPresented: $showLayoutEditor) {
                HomeLayoutEditorSheet()
            }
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
                        state.handleIncomingFileURL(url)
                    }
                case .failure(let error):
                    state.showToast("未选择文件：\(error.localizedDescription)", isError: true)
                }
            }
            .confirmationDialog("确定清空当前账本？", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("确认清空（先自动备份）", role: .destructive) {
                    Task { await state.resetToEmpty() }
                }
            } message: {
                Text("清空前系统会在「时光机本地备份」自动保留一份当前账本的完整副本，随时可恢复。")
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
    @State private var tab: Int = 0
    @State private var newName = ""
    @State private var newBudget = ""
    @State private var editTarget: CategoryEditTarget?

    public var body: some View {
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
                HStack {
                    TextField(tab == 0 ? "新支出分类名" : "新收入分类名", text: $newName)
                    if tab == 0 {
                        TextField("月预算", text: $newBudget)
                            .keyboardType(.decimalPad)
                            .frame(width: 80)
                            .multilineTextAlignment(.trailing)
                    }
                    Button("添加") {
                        if tab == 0 {
                            appState.addExpenseCategory(name: newName, budget: Double(newBudget) ?? 0)
                        } else {
                            appState.addIncomeCategory(name: newName)
                        }
                        newName = ""
                        newBudget = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if tab == 0 {
                Section("支出分类（点击可改名、换图标/颜色、调预算）") {
                    ForEach(appState.document.expenseCategories) { item in
                        let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: appState.document.categoryStyles)
                        Button {
                            Haptics.light()
                            editTarget = CategoryEditTarget(isExpense: true, originalName: item.name)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(vis.color.opacity(0.16)).frame(width: 34, height: 34)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(vis.color)
                                }
                                Text(item.name).foregroundStyle(.primary)
                                Spacer()
                                Text(item.budget > 0 ? "月预算 \(MoneyMath.format(item.budget))" : "未设预算")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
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
                        Button {
                            Haptics.light()
                            editTarget = CategoryEditTarget(isExpense: false, originalName: name)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(vis.color.opacity(0.16)).frame(width: 34, height: 34)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(vis.color)
                                }
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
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
        .navigationTitle("分类与视觉样式")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editTarget) { target in
            CategoryStyleEditorSheet(isExpense: target.isExpense, originalName: target.originalName)
        }
    }
}

private struct CategoryStyleEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let isExpense: Bool
    let originalName: String

    @State private var name: String = ""
    @State private var budgetText: String = ""
    @State private var selectedIcon: String = "sparkles"
    @State private var selectedHex: String = "#007aff"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        ZStack {
                            Circle()
                                .fill(Color(hex: selectedHex).opacity(0.18))
                                .frame(width: 68, height: 68)
                            Image(systemName: selectedIcon)
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(Color(hex: selectedHex))
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section("名称与预算") {
                    TextField("分类名称", text: $name)
                    if isExpense {
                        TextField("每月预算（0 表示不设）", text: $budgetText)
                            .keyboardType(.decimalPad)
                    }
                }

                Section("专属配色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(CategoryVisuals.colorChoices, id: \.self) { hex in
                            Button {
                                Haptics.selection()
                                selectedHex = hex
                            } label: {
                                ZStack {
                                    Circle().fill(Color(hex: hex)).frame(width: 30, height: 30)
                                    if selectedHex.lowercased() == hex.lowercased() {
                                        Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("专属图标") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(CategoryVisuals.iconChoices, id: \.self) { symbol in
                            let active = selectedIcon == symbol
                            Button {
                                Haptics.selection()
                                selectedIcon = symbol
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(active ? Color(hex: selectedHex) : Color.primary.opacity(0.06))
                                        .frame(width: 38, height: 38)
                                    Image(systemName: symbol)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(active ? .white : .primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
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
                if isExpense, let b = appState.document.expenseCategories.first(where: { $0.name == originalName })?.budget, b > 0 {
                    budgetText = String(format: "%.0f", b)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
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
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
