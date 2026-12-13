import SwiftUI

public enum MacExpressionMath {
    public static func evaluate(_ expr: String) -> Double? {
        let cleaned = expr
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }
        var totalCents: Int64 = 0
        var sign: Int64 = 1
        var cur = ""
        var hasNum = false

        func flush() -> Bool {
            guard !cur.isEmpty else { return true }
            guard let v = Double(cur), v.isFinite else { return false }
            totalCents += sign * MoneyMath.toCents(v)
            cur = ""
            hasNum = true
            return true
        }

        for ch in cleaned {
            if ch == "+" {
                guard flush() else { return nil }
                sign = 1
            } else if ch == "-" {
                guard flush() else { return nil }
                sign = -1
            } else if ch.isNumber || ch == "." {
                cur.append(ch)
            } else {
                return nil
            }
        }
        guard flush(), hasNum else { return nil }
        let res = MoneyMath.fromCents(totalCents)
        return (res > 0 && res <= 999_999_999.99) ? res : nil
    }
}

public enum MacReimburseRefundMode: Identifiable, Sendable {
    case reimburse(Transaction)
    case refund(Transaction)

    public var id: String {
        switch self {
        case .reimburse(let tx): return "reimburse-\(tx.id)"
        case .refund(let tx): return "refund-\(tx.id)"
        }
    }

    public var originalTx: Transaction {
        switch self {
        case .reimburse(let tx), .refund(let tx): return tx
        }
    }

    public var isReimburse: Bool {
        if case .reimburse = self { return true }
        return false
    }
}

