import SwiftUI

struct IncomePlanner: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let income: Transaction
    var useLast = false
    var onSaved: (() -> Void)? = nil
    @State private var lines: [SplitLine] = []
    @State private var previous: [Allocation] = []
    @State private var loaded = false
    @State private var saveTemplate = false
    @State private var templateName = ""
    @State private var applied = ""
    @State private var failure = ""
    @State private var busy = false
    @State private var showDelete = false
    @State private var overwrite = false
    @State private var revealed = false

    private var amount: Int64 { MoneyMath.toCents(income.amount) }
    private var preview: SplitPreview { SplitPreview(lines: lines, income: amount) }
    private var schemes: [(name: String, rules: [Distribution])] { state.document.savedSchemes }
    private var trimmed: String { templateName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var masked: Bool { state.hideAmounts && !revealed }
    private var prior: [Distribution] { state.document.previousSplit(for: income, today: state.today) }
    private func display(_ cents: Int64) -> String { MoneyMath.format(MoneyMath.fromCents(cents), hidden: masked) }

    var body: some View {
        let calculation = preview
        Form {
            Section {
                LabeledContent(income.category + " · " + income.date, value: display(amount))
                    .monospacedDigit()
                LabeledContent("收款账户", value: state.document.account(by: income.accountId)?.name ?? "原账户")
                if masked {
                    Button("显示本次分配金额并编辑") { revealed = true }
                } else {
                    summary(calculation)
                }
            }
            if !masked {
                schemePicker
                ForEach($lines) { $line in
                    let index = lines.firstIndex { $0.id == line.id } ?? 0
                    lineEditor($line, index: index, result: calculation)
                }
                Section {
                    Button("增加去向", systemImage: "plus.circle") { addLine() }
                    if calculation.remainder > 0 && !lines.contains(where: { $0.kind == .rest }) {
                        Button("余款留在原卡") {
                            var row = SplitLine(account: income.accountId)
                            row.kind = .rest
                            lines.append(row)
                        }
                    }
                }
                Section {
                    Toggle("保存为常用方案", isOn: $saveTemplate)
                    if saveTemplate {
                        TextField("方案名称", text: $templateName)
                        Text("下次记录「\(income.category)」时优先推荐最近保存的方案。").font(.caption)
                    }
                    if !failure.isEmpty { Text(failure).foregroundStyle(AppTheme.expenseColor) }
                    Button("保存草稿，稍后继续") { save(draft: true) }
                        .disabled(!calculation.valid || calculation.total == 0)
                    if !previous.isEmpty {
                        Button("撤销整笔分配", role: .destructive) { showDelete = true }
                    }
                } footer: {
                    Text("分配只安排用途。转账实际发生后，在「分配收入 → 计划与实记」关联流水或补记一次。")
                }
            }
        }
        .navigationTitle("分配这笔收入")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if !masked {
                VStack(spacing: 6) {
                    if calculation.remainder < 0 {
                        Text("超出 " + display(-calculation.remainder))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.expenseColor)
                    } else if !calculation.valid {
                        Text("请填好去向与金额，余款只能指定一次").font(.caption)
                    } else {
                        Text(calculation.remainder == 0 ? "已全部分配" : "还剩 " + display(calculation.remainder))
                            .monospacedDigit()
                    }
                    Button {
                        if saveTemplate && schemes.contains(where: { $0.name == trimmed }) { overwrite = true }
                        else { save() }
                    } label: {
                        Text("确认分配")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(state.onAccentForeground(for: colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!calculation.valid || calculation.remainder != 0 || (saveTemplate && trimmed.isEmpty))
                }
                .frame(maxWidth: .infinity)
                .padding(10)
                .background(reduceTransparency ? AnyShapeStyle(Color(.secondarySystemGroupedBackground)) : AnyShapeStyle(.bar))
                .overlay(alignment: .top) { Divider() }
            }
        }
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .onAppear { load() }
        .confirmationDialog("撤销分配并保留原收入和实际转账？", isPresented: $showDelete, titleVisibility: .visible) {
            Button("撤销分配", role: .destructive) { save(remove: true) }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("替换已有的同名方案？", isPresented: $overwrite, titleVisibility: .visible) {
            Button("替换并保存") { save() }
            Button("取消", role: .cancel) {}
        }
        .alert("请核对分配", isPresented: Binding(get: { !failure.isEmpty }, set: { if !$0 { failure = "" } })) {
            Button("知道了") { failure = "" }
        } message: { Text(failure) }
    }

    private func summary(_ result: SplitPreview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: min(Double(result.total), Double(amount)), total: Double(max(1, amount)))
            LabeledContent("已安排", value: display(result.total))
                .monospacedDigit()
            if !applied.isEmpty { Text("已套用「\(applied)」，可直接修改").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var schemePicker: some View {
        Section {
            if !schemes.isEmpty || !prior.isEmpty {
                Menu("套用分配方案", systemImage: "slider.horizontal.3") {
                    if !prior.isEmpty { Button("使用上次分配") { apply(prior, "上次分配") } }
                    ForEach(schemes, id: \.name) { scheme in
                        Button(scheme.name) { apply(scheme.rules, scheme.name) }
                    }
                }
            }
            Button("重新填写", role: .destructive) {
                lines = [SplitLine(account: income.accountId)]
                applied = ""
            }
        } footer: { Text("比例按整笔收入计算。可把最后一项设为「全部余款」，自动补齐尾差。") }
    }

    private func lineEditor(_ row: Binding<SplitLine>, index: Int, result: SplitPreview) -> some View {
        let line = row.wrappedValue
        return Section {
            Picker("去向", selection: row.account) {
                if !state.document.activeAccounts.contains(where: { $0.id == line.account }) {
                    Text("请重选账户").tag(line.account)
                }
                ForEach(state.document.activeAccounts) { account in
                    Text(account.name + (account.id == income.accountId ? " · 原卡留存" : "")).tag(account.id)
                }
            }
            TextField("用途（可选）", text: row.note)
            Picker("分配方式", selection: row.kind) {
                ForEach(SplitKind.allCases, id: \.self) { kind in Text(kind.rawValue).tag(kind) }
            }.pickerStyle(.segmented)
            if line.kind != .rest {
                TextField(line.kind == .percent ? "输入比例，如 30" : "输入金额（元）", text: row.input)
                    .keyboardType(.decimalPad)
                if !lines.contains(where: { $0.kind == .rest }) {
                    Button("剩余全部给这里") { row.kind.wrappedValue = .rest }
                }
            }
            if result.amounts.indices.contains(index) {
                LabeledContent("本项金额", value: display(result.amounts[index]))
                    .monospacedDigit()
            }
        } header: {
            HStack {
                Text("去向 \(index+1)")
                Spacer()
                Button(role: .destructive) {
                    lines.removeAll { $0.id == line.id }
                } label: {
                    Text("移除")
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        templateName = income.category + "分配"
        previous = state.document.splits(for: income.id)
        if !previous.isEmpty {
            lines = previous.map(SplitLine.init(row:))
        } else if useLast && !prior.isEmpty {
            apply(prior, "上次分配")
        } else if let recommendation = schemes.filter({ $0.rules.first?.category == income.category }).max(by: {
            lastChange($0.rules) < lastChange($1.rules)
        }) ?? schemes.first(where: { $0.rules.first?.category == nil }) {
            apply(recommendation.rules, recommendation.name)
        } else { addLine() }
    }

    private func lastChange(_ rules: [Distribution]) -> Double {
        state.document.plan.revisions["dist:" + (rules.first?.id ?? "")] ?? 0
    }

    private func addLine() {
        let used = Set(lines.map(\.account))
        let next = lines.isEmpty ? income.accountId : state.document.activeAccounts.first { !used.contains($0.id) }?.id ?? income.accountId
        lines.append(SplitLine(account: next))
    }

    private func apply(_ rules: [Distribution], _ name: String) {
        lines = rules.map(SplitLine.init(rule:))
        applied = name
        templateName = name == "上次分配" ? income.category + "分配" : name
    }

    private func save(draft: Bool = false, remove: Bool = false) {
        guard !busy else { return }
        let result = preview
        guard remove || (result.valid && (draft || result.remainder == 0)) else { return }
        let rows: [Allocation] = remove ? [] : lines.enumerated().compactMap { index, line in
            guard result.amounts[index] > 0 else { return nil }
            var row = Allocation(id: line.id, date: income.date, source: income.category,
                fromAccountId: income.accountId, toAccountId: line.account,
                amount: MoneyMath.fromCents(result.amounts[index]), note: line.note,
                createdAt: previous.first(where: { $0.id == line.id })?.createdAt)
            row.share = line.kind == .percent ? line.rule?.value : nil
            row.takesRemaining = line.kind == .rest
            return row
        }
        busy = true
        Task {
            let ok = await state.commitSplit(income: income, previous: previous, rows: rows, draft: draft,
                schemeName: saveTemplate && !draft && !remove ? trimmed : "",
                rules: lines.compactMap(\.rule), remove: remove)
            busy = false
            if ok { if let onSaved { onSaved() } else { dismiss() } } else { failure = state.toast?.text ?? "保存失败，请重试" }
        }
    }
}

struct IncomeArrival: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let tx: Transaction
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(AppTheme.incomeColor)
                Text("\(tx.category) \(state.money(tx.amount)) 已到账").font(.title2.bold())
                Text("要现在安排这笔钱吗？").foregroundStyle(.secondary)
                NavigationLink {
                    IncomePlanner(income: tx, onSaved: { dismiss() })
                } label: {
                    Text("立即分配")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(state.onAccentForeground(for: colorScheme))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.glassProminent)
                if !state.document.previousSplit(for: tx, today: state.today).isEmpty {
                    NavigationLink {
                        IncomePlanner(income: tx, useLast: true, onSaved: { dismiss() })
                    } label: {
                        Text("使用上次方案")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.glass)
                }
                Button {
                    dismiss()
                } label: {
                    Text("稍后分配")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }.padding()
        }
    }
}
