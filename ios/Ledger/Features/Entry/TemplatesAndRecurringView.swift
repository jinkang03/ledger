import SwiftUI

public struct TemplatesAndRecurringView: View {
    @Environment(AppState.self) private var appState
    @State private var showAddTemplate = false
    @State private var showAddRecurring = false

    public init() {}

    public var body: some View {
        List {
            Section {
                if appState.document.templates.isEmpty {
                    Text("在记账抽屉右上角点星标，或点击下方按钮添加常用模板（例如 午餐、加油、咖啡）。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.document.templates) { tpl in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tpl.title)
                                    .font(.body.weight(.semibold))
                                Text("\(tpl.type.title) · \(tpl.category) · \(appState.document.account(by: tpl.accountId)?.name ?? "账户")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let amt = tpl.amount {
                                Text(MoneyMath.format(amt))
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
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
                if appState.document.recurringRules.isEmpty {
                    Text("设置每月固定的工资或月供规则，到期会在总览页顶部提醒你一键确认入账。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.document.recurringRules) { rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(rule.title)
                                        .font(.body.weight(.semibold))
                                    Text("每月 \(rule.dayOfMonth) 日")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                }
                                Text("\(rule.type.title) · \(rule.category) · \(MoneyMath.format(rule.amount))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { newVal in
                                    var updated = rule
                                    updated.enabled = newVal
                                    appState.upsertRecurringRule(updated)
                                }
                            ))
                            .labelsHidden()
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
            }
        }
        .navigationTitle("模板与周期账单")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddTemplate) {
            AddTemplateSheet()
        }
        .sheet(isPresented: $showAddRecurring) {
            AddRecurringRuleSheet()
        }
    }
}

private struct AddTemplateSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var type: TransactionType = .expense
    @State private var category = ""
    @State private var accountId = ""
    @State private var toAccountId = ""
    @State private var amountText = ""
    @State private var note = ""

    var body: some View {
        let accounts = appState.document.activeAccounts
        let categories = LedgerCalculator.frequentCategories(for: type, in: appState.document)

        NavigationStack {
            Form {
                Section("模板信息") {
                    TextField("模板名称（例如 加油、月供）", text: $title)
                    Picker("类型", selection: $type) {
                        ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("分类", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0).tag($0) }
                    }
                    Picker(type == .transfer ? "转出账户" : "账户", selection: $accountId) {
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                    if type == .transfer {
                        Picker("转入账户", selection: $toAccountId) {
                            ForEach(accounts) { Text($0.name).tag($0.id) }
                        }
                    }
                    TextField("默认金额（可留空）", text: $amountText)
                        .keyboardType(.decimalPad)
                    TextField("默认备注（可选）", text: $note)
                }
            }
            .navigationTitle("新增模板")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if category.isEmpty { category = categories.first ?? "" }
                if accountId.isEmpty { accountId = accounts.first?.id ?? "" }
                if toAccountId.isEmpty { toAccountId = accounts.dropFirst().first?.id ?? "" }
            }
            .onChange(of: type) { _, newType in
                category = LedgerCalculator.frequentCategories(for: newType, in: appState.document).first ?? ""
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let tpl = TransactionTemplate(
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            type: type,
                            category: category,
                            accountId: accountId,
                            toAccountId: type == .transfer ? toAccountId : nil,
                            amount: MoneyMath.parseAmount(amountText),
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        appState.upsertTemplate(tpl)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || accountId.isEmpty)
                }
            }
        }
    }
}

private struct AddRecurringRuleSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var dayOfMonth = 15
    @State private var type: TransactionType = .expense
    @State private var category = ""
    @State private var accountId = ""
    @State private var toAccountId = ""
    @State private var amountText = ""
    @State private var note = ""

    var body: some View {
        let accounts = appState.document.activeAccounts
        let categories = LedgerCalculator.frequentCategories(for: type, in: appState.document)

        NavigationStack {
            Form {
                Section("周期规则") {
                    TextField("名称（例如 车贷月供、发工资）", text: $title)
                    Stepper("每月 \(dayOfMonth) 日提醒", value: $dayOfMonth, in: 1...31)
                    Picker("类型", selection: $type) {
                        ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("分类", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0).tag($0) }
                    }
                    Picker(type == .transfer ? "转出账户" : "账户", selection: $accountId) {
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                    if type == .transfer {
                        Picker("转入账户", selection: $toAccountId) {
                            ForEach(accounts) { Text($0.name).tag($0.id) }
                        }
                    }
                    TextField("固定金额（元）", text: $amountText)
                        .keyboardType(.decimalPad)
                    TextField("备注（可选）", text: $note)
                }
            }
            .navigationTitle("新增固定账单")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if category.isEmpty { category = categories.first ?? "" }
                if accountId.isEmpty { accountId = accounts.first?.id ?? "" }
                if toAccountId.isEmpty { toAccountId = accounts.dropFirst().first?.id ?? "" }
            }
            .onChange(of: type) { _, newType in
                category = LedgerCalculator.frequentCategories(for: newType, in: appState.document).first ?? ""
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let amount = MoneyMath.parseAmount(amountText) else { return }
                        let rule = RecurringRule(
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            dayOfMonth: dayOfMonth,
                            type: type,
                            category: category,
                            accountId: accountId,
                            toAccountId: type == .transfer ? toAccountId : nil,
                            amount: amount,
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        appState.upsertRecurringRule(rule)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || MoneyMath.parseAmount(amountText) == nil || accountId.isEmpty)
                }
            }
        }
    }
}