public struct MacQuickEntrySheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let editing: Transaction?
    @State private var type: TransactionType
    @State private var amountExpr: String
    @State private var date: Date
    @State private var category: String
    @State private var accountId: String
    @State private var toAccountId: String
    @State private var note: String
    @State private var include: Bool
    @State private var reimburseStatus: ReimburseStatus?
    @State private var isExpenseOffset: Bool
    @State private var offsetExpenseCategory: String
    @State private var followupMode: MacReimburseRefundMode?
    @FocusState private var isAmountFocused: Bool

    public init(editing: Transaction?, initialType: TransactionType? = nil) {
        self.editing = editing
        _type = State(initialValue: editing?.type ?? initialType ?? .expense)
        if let tx = editing {
            let cents = MoneyMath.toCents(tx.amount)
            _amountExpr = State(initialValue: cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", tx.amount))
        } else {
            _amountExpr = State(initialValue: "")
        }
        _date = State(initialValue: editing.flatMap { LedgerDate.date(from: $0.date) } ?? Date())
        _category = State(initialValue: editing?.category ?? "")
        _accountId = State(initialValue: editing?.accountId ?? "")
        _toAccountId = State(initialValue: editing?.toAccountId ?? "")
        _note = State(initialValue: editing?.note ?? "")
        _include = State(initialValue: editing?.include ?? true)
        _reimburseStatus = State(initialValue: editing?.reimburseStatus)
        _isExpenseOffset = State(initialValue: editing?.isExpenseOffset ?? false)
        _offsetExpenseCategory = State(initialValue: editing?.offsetExpenseCategory ?? "")
    }

    private var evaluatedAmount: Double? {
        MacExpressionMath.evaluate(amountExpr)
    }

    private var canSubmit: Bool {
        guard evaluatedAmount != nil, !accountId.isEmpty else { return false }
        if type == .transfer { return !toAccountId.isEmpty && toAccountId != accountId }
        return !category.isEmpty
    }

    public var body: some View {
        let accounts = appState.document.activeAccounts
        let categories = LedgerCalculator.frequentCategories(for: type, in: appState.document)
        let recentNotes = LedgerCalculator.frequentNotes(for: category, type: type, in: appState.document)
        let accent = AppTheme.color(for: type)

        VStack(spacing: 0) {
            // Top bar
            HStack {
                Text(editing == nil ? "记一笔" : "编辑流水")
                    .font(.title3.weight(.bold))
                Spacer()
                Picker("类型", selection: $type) {
                    ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .onChange(of: type) { _, newType in
                    let list = LedgerCalculator.frequentCategories(for: newType, in: appState.document)
                    if !list.contains(category) { category = list.first ?? "" }
                    if newType == .transfer && (toAccountId.isEmpty || toAccountId == accountId) {
                        toAccountId = accounts.first(where: { $0.id != accountId })?.id ?? ""
                    }
                }
            }
            .padding(18)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if editing == nil && !appState.document.templates.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(appState.document.templates) { tpl in
                                    Button {
                                        applyTemplate(tpl)
                                    } label: {
                                        Label(tpl.title, systemImage: "bolt.fill")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .adaptiveSecondaryButtonStyle()
                                    .controlSize(.small)
                                }
                            }
                        }
                    }

                    // Big Amount Input (supports expressions like 48+15.5)
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("¥")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                            TextField("输入金额，支持 48+15.5 算式", text: $amountExpr)
                                .textFieldStyle(.plain)
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                                .multilineTextAlignment(.trailing)
                                .focused($isAmountFocused)
                                .onSubmit { if canSubmit { submit() } }
                        }
                        if amountExpr.contains("+") || amountExpr.dropFirst().contains("-"), let val = evaluatedAmount {
                            Text("= \(MoneyMath.format(val))")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                    .background(
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [accent.opacity(0.14), accent.opacity(0.03), Color.clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        }
                    )
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(accent.opacity(0.28), lineWidth: 1))
                    .animation(.easeInOut(duration: 0.2), value: type)

                    if accounts.isEmpty {
                        HStack {
                            Text("还没有账户，先创建一个默认账户即可记账。")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            Button("创建默认账户") {
                                let acc = Account(name: "默认账户", tint: "#007aff")
                                appState.upsertAccount(acc)
                                accountId = acc.id
                            }
                            .adaptivePrimaryButtonStyle()
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if type == .transfer {
                        HStack(spacing: 12) {
                            Picker("转出账户", selection: $accountId) {
                                ForEach(accounts) { Text($0.name).tag($0.id) }
                            }
                            Button {
                                let tmp = accountId
                                accountId = toAccountId
                                toAccountId = tmp
                            } label: {
                                Image(systemName: "arrow.left.arrow.right")
                            }
                            .adaptiveSecondaryButtonStyle()
                            Picker("转入账户", selection: $toAccountId) {
                                ForEach(accounts) { Text($0.name).tag($0.id) }
                            }
                        }
                        if !accountId.isEmpty && accountId == toAccountId {
                            Text("转出和转入不能是同一个账户").font(.caption).foregroundStyle(AppTheme.expenseColor)
                        }
                    }

                    // Categories Grid
                    VStack(alignment: .leading, spacing: 8) {
                        Text(type == .transfer ? "转账用途" : "分类").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                            ForEach(categories, id: \.self) { cat in
                                let selected = category == cat
                                let vis = CategoryVisuals.resolve(category: cat, type: type, customStyles: appState.document.categoryStyles)
                                Button {
                                    category = cat
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: vis.icon)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(selected ? .white : vis.color)
                                        Text(cat)
                                            .font(.subheadline.weight(selected ? .semibold : .regular))
                                            .lineLimit(1)
                                            .foregroundStyle(selected ? .white : .primary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? vis.color : Color(nsColor: .controlBackgroundColor)))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Color.clear : vis.color.opacity(0.20), lineWidth: 0.75))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Account + Date + Include
                    HStack(spacing: 14) {
                        if type != .transfer && !accounts.isEmpty {
                            Picker("账户", selection: $accountId) {
                                ForEach(accounts) { Text($0.name).tag($0.id) }
                            }
                            .frame(maxWidth: 200)
                        }
                        DatePicker("日期", selection: $date, displayedComponents: .date)
                        Spacer()
                        Toggle("计入汇总", isOn: $include)
                    }

                    // C5 Reimbursement / Refund Offset Controls
                    if type == .expense {
                        HStack(spacing: 12) {
                            Toggle("标记为「待报销」", isOn: Binding(
                                get: { reimburseStatus == .pending },
                                set: { reimburseStatus = $0 ? .pending : nil }
                            ))
                            if reimburseStatus == .reimbursed {
                                Text("已报销")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.incomeColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(AppTheme.incomeColor.opacity(0.14), in: Capsule())
                            }
                            Spacer()
                            if let editing, editing.type == .expense {
                                if editing.isReimbursePending {
                                    Button {
                                        followupMode = .reimburse(editing)
                                    } label: {
                                        Label("一键报销入账", systemImage: "checkmark.seal.fill")
                                    }
                                    .adaptivePrimaryButtonStyle()
                                    .controlSize(.small)
                                }
                                Button {
                                    followupMode = .refund(editing)
                                } label: {
                                    Label("记关联退款", systemImage: "arrow.uturn.backward.circle")
                                }
                                .adaptiveSecondaryButtonStyle()
                                .controlSize(.small)
                            }
                        }
                    } else if type == .income {
                        HStack(spacing: 12) {
                            Toggle("退款 / 报销冲抵支出（不虚增收入）", isOn: Binding(
                                get: { isExpenseOffset },
                                set: { newVal in
                                    isExpenseOffset = newVal
                                    if newVal && offsetExpenseCategory.isEmpty {
                                        offsetExpenseCategory = appState.document.expenseCategories.first?.name ?? "购物"
                                    }
                                }
                            ))
                            if isExpenseOffset {
                                Picker("冲抵分类", selection: $offsetExpenseCategory) {
                                    ForEach(appState.document.expenseCategories) { cat in
                                        Text(cat.name).tag(cat.name)
                                    }
                                }
                                .frame(width: 150)
                            }
                            Spacer()
                        }
                    }

                    // Note + Suggestions
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("备注（可选）", text: $note)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { if canSubmit { submit() } }

                        if !recentNotes.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(recentNotes, id: \.self) { hint in
                                        Button(hint) { note = hint }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }

            Divider()

            HStack {
                if let editing {
                    Button("删除", role: .destructive) {
                        appState.deleteTransaction(id: editing.id)
                        dismiss()
                    }
                } else if canSubmit {
                    Button {
                        saveAsTemplate()
                    } label: {
                        Label("存为模板", systemImage: "star.badge.plus")
                    }
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.escape, modifiers: [])
                Button(editing == nil ? "记下 (⌘↩)" : "保存 (⌘↩)") { submit() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .adaptivePrimaryButtonStyle()
                    .disabled(!canSubmit)
            }
            .padding(16)
        }
        .frame(width: 560, height: 590)
        .onAppear {
            bootstrapDefaults()
            isAmountFocused = true
        }
        .sheet(item: $followupMode) { mode in
            MacReimburseRefundSheet(mode: mode) {
                dismiss()
            }
        }
    }

    private func bootstrapDefaults() {
        let accounts = appState.document.activeAccounts
        if accountId.isEmpty {
            if !appState.lastUsedAccountId.isEmpty && accounts.contains(where: { $0.id == appState.lastUsedAccountId }) {
                accountId = appState.lastUsedAccountId
            } else {
                accountId = accounts.first?.id ?? ""
            }
        }
        if type == .transfer && (toAccountId.isEmpty || toAccountId == accountId) {
            toAccountId = accounts.first(where: { $0.id != accountId })?.id ?? ""
        }
        if category.isEmpty {
            category = LedgerCalculator.frequentCategories(for: type, in: appState.document).first ?? ""
        }
    }

    private func applyTemplate(_ tpl: TransactionTemplate) {
        type = tpl.type
        category = tpl.category
        if appState.document.accounts.contains(where: { $0.id == tpl.accountId }) { accountId = tpl.accountId }
        if let toId = tpl.toAccountId { toAccountId = toId }
        if let amt = tpl.amount, amt > 0 {
            let cents = MoneyMath.toCents(amt)
            amountExpr = cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", amt)
        }
        note = tpl.note
    }

    private func saveAsTemplate() {
        let title = note.isEmpty ? category : note
        let tpl = TransactionTemplate(
            title: title,
            type: type,
            category: category,
            accountId: accountId,
            toAccountId: type == .transfer ? toAccountId : nil,
            amount: evaluatedAmount,
            note: note
        )
        appState.upsertTemplate(tpl)
        appState.showToast("已存为常用模板「\(title)」")
    }

    private func submit() {
        guard let amount = evaluatedAmount, canSubmit else { return }
        let tx = Transaction(
            id: editing?.id ?? ("tx-" + UUID().uuidString.lowercased()),
            date: LedgerDate.isoString(from: date),
            type: type,
            category: type == .transfer ? (category.isEmpty ? "账户转账" : category) : category,
            accountId: accountId,
            toAccountId: type == .transfer ? toAccountId : nil,
            amount: amount,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            include: include,
            createdAt: editing?.createdAt ?? Date().timeIntervalSince1970,
            updatedAt: Date().timeIntervalSince1970,
            reimburseStatus: type == .expense ? reimburseStatus : nil,
            reimbursedAmount: editing?.reimbursedAmount,
            refundForTxId: editing?.refundForTxId,
            offsetExpenseCategory: (type == .income && isExpenseOffset) ? (offsetExpenseCategory.isEmpty ? appState.document.expenseCategories.first?.name : offsetExpenseCategory) : nil
        )
        appState.upsertTransaction(tx)
        dismiss()
    }
}

