import SwiftUI

public struct MacTemplatesView: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @State private var showAddTemplate = false
    @State private var showAddRecurring = false

    @State private var editingTemplate: TransactionTemplate?
    @State private var editingRule: RecurringRule?
    @State private var pendingReenableRule: RecurringRule?
    @State private var reenableOverlaps: [ScheduleOverlapMatch] = []

    @State private var deletingTemplate: TransactionTemplate?
    @State private var deletingRule: RecurringRule?

    public init() {}

    private func accountDisplayName(for id: String) -> String {
        guard let acc = appState.document.account(by: id) else { return "未知账户" }
        return acc.isArchived ? "\(acc.name)(已归档)" : acc.name
    }



    public var body: some View {
        let accent = appState.accentColor(for: colorScheme)
        ScrollView {
            HStack(alignment: .top, spacing: 18) {
                MacCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("常用记账模板", systemImage: "bolt.circle.fill").font(.headline)
                            Spacer()
                            Button("新增模板") { showAddTemplate = true }
                                .adaptivePrimaryButtonStyle()
                                .controlSize(.small)
                        }

                        if appState.document.templates.isEmpty {
                            Text("保存高频记账项为模板（例如午餐、加油），记账时可一键填入。")
                                .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                        } else {
                            ForEach(appState.document.templates) { tpl in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tpl.title).font(.subheadline.weight(.semibold))
                                        Text("\(tpl.type.title) · \(tpl.category) · \(appState.document.account(by: tpl.accountId)?.name ?? "账户")")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let amt = tpl.amount {
                                        Text(appState.money(amt)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                    }
                                    Button { editingTemplate = tpl } label: {
                                        Image(systemName: "pencil").frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                    .macHoverHighlight(cornerRadius: 6)
                                    .help(appState.hideAmounts ? "请先显示金额再编辑" : "编辑模板")
                                    .disabled(appState.hideAmounts)
                                    Button(role: .destructive) {
                                        deletingTemplate = tpl
                                    } label: {
                                        Image(systemName: "trash").frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                    .macHoverHighlight(cornerRadius: 6)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .macHoverHighlight(cornerRadius: 10)
                                if tpl.id != appState.document.templates.last?.id { Divider() }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .top)

                MacCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("月度固定账单提醒", systemImage: "calendar.badge.clock").font(.headline)
                            Spacer()
                            Button("新增规则") { showAddRecurring = true }
                                .adaptivePrimaryButtonStyle()
                                .controlSize(.small)
                        }

                        let overlaps = ScheduleOverlapDetector.existingLoanRecurringOverlaps(in: appState.document, asOf: appState.today)
                        if !overlaps.isEmpty {
                            Label("发现 \(overlaps.count) 处固定账单与贷款还款安排重叠，请核对以免重复预留。", systemImage:"exclamationmark.triangle")
                                .font(.callout).foregroundStyle(AppTheme.warningColor)
                        }
                        if appState.document.recurringRules.isEmpty {
                            Text("配置每月固定的工资或月供规则，到期后可从「账单日程」核对入账。")
                                .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                        } else {
                            ForEach(appState.document.recurringRules) { rule in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(rule.title).font(.subheadline.weight(.semibold))
                                            Text("每月 \(rule.dayOfMonth) 日")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(accent)
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(accent.opacity(0.14), in: Capsule())
                                        }
                                        Text("\(rule.type.title) · \(rule.category) · \(appState.money(rule.amount))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { rule.enabled },
                                        set: { val in
                                            var r = rule
                                            r.enabled = val
                                            if val {
                                                let hits = ScheduleOverlapDetector.overlapsForRecurring(r, in:appState.document, asOf:appState.today)
                                                if !hits.isEmpty {
                                                    reenableOverlaps = hits
                                                    pendingReenableRule = r
                                                    return
                                                }
                                            }
                                            appState.upsertRecurringRule(r)
                                        }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    Button { editingRule = rule } label: {
                                        Image(systemName: "pencil").frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                    .macHoverHighlight(cornerRadius: 6)
                                    .help(appState.hideAmounts ? "请先显示金额再编辑" : "编辑固定账单")
                                    .disabled(appState.hideAmounts)
                                    Button(role: .destructive) {
                                        deletingRule = rule
                                    } label: {
                                        Image(systemName: "trash").frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                    .macHoverHighlight(cornerRadius: 6)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .macHoverHighlight(cornerRadius: 10)
                                if rule.id != appState.document.recurringRules.last?.id { Divider() }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .frame(maxWidth: 1240)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .alert("恢复启用前检测到疑似重叠", isPresented: Binding(get: { pendingReenableRule != nil }, set: { if !$0 { pendingReenableRule = nil; reenableOverlaps = [] } })) {
            if reenableOverlaps.first?.source == .loan {
                Button("去资产页查看贷款") {
                    pendingReenableRule = nil
                    reenableOverlaps = []
                    appState.selectedAssetsSegment = .accounts
                    appState.selectedTab = .assets
                    appState.activeSheet = nil
                }
            }
            Button("保持暂停", role: .cancel) {
                pendingReenableRule = nil
                reenableOverlaps = []
            }
            Button("确为两笔，继续启用") {
                if let rule = pendingReenableRule {
                    appState.upsertRecurringRule(rule)
                }
                pendingReenableRule = nil
                reenableOverlaps = []
            }
        } message: {
            if let hit = reenableOverlaps.first {
                let accName = accountDisplayName(for: hit.accountId)
                let info = appState.hideAmounts
                    ? "\(hit.source.rawValue)在 \(hit.overlapDate) 与此规则同账户同金额重叠。"
                    : "\(hit.source.rawValue)「\(hit.title)」在 \(hit.overlapDate)（账户：\(accName)，金额：\(appState.cash(hit.cents))）与此规则重叠。"
                Text("\(info)同时启用会产生两份账单日程、两份预留与两份提醒。")
            }
        }
        .sheet(isPresented:$showAddTemplate) { AddTemplateSheet(existing:nil).macPanel() }
        .sheet(isPresented:$showAddRecurring) { AddRecurringRuleSheet(existing:nil).macPanel() }
        .sheet(item:$editingTemplate) { AddTemplateSheet(existing:$0).macPanel() }
        .sheet(item:$editingRule) { AddRecurringRuleSheet(existing:$0).macPanel() }
        .alert("删除这个模板？", isPresented:Binding(get:{deletingTemplate != nil},set:{if !$0 { deletingTemplate=nil }}), presenting:deletingTemplate) { template in
            Button("删除", role:.destructive) { appState.deleteTemplate(id:template.id) }
            Button("取消", role:.cancel) {}
        }
        .alert("删除这条固定账单？", isPresented:Binding(get:{deletingRule != nil},set:{if !$0 { deletingRule=nil }}), presenting:deletingRule) { rule in
            Button("删除", role:.destructive) { appState.deleteRecurringRule(id:rule.id) }
            Button("取消", role:.cancel) {}
        } message: { _ in Text("已记录的流水会保留。如需暂时停用，可直接关闭右侧开关。") }
    }
}

private struct AddTemplateSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let existing: TransactionTemplate?

    @State private var title: String
    @State private var type: TransactionType
    @State private var category: String
    @State private var accountId: String
    @State private var toAccountId: String
    @State private var amountText: String
    @State private var note: String

    init(existing: TransactionTemplate?) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _type = State(initialValue: existing?.type ?? .expense)
        _category = State(initialValue: existing?.category ?? "")
        _accountId = State(initialValue: existing?.accountId ?? "")
        _toAccountId = State(initialValue: existing?.toAccountId ?? "")
        if let amt = existing?.amount, amt > 0 {
            let cents = MoneyMath.toCents(amt)
            _amountText = State(initialValue: cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", amt))
        } else {
            _amountText = State(initialValue: "")
        }
        _note = State(initialValue: existing?.note ?? "")
    }

    private var amountInvalid: Bool {
        let trimmed = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && MoneyMath.parseAmount(trimmed) == nil
    }

    private var sameTransferAccount: Bool {
        type == .transfer && !accountId.isEmpty && accountId == toAccountId
    }

    private var accountInvalid: Bool {
        !appState.document.validAccounts(accountId, toAccountId, type)
    }

    var body: some View {
        let activeAccounts = appState.document.activeAccounts
        let pickerAccounts: [Account] = {
            var list = activeAccounts
            for id in [accountId, toAccountId] where !id.isEmpty && !list.contains(where: { $0.id == id }) {
                if let archived = appState.document.account(by: id) { list.append(archived) }
            }
            return list
        }()
        let baseCategories = LedgerCalculator.frequentCategories(for: type, in: appState.document)
        let categories = (!category.isEmpty && !baseCategories.contains(category)) ? ([category] + baseCategories) : baseCategories

        NavigationStack {
            Form {
                Section("模板信息") {
                    TextField("模板名称（例如 咖啡、地铁、加油）", text: $title)
                    Picker("类型", selection: $type) {
                        ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if type != .transfer {
                        Picker("分类", selection: $category) {
                            ForEach(categories, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Picker(type == .transfer ? "转出账户" : "账户", selection: $accountId) {
                        ForEach(pickerAccounts) { acc in
                            Text(acc.isArchived ? "\(acc.name)(已归档)" : acc.name).tag(acc.id)
                        }
                    }
                    if type == .transfer {
                        Picker("转入账户", selection: $toAccountId) {
                            ForEach(pickerAccounts) { acc in
                                Text(acc.isArchived ? "\(acc.name)(已归档)" : acc.name).tag(acc.id)
                            }
                        }
                    }
                    TextField("默认金额（可留空）", text: $amountText)
                    TextField("默认备注（可选）", text: $note)
                    if sameTransferAccount {
                        Text("转出和转入不能是同一个账户")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    } else if accountInvalid {
                        Text("请选择有效的活跃账户（已归档账户不可用于新模板）")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    if amountInvalid {
                        Text("请输入大于 0 的有效金额，或留空")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                }
            }
            .navigationTitle(existing == nil ? "新增模板" : "编辑模板")
            .onAppear {
                if category.isEmpty { category = categories.first ?? (type == .transfer ? "账户转账" : "") }
                if accountId.isEmpty { accountId = activeAccounts.first?.id ?? "" }
                if toAccountId.isEmpty { toAccountId = activeAccounts.first(where: { $0.id != accountId })?.id ?? "" }
            }
            .onChange(of: type) { _, newType in
                let list = LedgerCalculator.frequentCategories(for: newType, in: appState.document)
                category = list.first ?? (newType == .transfer ? "账户转账" : "")
                if newType == .transfer && (toAccountId.isEmpty || toAccountId == accountId) {
                    toAccountId = activeAccounts.first(where: { $0.id != accountId })?.id ?? ""
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let resolvedCategory = type == .transfer ? (category.isEmpty ? "账户转账" : category) : category
                        let trimmedAmt = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let tpl = TransactionTemplate(
                            id: existing?.id ?? ("tpl-" + UUID().uuidString.lowercased()),
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            type: type,
                            category: resolvedCategory,
                            accountId: accountId,
                            toAccountId: type == .transfer ? toAccountId : nil,
                            amount: trimmedAmt.isEmpty ? nil : MoneyMath.parseAmount(trimmedAmt),
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        appState.upsertTemplate(tpl)
                        dismiss()
                    }
                    .disabled(
                        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (type != .transfer && category.isEmpty)
                        || amountInvalid
                        || accountInvalid
                    )
                }
            }
        }
    }
}

private struct AddRecurringRuleSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let existing: RecurringRule?

    @State private var title: String
    @State private var dayOfMonth: Int
    @State private var type: TransactionType
    @State private var category: String
    @State private var accountId: String
    @State private var toAccountId: String
    @State private var amountText: String
    @State private var note: String
    @State private var pendingRule: RecurringRule?
    @State private var overlapMatches: [ScheduleOverlapMatch] = []

    init(existing: RecurringRule?) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _dayOfMonth = State(initialValue: existing?.dayOfMonth ?? 15)
        _type = State(initialValue: existing?.type ?? .expense)
        _category = State(initialValue: existing?.category ?? "")
        _accountId = State(initialValue: existing?.accountId ?? "")
        _toAccountId = State(initialValue: existing?.toAccountId ?? "")
        if let amt = existing?.amount, amt > 0 {
            let cents = MoneyMath.toCents(amt)
            _amountText = State(initialValue: cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", amt))
        } else {
            _amountText = State(initialValue: "")
        }
        _note = State(initialValue: existing?.note ?? "")
    }

    private var sameTransferAccount: Bool {
        type == .transfer && !accountId.isEmpty && accountId == toAccountId
    }

    private var accountInvalid: Bool {
        !appState.document.validAccounts(accountId, toAccountId, type)
    }

    var body: some View {
        let activeAccounts = appState.document.activeAccounts
        let pickerAccounts: [Account] = {
            var list = activeAccounts
            for id in [accountId, toAccountId] where !id.isEmpty && !list.contains(where: { $0.id == id }) {
                if let archived = appState.document.account(by: id) { list.append(archived) }
            }
            return list
        }()
        let baseCategories = LedgerCalculator.frequentCategories(for: type, in: appState.document)
        let categories = (!category.isEmpty && !baseCategories.contains(category)) ? ([category] + baseCategories) : baseCategories

        NavigationStack {
            Form {
                Section("周期规则") {
                    TextField("名称（例如 房租、宽带费、发工资）", text: $title)
                    Stepper("每月 \(dayOfMonth) 日提醒", value: $dayOfMonth, in: 1...31)
                    Picker("类型", selection: $type) {
                        ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if type != .transfer {
                        Picker("分类", selection: $category) {
                            ForEach(categories, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Picker(type == .transfer ? "转出账户" : "账户", selection: $accountId) {
                        ForEach(pickerAccounts) { acc in
                            Text(acc.isArchived ? "\(acc.name)(已归档)" : acc.name).tag(acc.id)
                        }
                    }
                    if type == .transfer {
                        Picker("转入账户", selection: $toAccountId) {
                            ForEach(pickerAccounts) { acc in
                                Text(acc.isArchived ? "\(acc.name)(已归档)" : acc.name).tag(acc.id)
                            }
                        }
                    }
                    TextField("固定金额（元）", text: $amountText)
                    TextField("备注（可选）", text: $note)
                    if sameTransferAccount {
                        Text("转出和转入不能是同一个账户")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    } else if accountInvalid {
                        Text("请选择有效的活跃账户（已归档账户无法执行固定入账）")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    Text("已在「资产 → 贷款与分期」设置的月供会自动出现在账单日程并计算预留，无需在此重复添加。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(existing == nil ? "新增固定账单" : "编辑固定账单")
            .onAppear {
                if category.isEmpty { category = categories.first ?? (type == .transfer ? "账户转账" : "") }
                if accountId.isEmpty { accountId = activeAccounts.first?.id ?? "" }
                if toAccountId.isEmpty { toAccountId = activeAccounts.first(where: { $0.id != accountId })?.id ?? "" }
            }
            .onChange(of: type) { _, newType in
                let list = LedgerCalculator.frequentCategories(for: newType, in: appState.document)
                category = list.first ?? (newType == .transfer ? "账户转账" : "")
                if newType == .transfer && (toAccountId.isEmpty || toAccountId == accountId) {
                    toAccountId = activeAccounts.first(where: { $0.id != accountId })?.id ?? ""
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let amount = MoneyMath.parseAmount(amountText) else { return }
                        let resolvedCategory = type == .transfer ? (category.isEmpty ? "账户转账" : category) : category
                        var rule = RecurringRule(
                            id: existing?.id ?? ("rec-" + UUID().uuidString.lowercased()),
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            dayOfMonth: dayOfMonth,
                            type: type,
                            category: resolvedCategory,
                            accountId: accountId,
                            toAccountId: type == .transfer ? toAccountId : nil,
                            amount: amount,
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                            enabled: existing?.enabled ?? true,
                            lastHandledMonth: existing?.lastHandledMonth,
                            createdMonth: existing?.createdMonth ?? LedgerDate.yearMonth(of: appState.today),
                            periodStates: existing?.periodStates
                        )
                        rule.pausedFromMonth = existing?.pausedFromMonth
                        let hits = ScheduleOverlapDetector.overlapsForRecurring(rule, in: appState.document, asOf: appState.today)
                        if !hits.isEmpty {
                            pendingRule = rule
                            overlapMatches = hits
                        } else {
                            appState.upsertRecurringRule(rule)
                            dismiss()
                        }
                    }
                    .disabled(
                        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (type != .transfer && category.isEmpty)
                        || MoneyMath.parseAmount(amountText) == nil
                        || accountInvalid
                    )
                }
            }
            .alert("检测到疑似重复安排", isPresented: Binding(get: { pendingRule != nil }, set: { if !$0 { pendingRule = nil; overlapMatches = [] } })) {
                if overlapMatches.first?.source == .loan {
                    Button("去资产页查看贷款") {
                        pendingRule = nil
                        overlapMatches = []
                        appState.selectedAssetsSegment = .accounts
                        appState.selectedTab = .assets
                        appState.activeSheet = nil
                        dismiss()
                    }
                }
                Button("返回修改", role: .cancel) {
                    pendingRule = nil
                    overlapMatches = []
                }
                Button("确为两笔，继续保存") {
                    if let rule = pendingRule {
                        appState.upsertRecurringRule(rule)
                        pendingRule = nil
                        overlapMatches = []
                        dismiss()
                    }
                }
            } message: {
                if let hit = overlapMatches.first {
                    let accName = appState.document.account(by: hit.accountId)?.name ?? "同一账户"
                    let info = appState.hideAmounts
                        ? "\(hit.source.rawValue)在 \(hit.overlapDate) 与此固定账单同账户同金额重叠。"
                        : "\(hit.source.rawValue)「\(hit.title)」在 \(hit.overlapDate)（账户：\(accName)，金额：\(appState.cash(hit.cents))）与此固定账单重叠。"
                    Text("\(info)同时保留两笔会产生两份预留与两份提醒。")
                }
            }
        }
    }
}
