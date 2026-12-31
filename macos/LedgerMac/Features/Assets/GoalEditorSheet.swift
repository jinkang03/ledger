import SwiftUI

private enum SavingMethod: String, CaseIterable {
    case account = "跟踪一张卡", pocket = "手动分罐", total = "总目标"
}

public struct GoalEditorSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    private let existing: SavingsGoal?
    private let pocket: Pocket?
    @State private var method: SavingMethod = .account
    @State private var name = ""
    @State private var amount = ""
    @State private var monthly = ""
    @State private var date = Date()
    @State private var hasDate = false
    @State private var account = ""
    @State private var savingsOnly = true
    @State private var loaded = false
    @State private var deleting = false

    public init(existing: SavingsGoal?) {
        self.existing = existing
        self.pocket = nil
    }

    init(pocket: Pocket) {
        existing = nil
        self.pocket = pocket
    }

    private var validation: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "填写目标名称" }
        guard let target = strictNonNegativeCents(amount), target > 0,
              strictNonNegativeCents(monthly) != nil else { return "目标需大于零，金额最多两位小数" }
        if method == .account && account.isEmpty { return "选择一张卡，或改用总目标" }
        if method == .pocket && !account.isEmpty {
            let available = state.document.pocketCapacity(account: account, excluding: pocket?.id, today: state.today)
            if available < (pocket?.balanceCents(asOf: state.today) ?? 0) && account != pocket?.accountID {
                return "这张卡的可分配余额不足"
            }
        }
        return nil
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    if existing == nil && pocket == nil {
                        Picker("怎么记录", selection: $method) {
                            ForEach(SavingMethod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    if method == .total {
                        Picker("统计范围", selection: $savingsOnly) {
                            Text("专用储蓄卡合计").tag(true)
                            Text("全部账户净资产").tag(false)
                        }
                    } else {
                        Picker(method == .account ? "跟踪账户" : "资金来自", selection: $account) {
                            Text(method == .account ? "请选择" : "暂不绑定").tag("")
                            ForEach(state.document.accounts.filter { (!$0.isArchived && $0.effectiveKind != .credit) || $0.id == account }) { a in
                                Text(a.name + (a.isArchived ? "（已归档）" : "")).tag(a.id)
                            }
                        }
                    }
                } footer: {
                    switch method {
                    case .total:
                        Text(savingsOnly ? "只统计在账户设置中关闭日常消费的在用储蓄卡。每张卡只算一次。" : "直接读取净资产。各项子目标和分罐不会再次相加。")
                    case .account:
                        Text("按实际余额自动更新。转入会增加进度，转出会减少进度。")
                    case .pocket:
                        Text("把已有存款按用途划分。绑定账户后，同一张卡的所有分罐共用一份余额。")
                    }
                }
                Section("存钱计划") {
                    TextField("名称，例如旅行基金", text: $name)
                    TextField("目标金额（元）", text: $amount)
                    TextField("每月计划存入（可选）", text: $monthly)
                    Toggle("设置截止日期", isOn: $hasDate)
                    if hasDate { DatePicker("目标日期", selection: $date, displayedComponents: .date) }
                    if let validation { Text(validation).font(.caption).foregroundStyle(.secondary) }
                }
                if existing != nil || pocket != nil {
                    Button("删除此目标", role: .destructive) { deleting = true }
                }
            }
            .navigationTitle(existing == nil && pocket == nil ? "新建储蓄目标" : "编辑储蓄目标")
            
            .onAppear { initialize() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.disabled(validation != nil) }
            }
            .confirmationDialog("删除目标及其分罐记录？账户与流水会保留。", isPresented: $deleting, titleVisibility: .visible) {
                Button("确认删除", role: .destructive) {
                    if let pocket { state.deletePocket(id: pocket.id) }
                    if let existing { state.deleteGoal(id: existing.id) }
                    dismiss()
                }
            }
        }
    }

    private func initialize() {
        guard !loaded else { return }
        loaded = true
        if let existing {
            method = existing.accountId == nil ? .total : .account
            savingsOnly = existing.savingsAccountsOnly == true
            amount = showInput(MoneyMath.toCents(existing.target))
            monthly = showInput(existing.monthlyCents ?? 0)
        } else if let pocket {
            method = .pocket
            amount = showInput(pocket.target)
            monthly = showInput(pocket.monthly)
        }
        account = existing?.accountId ?? pocket?.accountID ?? ""
        name = existing?.name ?? pocket?.name ?? ""
        if let d = LedgerDate.date(from: existing?.due ?? pocket?.due ?? "") { date = d; hasDate = true }
    }

    private func save() {
        guard validation == nil else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let due = hasDate ? LedgerDate.isoString(from: date) : ""
        if method == .pocket {
            var item = pocket ?? Pocket(name: title, target: centsInput(amount), monthly: centsInput(monthly))
            item.name = title
            item.target = centsInput(amount)
            item.monthly = centsInput(monthly)
            item.accountID = account.isEmpty ? nil : account
            item.due = due
            state.upsertPocket(item)
        } else {
            var goal = SavingsGoal(id: existing?.id ?? "g-" + UUID().uuidString, name: title,
                target: MoneyMath.fromCents(centsInput(amount)), due: due,
                accountId: method == .account ? account : nil)
            goal.monthlyCents = centsInput(monthly)
            goal.savingsAccountsOnly = method == .total && savingsOnly
            state.upsertGoal(goal)
        }
        dismiss()
    }
}