// MARK: - Reimbursement Settlement & Linked Refund Sheet (macOS)

public struct MacReimburseRefundSheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    public let mode: MacReimburseRefundMode
    public var onCompleted: (() -> Void)?

    @State private var amountText: String
    @State private var accountId: String
    @State private var date: Date = Date()
    @State private var note: String

    public init(mode: MacReimburseRefundMode, onCompleted: (() -> Void)? = nil) {
        self.mode = mode
        self.onCompleted = onCompleted
        let orig = mode.originalTx
        let remaining = max(0, MoneyMath.round2(orig.amount - (orig.reimbursedAmount ?? 0)))
        let suggested = remaining > 0 ? remaining : orig.amount
        let cents = MoneyMath.toCents(suggested)
        _amountText = State(initialValue: cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", suggested))
        _accountId = State(initialValue: orig.accountId)
        let prefix = mode.isReimburse ? "报销入账" : "退款"
        let desc = orig.note.isEmpty ? orig.category : "\(orig.category)·\(orig.note)"
        _note = State(initialValue: "\(prefix)（\(desc)）")
    }

    public var body: some View {
        let orig = mode.originalTx
        let accounts = appState.document.activeAccounts

        VStack(spacing: 0) {
            HStack {
                Text(mode.isReimburse ? "一键报销入账" : "记一笔关联退款")
                    .font(.title3.weight(.bold))
                Spacer()
                Button("取消") { dismiss() }
                Button("确认入账") {
                    guard let amt = MoneyMath.parseAmount(amountText), !accountId.isEmpty else { return }
                    let iso = LedgerDate.isoString(from: date)
                    if mode.isReimburse {
                        appState.settleReimbursement(originalTxId: orig.id, amount: amt, accountId: accountId, dateISO: iso, note: note)
                    } else {
                        appState.recordRefund(originalTxId: orig.id, amount: amt, accountId: accountId, dateISO: iso, note: note)
                    }
                    dismiss()
                    onCompleted?()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .adaptivePrimaryButtonStyle()
                .disabled(MoneyMath.parseAmount(amountText) == nil || accountId.isEmpty)
            }
            .padding(18)

            Divider()

            Form {
                Section("原支出记录") {
                    LabeledContent("原分类", value: orig.category)
                    LabeledContent("原金额", value: MoneyMath.format(orig.amount))
                    LabeledContent("原日期", value: orig.date)
                    if !orig.note.isEmpty { LabeledContent("原备注", value: orig.note) }
                    if let done = orig.reimbursedAmount, done > 0 {
                        LabeledContent("此前已退/已报", value: MoneyMath.format(done))
                    }
                }
                Section("到账详情") {
                    TextField(mode.isReimburse ? "报销金额（元）" : "退款金额（元）", text: $amountText)
                    Picker("入账账户", selection: $accountId) {
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                    DatePicker("到账日期", selection: $date, displayedComponents: .date)
                    TextField("备注", text: $note)
                    Text("确认后会增加该账户真实余额，并在统计和预算中自动冲抵「\(orig.category)」分类的支出。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 460, height: 470)
        .onAppear {
            if !accounts.contains(where: { $0.id == accountId }) {
                accountId = accounts.first?.id ?? ""
            }
        }
    }
}
