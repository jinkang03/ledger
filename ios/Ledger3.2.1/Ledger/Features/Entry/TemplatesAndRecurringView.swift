import SwiftUI

public struct TemplatesAndRecurringView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    public var showDoneButton: Bool = false

    @State private var showAddTemplate = false
    @State private var showAddRecurring = false
    @State private var editingTemplate: TransactionTemplate?
    @State private var editingRule: RecurringRule?
    @State private var pendingReenableRule: RecurringRule?
    @State private var reenableOverlaps: [ScheduleOverlapMatch] = []

    public init(showDoneButton: Bool = false) {
        self.showDoneButton = showDoneButton
    }

    private func accountDisplayName(for id: String) -> String {
        guard let acc = appState.document.account(by: id) else { return "未知账户" }
        return acc.isArchived ? "\(acc.name)(已归档)" : acc.name
    }

    public var body: some View {
        let accent = appState.accentColor(for: colorScheme)
        List {
            Section {
                if appState.document.templates.isEmpty {
                    Text("在记账抽屉右上角点星标，或点击下方按钮添加常用模板（例如 午餐、加油、咖啡）。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.document.templates) { tpl in
                        let vis = CategoryVisuals.resolve(category: tpl.category, type: tpl.type, customStyles: appState.document.categoryStyles)
                        let iconColor = vis.displayColor(for: colorScheme)
                        let rowLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                            : AnyLayout(HStackLayout(spacing: 12))
                        Button {
                            Haptics.selection()
                            editingTemplate = tpl
                        } label: {
                            HStack(spacing: 12) {
                                if typeSize < .xxLarge {
                                    ZStack {
                                        Circle()
                                            .fill(iconColor.opacity(0.14))
                                            .frame(width: 34, height: 34)
                                        Image(systemName: vis.icon)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(iconColor)
                                    }
                                }
                                rowLayout {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(tpl.title)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                                        let accText = tpl.type == .transfer
                                            ? "\(accountDisplayName(for: tpl.accountId)) → \(tpl.toAccountId.map(accountDisplayName) ?? "未指定")"
                                            : accountDisplayName(for: tpl.accountId)
                                        Text("\(tpl.type.title) · \(tpl.category) · \(accText)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(typeSize >= .xxLarge ? 3 : 1)
                                    }
                                    if typeSize < .xxLarge { Spacer(minLength: 6) }
                                    if let amt = tpl.amount {
                                        Text(MoneyMath.format(amt, hidden: appState.hideAmounts))
                                            .font(.subheadline.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                    }
                                }
                                if typeSize >= .xxLarge { Spacer(minLength: 4) }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                appState.deleteTemplate(id: tpl.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                Button {
                    showAddTemplate = true
                } label: {
                    Label("新增常用模板", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("常用记账模板")
            }

            Section {
                let existingOverlaps = ScheduleOverlapDetector.existingLoanRecurringOverlaps(in: appState.document, asOf: appState.today)
                if !existingOverlaps.isEmpty {
                    ForEach(existingOverlaps.indices, id: \.self) { idx in
                        let hit = existingOverlaps[idx]
                        VStack(alignment: .leading, spacing: 3) {
                            Label("检测到与贷款计划重叠（建议人工核对）", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.warningColor)
                            Text(appState.hideAmounts
                                 ? "固定账单与贷款计划在 \(hit.date) 同账户同金额重叠，建议暂停其中一项以免重复预留。"
                                 : "固定账单「\(hit.rule.title)」与贷款「\(hit.loan.name)」在 \(hit.date) 同账户同金额（\(appState.cash(hit.cents))）重叠，建议暂停固定账单。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if appState.document.recurringRules.isEmpty {
                    Text("设置每月固定的工资、房租、宽带费等规则，到期会在总览「账单日程」中提醒你核对并入账。已在「资产 → 贷款」设置的月供会自动出现在账单日程，无需在此重复添加。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.document.recurringRules) { rule in
                        let accText = rule.type == .transfer
                            ? "\(accountDisplayName(for: rule.accountId)) → \(rule.toAccountId.map(accountDisplayName) ?? "未指定")"
                            : accountDisplayName(for: rule.accountId)
                        let invalidAccount = !appState.document.validAccounts(rule.accountId, rule.toAccountId, rule.type)
                        let vis = CategoryVisuals.resolve(category: rule.category, type: rule.type, customStyles: appState.document.categoryStyles)
                        let iconColor = vis.displayColor(for: colorScheme)
                        let titleBadgeLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 6))
                        HStack(spacing: 10) {
                            Button {
                                Haptics.selection()
                                editingRule = rule
                            } label: {
                                HStack(spacing: 12) {
                                    if typeSize < .xxLarge {
                                        ZStack {
                                            Circle()
                                                .fill(iconColor.opacity(0.14))
                                                .frame(width: 34, height: 34)
                                            Image(systemName: vis.icon)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(iconColor)
                                        }
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        titleBadgeLayout {
                                            Text(rule.title)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                                            HStack(spacing: 5) {
                                                Text("每月 \(rule.dayOfMonth) 日")
                                                    .font(.caption2.weight(.semibold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(accent)
                                                    .lineLimit(1)
                                                    .fixedSize(horizontal: true, vertical: false)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(accent.opacity(0.14), in: Capsule())
                                                if !rule.enabled {
                                                    Text("已暂停")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                        .fixedSize(horizontal: true, vertical: false)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                                }
                                            }
                                        }
                                        Text("\(rule.type.title) · \(rule.category) · \(MoneyMath.format(rule.amount, hidden: appState.hideAmounts))")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                                        Text(invalidAccount ? "\(accText)（需重选活跃账户）" : accText)
                                            .font(.caption2)
                                            .foregroundStyle(invalidAccount ? AppTheme.expenseColor : .secondary)
                                            .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { newVal in
                                    var updated = rule
                                    updated.enabled = newVal
                                    if !rule.enabled && newVal {
                                        let hits = ScheduleOverlapDetector.overlapsForRecurring(updated, in: appState.document, asOf: appState.today)
                                        if !hits.isEmpty {
                                            pendingReenableRule = updated
                                            reenableOverlaps = hits
                                            return
                                        }
                                    }
                                    appState.upsertRecurringRule(updated)
                                }
                            ))
                            .labelsHidden()
                            .accessibilityLabel(rule.title)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                appState.deleteRecurringRule(id: rule.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                Button {
                    showAddRecurring = true
                } label: {
                    Label("新增月度固定账单", systemImage: "calendar.badge.plus")
                }
            } header: {
                Text("月度固定账单提醒")
            } footer: {
                Text("点击任意模板或固定账单可编辑金额、日期或切换活跃账户。已在「贷款与分期」登记的月供会自动进入账单日程，无需重复添加。")
            }
        }
        .alert("恢复启用前检测到疑似重叠", isPresented: Binding(get: { pendingReenableRule != nil }, set: { if !$0 { pendingReenableRule = nil; reenableOverlaps = [] } })) {
            if reenableOverlaps.first?.source == .loan {
                Button("去资产页查看贷款") {
                    pendingReenableRule = nil
                    reenableOverlaps = []
                    appState.selectedAssetsSegment = .accounts
                    appState.selectedTab = .assets
                    dismiss()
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
        .navigationTitle("模板与周期账单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .ledgerToastOverlay()
        .sheet(isPresented: $showAddTemplate) {
            AddTemplateSheet(existing: nil)
        }
        .sheet(item: $editingTemplate) { tpl in
            AddTemplateSheet(existing: tpl)
        }
        .sheet(isPresented: $showAddRecurring) {
            AddRecurringRuleSheet(existing: nil)
        }
        .sheet(item: $editingRule) { rule in
            AddRecurringRuleSheet(existing: rule)
        }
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
                        .keyboardType(.decimalPad)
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "新增模板" : "编辑模板")
            .navigationBarTitleDisplayMode(.inline)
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
                    .fontWeight(.semibold)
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
                        .keyboardType(.decimalPad)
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
                    if amountInvalid {
                        Text("请输入大于 0 的有效金额")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    Text("已在「资产 → 贷款与分期」设置的月供会自动出现在账单日程并计算预留，无需在此重复添加。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "新增固定账单" : "编辑固定账单")
            .navigationBarTitleDisplayMode(.inline)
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
                    .fontWeight(.semibold)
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
