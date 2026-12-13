import SwiftUI

public enum ReimburseRefundActionMode: Identifiable, Sendable {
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

public struct QuickEntrySheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let editing: Transaction?

    @State private var type: TransactionType
    @State private var expression: String
    @State private var date: Date
    @State private var category: String
    @State private var accountId: String
    @State private var toAccountId: String
    @State private var note: String
    @State private var include: Bool
    @State private var reimburseStatus: ReimburseStatus?
    @State private var isExpenseOffset: Bool
    @State private var offsetExpenseCategory: String
    @State private var activeFollowupMode: ReimburseRefundActionMode?
    @State private var showDatePicker = false
    @FocusState private var isNoteFocused: Bool

    public init(editing: Transaction?, initialType: TransactionType? = nil) {
        self.editing = editing
        _type = State(initialValue: editing?.type ?? initialType ?? .expense)
        if let tx = editing {
            let cents = MoneyMath.toCents(tx.amount)
            let formatted = cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", tx.amount)
            _expression = State(initialValue: formatted)
        } else {
            _expression = State(initialValue: "")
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
        KeypadExpressionEngine.evaluate(expression)
    }

    private var canSubmit: Bool {
        guard evaluatedAmount != nil, !accountId.isEmpty else { return false }
        if type == .transfer {
            return !toAccountId.isEmpty && toAccountId != accountId
        }
        return !category.isEmpty
    }

    public var body: some View {
        let accounts = appState.document.activeAccounts
        let categories = LedgerCalculator.frequentCategories(for: type, in: appState.document)
        let recentNotes = LedgerCalculator.frequentNotes(for: category, type: type, in: appState.document)

        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 14) {
                        // Type segmented switcher
                        Picker("类型", selection: $type) {
                            ForEach(TransactionType.allCases, id: \.self) { t in
                                Text(t.title).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: type) { _, newType in
                            Haptics.selection()
                            let list = LedgerCalculator.frequentCategories(for: newType, in: appState.document)
                            if !list.contains(category) {
                                category = list.first ?? ""
                            }
                            if newType == .transfer && (toAccountId.isEmpty || toAccountId == accountId) {
                                toAccountId = accounts.first(where: { $0.id != accountId })?.id ?? ""
                            }
                        }

                        // Quick Templates Bar (when creating new)
                        if editing == nil && !appState.document.templates.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(appState.document.templates) { tpl in
                                        Button {
                                            applyTemplate(tpl)
                                        } label: {
                                            Label(tpl.title, systemImage: "bolt.fill")
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        // Big Amount Readout Card
                        amountDisplayCard

                        // Account prompt if empty
                        if accounts.isEmpty {
                            noAccountBanner
                        } else if type == .transfer {
                            transferAccountSelector(accounts: accounts)
                        } else {
                            // Category Chips Grid
                            categorySelector(categories: categories)
                        }

                        // Compact Metadata Row (Account, Date, Include)
                        if !accounts.isEmpty {
                            metadataBar(accounts: accounts)
                        }

                        // Note Input + Frequent Note Suggestions
                        noteSection(suggestions: recentNotes)

                        // Quick Reimbursement / Refund Closure when editing an existing expense
                        if let editing, editing.type == .expense {
                            HStack(spacing: 10) {
                                if editing.reimburseStatus == .pending {
                                    Button {
                                        Haptics.selection()
                                        activeFollowupMode = .reimburse(editing)
                                    } label: {
                                        Label("一键报销入账", systemImage: "checkmark.seal.fill")
                                            .font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                            .foregroundStyle(.white)
                                            .background(AppTheme.incomeColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    Haptics.selection()
                                    activeFollowupMode = .refund(editing)
                                } label: {
                                    Label("记一笔关联退款", systemImage: "arrow.uturn.backward.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .foregroundStyle(Color.teal)
                                        .background(Color.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if showDatePicker {
                            DatePicker("选择日期", selection: $date, displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .padding(12)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)

                if !isNoteFocused {
                    Divider()
                    CalculatorKeypad(
                        expression: $expression,
                        accentColor: AppTheme.color(for: type),
                        confirmTitle: editing == nil ? "记下" : "保存",
                        canSubmit: canSubmit,
                        onSubmit: submit
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .background(Color(.systemGroupedBackground))
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(editing == nil ? "记一笔" : "编辑流水")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if editing == nil && canSubmit {
                        Button {
                            saveAsTemplate()
                        } label: {
                            Image(systemName: "star.badge.plus")
                        }
                        .accessibilityLabel("存为常用模板")
                    }
                    if let editing {
                        Button(role: .destructive) {
                            appState.deleteTransaction(id: editing.id)
                            dismiss()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("删除流水")
                    }
                    if isNoteFocused {
                        Button("收起") {
                            isNoteFocused = false
                        }
                        Button(editing == nil ? "记下" : "保存") {
                            isNoteFocused = false
                            submit()
                        }
                        .fontWeight(.bold)
                        .disabled(!canSubmit)
                    }
                }
            }
            .onAppear {
                bootstrapDefaults()
            }
        }
    }

    // MARK: - Subviews

    private var amountDisplayCard: some View {
        let accent = AppTheme.color(for: type)
        return VStack(alignment: .trailing, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("¥")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                Spacer()
                Text(expression.isEmpty ? "0" : expression.replacingOccurrences(of: "-", with: " − ").replacingOccurrences(of: "+", with: " + "))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(expression.isEmpty ? Color.secondary.opacity(0.5) : accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }

            if KeypadExpressionEngine.hasOperator(expression), let preview = evaluatedAmount {
                Text("= \(MoneyMath.format(preview))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.14), accent.opacity(0.03), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(accent.opacity(0.24), lineWidth: 1)
            )
        )
        .animation(.easeInOut(duration: 0.22), value: type)
        .onTapGesture {
            isNoteFocused = false
        }
    }

    private var noAccountBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("还没有账户")
                    .font(.subheadline.weight(.semibold))
                Text("先建一个账户即可开始记账")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("建默认现金账户") {
                let acc = Account(name: "默认账户", bank: "", tail: "", tint: "#007aff")
                appState.upsertAccount(acc)
                accountId = acc.id
            }
            .buttonStyle(.borderedProminent)
            .font(.caption.weight(.semibold))
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func transferAccountSelector(accounts: [Account]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("转出账户")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Menu {
                        ForEach(accounts) { acc in
                            Button(acc.name) {
                                Haptics.selection()
                                accountId = acc.id
                            }
                        }
                    } label: {
                        accountPillLabel(for: accountId)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    Haptics.selection()
                    let tmp = accountId
                    accountId = toAccountId
                    toAccountId = tmp
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.transferColor)
                        .frame(width: 36, height: 36)
                        .background(AppTheme.transferColor.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 4) {
                    Text("转入账户")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Menu {
                        ForEach(accounts) { acc in
                            Button(acc.name) {
                                Haptics.selection()
                                toAccountId = acc.id
                            }
                        }
                    } label: {
                        accountPillLabel(for: toAccountId)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !accountId.isEmpty && accountId == toAccountId {
                Text("转出和转入不能是同一个账户")
                    .font(.caption)
                    .foregroundStyle(AppTheme.expenseColor)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["账户转账", "信用卡还款", "储蓄划转"], id: \.self) { label in
                        let selected = category == label
                        Button {
                            Haptics.selection()
                            category = label
                        } label: {
                            Text(label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? .white : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(selected ? AppTheme.transferColor : Color(.secondarySystemGroupedBackground)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func accountPillLabel(for id: String) -> some View {
        let acc = appState.document.account(by: id)
        return HStack(spacing: 6) {
            Circle()
                .fill(Color(hex: acc?.tint ?? "#8e8e93"))
                .frame(width: 8, height: 8)
            Text(acc?.name ?? "请选择")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func categorySelector(categories: [String]) -> some View {
        let columns = [GridItem(.adaptive(minimum: 84), spacing: 8)]

        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(categories, id: \.self) { cat in
                let selected = category == cat
                let vis = CategoryVisuals.resolve(category: cat, type: type, customStyles: appState.document.categoryStyles)
                Button {
                    Haptics.selection()
                    isNoteFocused = false
                    category = cat
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: vis.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(selected ? .white : vis.color)
                        Text(cat)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(selected ? .white : .primary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(selected ? vis.color : Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(selected ? Color.clear : vis.color.opacity(0.18), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func metadataBar(accounts: [Account]) -> some View {
        let iso = LedgerDate.isoString(from: date)
        let isToday = iso == LedgerDate.todayISO()
        let isYesterday = iso == LedgerDate.yesterdayISO()

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if type != .transfer {
                    Menu {
                        ForEach(accounts) { acc in
                            Button {
                                Haptics.selection()
                                accountId = acc.id
                            } label: {
                                if acc.id == accountId {
                                    Label(acc.name, systemImage: "checkmark")
                                } else {
                                    Text(acc.name)
                                }
                            }
                        }
                    } label: {
                        let acc = appState.document.account(by: accountId)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: acc?.tint ?? "#007aff"))
                                .frame(width: 8, height: 8)
                            Text(acc?.name ?? "选账户")
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                }

                Button {
                    Haptics.selection()
                    if isToday {
                        date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
                    } else {
                        date = Date()
                    }
                } label: {
                    Text(isToday ? "今天" : (isYesterday ? "昨天" : iso))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.selection()
                    isNoteFocused = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        showDatePicker.toggle()
                    }
                } label: {
                    Image(systemName: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(showDatePicker ? Color.accentColor : .primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.selection()
                    include.toggle()
                } label: {
                    Label(include ? "计入汇总" : "不计入", systemImage: include ? "checkmark.circle.fill" : "eye.slash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(include ? .secondary : AppTheme.warningColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            (include ? Color(.secondarySystemGroupedBackground) : AppTheme.warningColor.opacity(0.14)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)

                if type == .expense {
                    Button {
                        Haptics.selection()
                        if reimburseStatus == .pending {
                            reimburseStatus = nil
                        } else {
                            reimburseStatus = .pending
                        }
                    } label: {
                        let label = reimburseStatus == .pending ? "待报销" : (reimburseStatus == .reimbursed ? "已报销" : "报销")
                        let icon = reimburseStatus == .pending ? "clock.badge.exclamationmark" : (reimburseStatus == .reimbursed ? "checkmark.seal.fill" : "doc.text.below.ecg")
                        let fg: Color = reimburseStatus == .pending ? .orange : (reimburseStatus == .reimbursed ? AppTheme.incomeColor : .secondary)
                        let bg: Color = reimburseStatus == .pending ? Color.orange.opacity(0.16) : (reimburseStatus == .reimbursed ? AppTheme.incomeColor.opacity(0.14) : Color(.secondarySystemGroupedBackground))
                        Label(label, systemImage: icon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(fg)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(bg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else if type == .income {
                    Button {
                        Haptics.selection()
                        isExpenseOffset.toggle()
                        if isExpenseOffset && offsetExpenseCategory.isEmpty {
                            offsetExpenseCategory = appState.document.expenseCategories.first?.name ?? "购物"
                        }
                    } label: {
                        Label(isExpenseOffset ? "冲抵支出" : "退款/冲抵", systemImage: "arrow.uturn.backward.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isExpenseOffset ? Color.teal : .secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                isExpenseOffset ? Color.teal.opacity(0.16) : Color(.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)

                    if isExpenseOffset {
                        Menu {
                            ForEach(appState.document.expenseCategories) { cat in
                                Button {
                                    Haptics.selection()
                                    offsetExpenseCategory = cat.name
                                } label: {
                                    if offsetExpenseCategory == cat.name {
                                        Label(cat.name, systemImage: "checkmark")
                                    } else {
                                        Text(cat.name)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text("抵：\(offsetExpenseCategory.isEmpty ? "选分类" : offsetExpenseCategory)")
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.teal)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.teal.opacity(0.14), in: Capsule())
                        }
                    }
                }
            }
        }
        .sheet(item: $activeFollowupMode) { mode in
            ReimburseRefundSheet(mode: mode) {
                dismiss()
            }
        }
    }

    private func noteSection(suggestions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.pencil")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField("添加备注（可选）", text: $note)
                    .focused($isNoteFocused)
                    .submitLabel(.done)
                    .onSubmit {
                        isNoteFocused = false
                        if canSubmit { submit() }
                    }
                if !note.isEmpty {
                    Button {
                        note = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(suggestions, id: \.self) { hint in
                            Button {
                                Haptics.selection()
                                note = hint
                            } label: {
                                Text(hint)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color(.secondarySystemGroupedBackground).opacity(0.8), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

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
        Haptics.selection()
        type = tpl.type
        category = tpl.category
        if appState.document.accounts.contains(where: { $0.id == tpl.accountId }) {
            accountId = tpl.accountId
        }
        if let toId = tpl.toAccountId {
            toAccountId = toId
        }
        if let amt = tpl.amount, amt > 0 {
            let cents = MoneyMath.toCents(amt)
            expression = cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", amt)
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
        guard let amount = evaluatedAmount, canSubmit else {
            Haptics.error()
            return
        }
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

// MARK: - Reimbursement Settlement & Linked Refund Sheet (iOS)

public struct ReimburseRefundSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    public let mode: ReimburseRefundActionMode
    public var onCompleted: (() -> Void)?

    @State private var amountText: String
    @State private var accountId: String
    @State private var date: Date = Date()
    @State private var note: String

    public init(mode: ReimburseRefundActionMode, onCompleted: (() -> Void)? = nil) {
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

        NavigationStack {
            Form {
                Section("原支出信息") {
                    LabeledContent("支出分类", value: orig.category)
                    LabeledContent("原支出金额", value: MoneyMath.format(orig.amount))
                    LabeledContent("支出日期", value: orig.date)
                    if !orig.note.isEmpty {
                        LabeledContent("原备注", value: orig.note)
                    }
                    if let done = orig.reimbursedAmount, done > 0 {
                        LabeledContent("此前已退/已报", value: MoneyMath.format(done))
                    }
                }

                Section {
                    TextField(mode.isReimburse ? "到账报销金额" : "退款金额", text: $amountText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()

                    Picker("入账账户", selection: $accountId) {
                        ForEach(accounts) { acc in
                            Text(acc.name).tag(acc.id)
                        }
                    }

                    DatePicker("到账日期", selection: $date, displayedComponents: .date)
                    TextField("备注", text: $note)
                } header: {
                    Text(mode.isReimburse ? "报销入账详情" : "退款详情")
                } footer: {
                    Text("入账后会真实增加所选账户余额，同时在统计与预算中自动冲抵「\(orig.category)」分类的支出，不虚增收入。")
                }
            }
            .navigationTitle(mode.isReimburse ? "一键报销入账" : "记一笔关联退款")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !accounts.contains(where: { $0.id == accountId }) {
                    accountId = accounts.first?.id ?? ""
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") {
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
                    .fontWeight(.semibold)
                    .disabled(MoneyMath.parseAmount(amountText) == nil || accountId.isEmpty)
                }
            }
        }
    }
}