struct SavingsDashboard: View {
    @Environment(AppState.self) var state
    @State private var editingPocket: Pocket?
    var body: some View {
        VStack(spacing: 14) {
            ForEach(state.document.goals.filter { $0.accountId == nil }) { goal in goalCard(goal) }
            Button("新建储蓄目标", systemImage: "plus") { state.activeSheet = .goalEditor(nil) }.adaptivePrimaryButtonStyle()
            if state.document.goals.isEmpty && state.document.plan.pockets.isEmpty {
                Text("有专用卡就自动跟踪余额，一张卡有多个用途就选手动分罐。").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(state.document.goals.filter { $0.accountId != nil }) { goal in goalCard(goal) }
            ForEach(state.document.plan.pockets) { item in
                MacCard {
                    VStack(alignment: .leading, spacing: 12) {
                        let source = item.accountID.flatMap { state.document.account(by: $0)?.name }
                        SavingsProgress(name: item.name, source: "手动分罐 · " + (source ?? "未绑定"),
                            value: item.balanceCents(asOf: state.today), target: item.target, monthly: item.monthly, due: item.due ?? "")
                        PocketActions(item: item)
                        Button("编辑分罐") { editingPocket = item }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                    }
                }
            }
        }.sheet(item: $editingPocket) { item in Group {  GoalEditorSheet(pocket: item) }.macPanel() }
    }

    private func goalCard(_ goal: SavingsGoal) -> some View {
        let current = LedgerCalculator.goalProgress(for: goal, in: state.document, asOf: state.today).current
        let label = goal.accountId.map { "自动跟踪 · " + (state.document.account(by: $0)?.name ?? "待重选") }
            ?? (goal.savingsAccountsOnly == true ? "总目标 · 专用储蓄卡合计" : "总目标 · 全部账户净资产")
        return MacCard {
            VStack(alignment: .leading, spacing: 10) {
                SavingsProgress(name: goal.name, source: label, value: MoneyMath.toCents(current),
                    target: MoneyMath.toCents(goal.target), monthly: goal.monthlyCents ?? 0, due: goal.due)
                if goal.savingsAccountsOnly == true && !state.document.activeAccounts.contains(where: { $0.savingsOnly == true }) {
                    Text("请在账户编辑中关闭储蓄卡的「用于日常消费」。").font(.footnote)
                }
                Button("编辑目标") { state.activeSheet = .goalEditor(goal) }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.small)
            }
        }
    }
}

struct SavingsProgress: View {
    @Environment(AppState.self) var state
    let name, source: String
    let value, target, monthly: Int64
    let due: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(.headline)
            Text(source).font(.caption).foregroundStyle(.secondary)
            ProgressView(value: state.hideAmounts ? 0 : min(max(0,Double(value)),Double(target)), total: max(1,Double(target)))
            LabeledContent("已存 / 目标", value: state.cash(value) + " / " + state.cash(target))
            if !state.hideAmounts {
                let gap = max(0, target - value)
                Text(gap == 0 ? "已达成" : "还差 " + state.cash(gap)).foregroundStyle(.tint)
                if monthly > 0 && gap > 0 {
                    let months = Int(ceil(Double(gap) / Double(monthly)))
                    Text("每月计划 \(state.cash(monthly)) · 预计还需 \(months) 个月").font(.subheadline)
                }
            }
            if !due.isEmpty { Text("目标日期 " + due).font(.caption) }
        }.monospacedDigit()
    }
}

private struct PocketActions: View {
    @Environment(AppState.self) var state
    let item: Pocket
    @State private var amount = ""
    var body: some View {
        if let id = item.accountID {
            let free = state.document.pocketCapacity(account: id, today: state.today)
            Text((free < 0 ? "分罐超出卡余额 " : "此卡还可分配 ") + state.cash(abs(free)))
                .font(.footnote).foregroundStyle(free < 0 ? AppTheme.warningColor : Color.secondary)
        }
        TextField("本次金额（元）", text: $amount).textFieldStyle(.roundedBorder)
        HStack(spacing: 24) {
            Button("存入") { if state.recordPocketPayment(pocketId: item.id, cents: centsInput(amount)) { amount = "" } }
            Button("取出") { if state.recordPocketPayment(pocketId: item.id, cents: -centsInput(amount)) { amount = "" } }
        }.disabled((strictNonNegativeCents(amount) ?? 0) <= 0).adaptiveSecondaryButtonStyle()
        DisclosureGroup("存取记录 · 只调整用途") {
            ForEach(item.entries.reversed()) { e in LabeledContent(e.date, value: state.cash(e.cents)) }
        }.font(.subheadline)
    }
}
