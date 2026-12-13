import SwiftUI

public struct MacTemplatesView: View {
    @Environment(MacAppState.self) private var appState
    @State private var showAddTemplate = false
    @State private var showAddRecurring = false

    public init() {}

    public var body: some View {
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
                                        Text(MoneyMath.format(amt)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                    }
                                    Button(role: .destructive) {
                                        appState.deleteTemplate(id: tpl.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                if tpl.id != appState.document.templates.last?.id { Divider() }
                            }
                        }
                    }
                }

                MacCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("月度固定账单提醒", systemImage: "calendar.badge.clock").font(.headline)
                            Spacer()
                            Button("新增规则") { showAddRecurring = true }
                                .adaptivePrimaryButtonStyle()
                                .controlSize(.small)
                        }

                        if appState.document.recurringRules.isEmpty {
                            Text("配置每月固定的工资或月供规则，到期后总览顶部将提示一键入账。")
                                .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                        } else {
                            ForEach(appState.document.recurringRules) { rule in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(rule.title).font(.subheadline.weight(.semibold))
                                            Text("每月 \(rule.dayOfMonth) 日")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                        }
                                        Text("\(rule.type.title) · \(rule.category) · \(MoneyMath.format(rule.amount))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { rule.enabled },
                                        set: { val in
                                            var r = rule
                                            r.enabled = val
                                            appState.upsertRecurringRule(r)
                                        }
                                    ))
                                    .labelsHidden()
                                    Button(role: .destructive) {
                                        appState.deleteRecurringRule(id: rule.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                if rule.id != appState.document.recurringRules.last?.id { Divider() }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .sheet(isPresented: $showAddTemplate) { MacAddTemplateSheet() }
        .sheet(isPresented: $showAddRecurring) { MacAddRecurringSheet() }
    }
}

private struct MacAddTemplateSheet: View {
    @Environment(MacAppState.self) private var appState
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

        VStack(spacing: 0) {
            HStack {
                Text("新增常用模板").font(.headline)
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    appState.upsertTemplate(TransactionTemplate(
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        type: type,
                        category: category,
                        accountId: accountId,
                        toAccountId: type == .transfer ? toAccountId : nil,
                        amount: MoneyMath.parseAmount(amountText),
                        note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                    ))
                    dismiss()
                }
                .adaptivePrimaryButtonStyle()
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || accountId.isEmpty)
            }
            .padding(16)
            Divider()
            Form {
                TextField("模板名称", text: $title)
                Picker("类型", selection: $type) { ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("分类", selection: $category) { ForEach(categories, id: \.self) { Text($0).tag($0) } }
                Picker(type == .transfer ? "转出账户" : "账户", selection: $accountId) { ForEach(accounts) { Text($0.name).tag($0.id) } }
                if type == .transfer {
                    Picker("转入账户", selection: $toAccountId) { ForEach(accounts) { Text($0.name).tag($0.id) } }
                }
                TextField("默认金额（可留空）", text: $amountText)
                TextField("默认备注（可选）", text: $note)
            }
            .formStyle(.grouped)
        }
        .frame(width: 420, height: 380)
        .onAppear {
            if category.isEmpty { category = categories.first ?? "" }
            if accountId.isEmpty { accountId = accounts.first?.id ?? "" }
            if toAccountId.isEmpty { toAccountId = accounts.dropFirst().first?.id ?? "" }
        }
        .onChange(of: type) { _, t in
            category = LedgerCalculator.frequentCategories(for: t, in: appState.document).first ?? ""
        }
    }
}

private struct MacAddRecurringSheet: View {
    @Environment(MacAppState.self) private var appState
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

        VStack(spacing: 0) {
            HStack {
                Text("新增月度固定账单").font(.headline)
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    guard let amt = MoneyMath.parseAmount(amountText) else { return }
                    appState.upsertRecurringRule(RecurringRule(
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        dayOfMonth: dayOfMonth,
                        type: type,
                        category: category,
                        accountId: accountId,
                        toAccountId: type == .transfer ? toAccountId : nil,
                        amount: amt,
                        note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                    ))
                    dismiss()
                }
                .adaptivePrimaryButtonStyle()
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || MoneyMath.parseAmount(amountText) == nil || accountId.isEmpty)
            }
            .padding(16)
            Divider()
            Form {
                TextField("名称（如车贷月供、工资）", text: $title)
                Stepper("每月 \(dayOfMonth) 日提醒", value: $dayOfMonth, in: 1...31)
                Picker("类型", selection: $type) { ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("分类", selection: $category) { ForEach(categories, id: \.self) { Text($0).tag($0) } }
                Picker(type == .transfer ? "转出账户" : "账户", selection: $accountId) { ForEach(accounts) { Text($0.name).tag($0.id) } }
                if type == .transfer {
                    Picker("转入账户", selection: $toAccountId) { ForEach(accounts) { Text($0.name).tag($0.id) } }
                }
                TextField("固定金额（元）", text: $amountText)
                TextField("备注（可选）", text: $note)
            }
            .formStyle(.grouped)
        }
        .frame(width: 420, height: 420)
        .onAppear {
            if category.isEmpty { category = categories.first ?? "" }
            if accountId.isEmpty { accountId = accounts.first?.id ?? "" }
            if toAccountId.isEmpty { toAccountId = accounts.dropFirst().first?.id ?? "" }
        }
        .onChange(of: type) { _, t in
            category = LedgerCalculator.frequentCategories(for: t, in: appState.document).first ?? ""
        }
    }
}
