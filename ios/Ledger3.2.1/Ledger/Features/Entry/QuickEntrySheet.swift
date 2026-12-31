import SwiftUI
import PhotosUI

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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private let editing: Transaction?
    @State private var balanceOnly = false
    @State private var isPendingPlanned = false
    @State private var receipt: String?
    @State private var foreignInfo: String?
    @State private var lastConvertedExpression: String?
    @State private var arrival: Transaction?
    @State private var keepAdding = false
    @State private var extra = false
    @State private var initialized = false
    @State private var errorText = ""

    private var themeAccent: Color { appState.accentColor(for: colorScheme) }
    private var hairlineBorderColor: Color { Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08) }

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
    @State private var previewImpact: (text: String, isDeficit: Bool)? = nil
    @State private var revealedSensitive = false
    @FocusState private var isNoteFocused: Bool

    private var maskEditingSensitive: Bool {
        editing != nil && appState.hideAmounts && !revealedSensitive
    }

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

    private var previewKey: String {
        "\(type.rawValue)|\(expression)|\(LedgerDate.isoString(from: date))|\(accountId)|\(toAccountId)|\(category)|\(include)|\(balanceOnly)|\(isPendingPlanned)|\(isExpenseOffset)|\(offsetExpenseCategory)|\(appState.revision)|\(appState.planResultRevision)|\(appState.today)|\(appState.hideAmounts)"
    }

    private func buildCandidateTransaction(amount: Double) -> Transaction {
        var tx = Transaction(
            id: editing?.id ?? ("tx-preview-" + (editing?.id ?? "draft")),
            date: LedgerDate.isoString(from: date),
            type: type,
            category: type == .transfer ? (category.isEmpty ? "账户转账" : category) : category,
            accountId: accountId,
            toAccountId: type == .transfer ? toAccountId : nil,
            amount: amount,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            include: include,
            createdAt: editing?.createdAt,
            updatedAt: editing?.updatedAt,
            reimburseStatus: type == .expense ? reimburseStatus : nil,
            reimbursedAmount: editing?.reimbursedAmount,
            refundForTxId: editing?.refundForTxId,
            offsetExpenseCategory: (type == .income && isExpenseOffset)
                ? (offsetExpenseCategory.isEmpty ? appState.document.expenseCategories.first?.name : offsetExpenseCategory)
                : nil,
            isPendingPlanned: isPendingPlanned ? true : nil
        )
        tx.balanceOnly = balanceOnly && include ? true : nil
        tx.fixedRule = editing?.fixedRule
        tx.paymentKey = editing?.paymentKey
        tx.sourceAllocation = editing?.sourceAllocation
        return tx
    }

    private func recomputePreviewImpactAsync() async {
        guard !appState.hideAmounts, let plan = appState.planResult,
              let amt = evaluatedAmount, amt > 0 else {
            previewImpact = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        let draft = buildCandidateTransaction(amount: amt)
        let snapshotDoc = appState.document
        let todayISO = appState.today
        let existingTx = editing
        let baseAvailable = plan.available
        let isHidden = appState.hideAmounts
        let after = await Task.detached(priority: .userInitiated) {
            PlanEngine.previewCandidate(draft: draft, editing: existingTx, in: snapshotDoc, today: todayISO)
        }.value
        guard !Task.isCancelled else { return }
        guard let after, after.available != baseAvailable else {
            previewImpact = nil
            return
        }
        if isHidden {
            previewImpact = ("隐藏金额已开启", false)
            return
        }
        if after.available < 0 {
            previewImpact = ("记后缺口 \(MoneyMath.format(MoneyMath.fromCents(-after.available)))", true)
            return
        }
        previewImpact = ("记后可花 \(MoneyMath.format(MoneyMath.fromCents(after.available))) · 日均 \(MoneyMath.format(MoneyMath.fromCents(after.daily)))", false)
    }

    private var canSubmit: Bool {
        guard evaluatedAmount != nil, appState.document.validAccounts(accountId, toAccountId, type, preserving: editing) else { return false }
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
                                                .foregroundStyle(themeAccent)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .background(themeAccent.opacity(0.12), in: Capsule())
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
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
                        if !maskEditingSensitive {
                            noteSection(suggestions: recentNotes)
                        } else {
                            HStack {
                                Label("隐私模式下已隐藏原金额与备注", systemImage: "eye.slash.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.warningColor)
                                Spacer(minLength: 6)
                                Button {
                                    revealedSensitive = true
                                } label: {
                                    Text("显示原信息")
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
                            )
                        }
                        if !maskEditingSensitive {
                            let extraRowLayout = typeSize >= .xxLarge
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                : AnyLayout(HStackLayout(spacing: 8))
                            extraRowLayout {
                                Button { extra = true } label: {
                                    Label(receipt == nil ? "附件与外币" : "已附凭证", systemImage: "paperclip")
                                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                if typeSize < .xxLarge { Spacer() }
                                if editing == nil { Toggle("连续记账", isOn: $keepAdding).fixedSize() }
                            }.font(.subheadline)
                            if let info = foreignInfo { Text(info).font(.caption).foregroundStyle(.secondary) }
                        }
                        if !errorText.isEmpty { Text(errorText).foregroundStyle(AppTheme.expenseColor).font(.caption) }

                        // Quick Reimbursement / Refund Closure when editing an existing settleable expense
                        if !maskEditingSensitive, let editing, editing.type == .expense,
                           editing.include, editing.balanceOnly != true, editing.isPendingPlanned != true,
                           appState.document.settledCents(editing.id) < MoneyMath.toCents(editing.amount) {
                            let credits = SettlementIndex(ledger: appState.document, asOf: appState.today)
                            let displayEditing = credits.display(editing)
                            let followupLayout = typeSize >= .xxLarge
                                ? AnyLayout(VStackLayout(spacing: 8))
                                : AnyLayout(HStackLayout(spacing: 10))
                            followupLayout {
                                if displayEditing.isReimbursePending {
                                    Button {
                                        Haptics.selection()
                                        activeFollowupMode = .reimburse(displayEditing)
                                    } label: {
                                        Label("一键报销入账", systemImage: "checkmark.seal.fill")
                                            .font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .foregroundStyle(AppTheme.onSemanticFillForeground(for: colorScheme))
                                            .background(AppTheme.incomeColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    Haptics.selection()
                                    activeFollowupMode = .refund(displayEditing)
                                } label: {
                                    Label("记一笔关联退款", systemImage: "arrow.uturn.backward.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .foregroundStyle(AppTheme.refundColor)
                                        .background(AppTheme.refundColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if showDatePicker {
                            DatePicker("选择日期", selection: $date, displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .padding(12)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
                                )
                        }

                        if LedgerDate.isoString(from: date) > appState.today || isPendingPlanned {
                            VStack(alignment: .leading, spacing: 6) {
                                Toggle(isOn: $isPendingPlanned) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("标为计划，到账后再确认")
                                            .font(.subheadline.weight(.medium))
                                        Text(isPendingPlanned
                                             ? "开启后不提前计入实际余额和当月统计，可在明细页右滑确认到账"
                                             : "未来日期流水将在到期当天自动生效；如需今天入账请改日期或点确认到账")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)

                if !isNoteFocused && !maskEditingSensitive {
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
                    if !isNoteFocused {
                        if editing == nil && canSubmit {
                            Button {
                                saveAsTemplate()
                            } label: {
                                Image(systemName: "star.circle")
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
            .sheet(item: $arrival, onDismiss: { if !keepAdding { dismiss() } }) { income in
                IncomeArrival(tx: income)
            }
            .sheet(isPresented:$extra) {
                EntryExtras(receipt:$receipt,foreign:$foreignInfo,expression:$expression,lastConvertedExpression:$lastConvertedExpression)
            }
            .sheet(item: $activeFollowupMode) { mode in
                ReimburseRefundSheet(mode: mode) {
                    dismiss()
                }
            }
            .onChange(of: date) { _, newDate in
                let newISO = LedgerDate.isoString(from: newDate)
                if editing == nil {
                    isPendingPlanned = newISO > appState.today
                } else if newISO <= appState.today && isPendingPlanned {
                    isPendingPlanned = false
                }
            }
            .onChange(of: expression) { _, newValue in
                if let converted = lastConvertedExpression, newValue != converted {
                    foreignInfo = nil
                    lastConvertedExpression = nil
                }
            }
            .onAppear {
                guard !initialized else { return }
                initialized=true
                if editing == nil && appState.calendarDate == nil && appState.isClockPinned {
                    date = LedgerDate.date(from: appState.today) ?? date
                }
                if let initial=appState.calendarDate, editing == nil { date=initial; appState.calendarDate=nil }
                balanceOnly=editing?.balanceOnly ?? false
                if let editing {
                    isPendingPlanned = editing.isPendingPlanned == true
                } else {
                    isPendingPlanned = LedgerDate.isoString(from: date) > appState.today
                }
                receipt=editing?.receipt
                foreignInfo=editing?.foreignInfo
                bootstrapDefaults()
            }
            .task(id: previewKey) {
                await recomputePreviewImpactAsync()
            }
        }
        .ledgerToastOverlay()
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
                Text(maskEditingSensitive ? "••••" : (expression.isEmpty ? "0" : expression.replacingOccurrences(of: "-", with: " − ").replacingOccurrences(of: "+", with: " + ")))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(expression.isEmpty ? Color.secondary.opacity(0.5) : accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }

            if !maskEditingSensitive, KeypadExpressionEngine.hasOperator(expression), let preview = evaluatedAmount {
                Text("= \(MoneyMath.format(preview))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if let impact = previewImpact {
                HStack(spacing: 6) {
                    Image(systemName: impact.isDeficit ? "exclamationmark.triangle.fill" : "sparkles")
                        .font(.caption2)
                    Text(impact.text)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(impact.isDeficit ? AppTheme.expenseColor : themeAccent)
                .padding(.top, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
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
            Button {
                let acc = Account(name: "默认账户", bank: "", tail: "", tint: "#007aff")
                appState.upsertAccount(acc)
                accountId = acc.id
            } label: {
                Text("建默认现金账户")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(appState.onAccentForeground(for: colorScheme))
                    .frame(minHeight: 28)
            }
            .buttonStyle(.glassProminent)
            .tint(themeAccent)
            .frame(minHeight: 44)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
        )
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
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 16)
                .accessibilityLabel("互换转出与转入账户")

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
                                .foregroundStyle(selected ? AppTheme.onSemanticFillForeground(for: colorScheme) : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(selected ? AppTheme.transferColor : Color(.tertiarySystemGroupedBackground)))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
        )
    }

    private func accountPillLabel(for id: String) -> some View {
        let acc = appState.document.account(by: id)
        let nameText: String = {
            guard let acc else { return "请选择" }
            return acc.isArchived ? "\(acc.name)(已归档)" : acc.name
        }()
        return HStack(spacing: 6) {
            Circle()
                .fill(Color(hex: acc?.tint ?? "#8e8e93"))
                .frame(width: 8, height: 8)
            Text(nameText)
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
        .frame(minHeight: 44)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }

    private func categorySelector(categories: [String]) -> some View {
        let displayCategories = (!category.isEmpty && !categories.contains(category)) ? ([category] + categories) : categories
        let columns = [GridItem(.adaptive(minimum: typeSize >= .xxLarge ? 124 : 84), spacing: 8)]

        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(displayCategories, id: \.self) { cat in
                let selected = category == cat
                let vis = CategoryVisuals.resolve(category: cat, type: type, customStyles: appState.document.categoryStyles)
                let visColor = vis.displayColor(for: colorScheme)
                Button {
                    Haptics.selection()
                    isNoteFocused = false
                    category = cat
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: vis.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(selected ? vis.onFillForeground : visColor)
                        Text(cat)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(selected ? vis.onFillForeground : .primary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(selected ? vis.color : Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(selected ? Color.clear : visColor.opacity(0.20), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func metadataBar(accounts: [Account]) -> some View {
        let iso = LedgerDate.isoString(from: date)
        let todayDate = LedgerDate.date(from: appState.today) ?? Date()
        let yesterdayDate = Calendar.current.date(byAdding: .day, value: -1, to: todayDate) ?? todayDate
        let isToday = iso == appState.today
        let isYesterday = iso == LedgerDate.isoString(from: yesterdayDate)
        let isLinkedRefund = editing?.refundForTxId != nil

        return VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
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
                            let chipName = acc.map { $0.isArchived ? "\($0.name)(已归档)" : $0.name } ?? "选账户"
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(hex: acc?.tint ?? "#007aff"))
                                    .frame(width: 8, height: 8)
                                Text(chipName)
                                    .font(.caption.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                            .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                    }

                    Button {
                        Haptics.selection()
                        date = isToday ? yesterdayDate : todayDate
                    } label: {
                        Text(isToday ? "今天" : (isYesterday ? "昨天" : iso))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                            .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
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
                            .foregroundStyle(showDatePicker ? themeAccent : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                            .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选择日期")

                    Button {
                        Haptics.selection()
                        if include && !balanceOnly { balanceOnly = true }
                        else if balanceOnly { include = false; balanceOnly = false }
                        else { include = true }
                    } label: {
                        Label(include ? (balanceOnly ? "仅影响余额" : "计入汇总") : "仅备忘", systemImage: include ? "checkmark.circle.fill" : "eye.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(include ? .secondary : AppTheme.warningColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                (include ? Color(.secondarySystemGroupedBackground) : AppTheme.warningColor.opacity(0.14)),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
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
                            let fg: Color = reimburseStatus == .pending ? AppTheme.warningColor : (reimburseStatus == .reimbursed ? AppTheme.incomeColor : .secondary)
                            let bg: Color = reimburseStatus == .pending ? AppTheme.warningColor.opacity(0.16) : (reimburseStatus == .reimbursed ? AppTheme.incomeColor.opacity(0.14) : Color(.secondarySystemGroupedBackground))
                            Label(label, systemImage: icon)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(fg)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(bg, in: Capsule())
                                .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else if type == .income {
                        Button {
                            guard !isLinkedRefund else { return }
                            Haptics.selection()
                            isExpenseOffset.toggle()
                            if isExpenseOffset && offsetExpenseCategory.isEmpty {
                                offsetExpenseCategory = appState.document.expenseCategories.first?.name ?? "购物"
                            }
                        } label: {
                            Label(isExpenseOffset ? "冲抵支出" : "退款/冲抵", systemImage: "arrow.uturn.backward.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isExpenseOffset ? AppTheme.refundColor : .secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    isExpenseOffset ? AppTheme.refundColor.opacity(0.16) : Color(.secondarySystemGroupedBackground),
                                    in: Capsule()
                                )
                                .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLinkedRefund)
                        .opacity(isLinkedRefund ? 0.72 : 1.0)

                        if isExpenseOffset {
                            if isLinkedRefund {
                                Text("抵：\(offsetExpenseCategory.isEmpty ? "原支出" : offsetExpenseCategory)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.refundColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(AppTheme.refundColor.opacity(0.14), in: Capsule())
                                    .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                                    .frame(minHeight: 44)
                                    .opacity(0.72)
                            } else {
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
                                    .foregroundStyle(AppTheme.refundColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(AppTheme.refundColor.opacity(0.14), in: Capsule())
                                    .overlay(Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.6))
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                            }
                        }
                    }
                }
            }
            if isLinkedRefund {
                Text("该回款已关联原支出，抵扣分类随原支出同步。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func noteSection(suggestions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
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
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空备注")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, note.isEmpty ? 14 : 4)
            .frame(minHeight: 44)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(hairlineBorderColor, lineWidth: 0.6)
            )

            if !suggestions.isEmpty && !appState.hideAmounts {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(suggestions, id: \.self) { hint in
                            Button {
                                Haptics.selection()
                                note = hint
                            } label: {
                                Text(hint)
                                    .font(.caption)
                                    .foregroundStyle(.primary.opacity(0.84))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10),
                                                lineWidth: 0.6
                                            )
                                    )
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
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
        let active = appState.document.activeAccounts
        var hasArchivedAccount = false
        if active.contains(where: { $0.id == tpl.accountId }) {
            accountId = tpl.accountId
        } else {
            hasArchivedAccount = true
            accountId = active.first?.id ?? ""
        }
        if tpl.type == .transfer {
            if let toId = tpl.toAccountId, active.contains(where: { $0.id == toId }), toId != accountId {
                toAccountId = toId
            } else {
                hasArchivedAccount = true
                toAccountId = active.first(where: { $0.id != accountId })?.id ?? ""
            }
        }
        if hasArchivedAccount {
            appState.showToast("模板原账户已归档，已自动切换为当前活跃账户，请核对", isError: true)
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
        var tx = Transaction(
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
            offsetExpenseCategory: (type == .income && isExpenseOffset) ? (offsetExpenseCategory.isEmpty ? appState.document.expenseCategories.first?.name : offsetExpenseCategory) : nil,
            isPendingPlanned: isPendingPlanned ? true : nil
        )
        tx.balanceOnly = balanceOnly && include ? true : nil
        tx.receipt = receipt
        tx.foreignInfo = foreignInfo
        tx.fixedRule = editing?.fixedRule
        tx.paymentKey = editing?.paymentKey
        tx.originalCategoryBeforeLoanLink = editing?.originalCategoryBeforeLoanLink
        tx.sourceAllocation = editing?.sourceAllocation
        if let prior = editing, let payKey = prior.paymentKey,
           let boundLoan = appState.document.plan.loans.first(where: { payKey.hasPrefix($0.id + "-") }) {
            let isActivePayoff = (payKey == "\(boundLoan.id)-payoff" && boundLoan.payoff != nil)
            if isActivePayoff {
                if prior.amount != tx.amount || tx.type != .expense || prior.accountId != tx.accountId
                    || prior.date != tx.date || !tx.include || tx.balanceOnly == true || tx.isPing
                    || tx.isPendingPlanned == true || tx.date > appState.today {
                    errorText = "该流水关联了贷款提前结清，请先在贷款页撤销结清后再修改状态、日期、分类、金额、类型或账户。"
                    return
                }
            } else if prior.amount != tx.amount || tx.type != .expense || prior.accountId != tx.accountId || tx.balanceOnly == true || tx.isPing {
                errorText = "贷款还款金额、类型、扣款账户与统计口径来自还款计划，请先在贷款页解除关联后再修改。"
                return
            }
        }
        let before = appState.revision
        appState.upsertTransaction(tx)
        guard before != appState.revision else { errorText=appState.toast?.text ?? "请核对金额"; return }
        if editing == nil, let saved = appState.recordedIncome(id: tx.id) {
            arrival = saved
            if !keepAdding { return }
        }
        if keepAdding && editing == nil {
            expression=""; note=""; receipt=nil; foreignInfo=nil; lastConvertedExpression=nil; reimburseStatus=nil
            include=true; balanceOnly=false; isExpenseOffset=false
            isPendingPlanned = LedgerDate.isoString(from: date) > appState.today
            errorText=""
        } else { dismiss() }
    }
}

// MARK: - Reimbursement Settlement & Linked Refund Sheet (iOS)

public struct ReimburseRefundSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    public let mode: ReimburseRefundActionMode
    public var onCompleted: (() -> Void)?

    @State private var amountText: String = ""
    @State private var accountId: String
    @State private var date: Date = Date()
    @State private var note: String = ""
    @State private var initialized = false
    @State private var revealedSensitive = false

    public init(mode: ReimburseRefundActionMode, onCompleted: (() -> Void)? = nil) {
        self.mode = mode
        self.onCompleted = onCompleted
        _accountId = State(initialValue: mode.originalTx.accountId)
    }

    private func fillSuggestedValues(includeOriginalNote: Bool) {
        let orig = mode.originalTx
        let settled = appState.document.settledCents(orig.id)
        let remainingCents = max(Int64(0), MoneyMath.toCents(orig.amount) - settled)
        let suggested = MoneyMath.fromCents(remainingCents)
        amountText = remainingCents % 100 == 0 ? String(remainingCents / 100) : String(format: "%.2f", suggested)
        let prefix = mode.isReimburse ? "报销入账" : "退款"
        let desc = (includeOriginalNote && !orig.note.isEmpty) ? "\(orig.category)·\(orig.note)" : orig.category
        note = "\(prefix)（\(desc)）"
    }

    public var body: some View {
        let orig = mode.originalTx
        let accounts = appState.document.activeAccounts
        let maskSensitive = appState.hideAmounts && !revealedSensitive
        let liveSettled = appState.document.settled(orig.id)

        NavigationStack {
            Form {
                if maskSensitive {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("已开启隐私隐藏，默认不自动填入原支出金额与备注", systemImage: "eye.slash.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.warningColor)
                            Button("显示原信息并填入建议值") {
                                revealedSensitive = true
                                fillSuggestedValues(includeOriginalNote: true)
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("原支出信息") {
                    LabeledContent("支出分类", value: orig.category)
                    LabeledContent("原支出金额", value: MoneyMath.format(orig.amount, hidden: maskSensitive))
                    LabeledContent("支出日期", value: orig.date)
                    if !orig.note.isEmpty && !maskSensitive {
                        LabeledContent("原备注", value: orig.note)
                    }
                    if liveSettled > 0 {
                        LabeledContent("此前已退/已报", value: MoneyMath.format(liveSettled, hidden: maskSensitive))
                    }
                }

                Section {
                    TextField(maskSensitive ? "请输入金额（隐私模式未自动填入）" : (mode.isReimburse ? "到账报销金额" : "退款金额"), text: $amountText)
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mode.isReimburse ? "一键报销入账" : "记一笔关联退款")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !initialized {
                    initialized = true
                    let prefix = mode.isReimburse ? "报销入账" : "退款"
                    if appState.hideAmounts {
                        amountText = ""
                        note = "\(prefix)（\(orig.category)）"
                    } else {
                        fillSuggestedValues(includeOriginalNote: true)
                    }
                }
                if appState.isClockPinned, let d = LedgerDate.date(from: appState.today) {
                    date = d
                }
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
                        let before = appState.revision
                        if mode.isReimburse {
                            appState.settleReimbursement(originalTxId: orig.id, amount: amt, accountId: accountId, dateISO: iso, note: note)
                        } else {
                            appState.recordRefund(originalTxId: orig.id, amount: amt, accountId: accountId, dateISO: iso, note: note)
                        }
                        if before != appState.revision {
                            dismiss()
                            onCompleted?()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(MoneyMath.parseAmount(amountText) == nil || accountId.isEmpty ||
                              MoneyMath.round2((MoneyMath.parseAmount(amountText) ?? 0) + appState.document.settled(orig.id)) > orig.amount)
                }
            }
        }
        .ledgerToastOverlay()
    }
}


private struct EntryExtras: View {
    @Environment(\.dismiss) var dismiss
    @Binding var receipt:String?
    @Binding var foreign:String?
    @Binding var expression:String
    @Binding var lastConvertedExpression:String?
    @State private var item:PhotosPickerItem?
    @State private var currency="USD"
    @State private var rate=""
    @State private var original=""
    @State private var error=""
    @State private var loading=false
    private var converted:Double? {
        guard let a=Double(original),let b=Double(rate),a>0,b>0,(a*b).isFinite,
              a*b>=0.01,a*b<=999_999_999.99 else {return nil}
        return MoneyMath.round2(a*b)
    }
    var body:some View {
        NavigationStack {
            Form {
                Section("凭证 · 随 JSON 备份") {
                    if let receipt,let bytes=Data(base64Encoded:receipt),let image=UIImage(data:bytes) {
                        Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:340)
                        Button("移除图片",role:.destructive) { self.receipt=nil; item=nil }
                    }
                    PhotosPicker(selection:$item,matching:.images) { Label("选择票据或发票照片",systemImage:"photo") }
                    if loading { ProgressView() }
                    if !error.isEmpty { Text(error).foregroundStyle(AppTheme.expenseColor) }
                    Text("每笔一张压缩图片，保存在账本内。请另存发票原件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("外币折合人民币") {
                    Picker("币种",selection:$currency) {
                        ForEach(["USD","EUR","HKD","JPY","VND","AUD","GBP","SGD","CAD","THB","KRW","INR","CNY"],id:\.self) { Text($0).tag($0) }
                    }
                    TextField("外币原金额",text:$original).keyboardType(.decimalPad)
                    TextField("每单位外币对应人民币",text:$rate).keyboardType(.decimalPad)
                    if let value=converted {
                        Button("采用折合金额 "+MoneyMath.format(value)) {
                            let formattedExpr = String(format:"%.2f",value)
                            lastConvertedExpression = formattedExpr
                            expression = formattedExpr
                            foreign = currency+" "+original+" × "+rate+" = "+MoneyMath.format(value)
                            dismiss()
                        }
                    }
                    if let foreign { Text(foreign); Button("清除换算说明") { self.foreign=nil } }
                    Text("手填成交汇率，以人民币入账。汇率不会联网刷新。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("凭证与汇率")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .disabled(loading)
                }
            }
            .task(id:item) {
                guard let item else { return }
                loading=true
                defer { loading=false }
                guard let data=try? await item.loadTransferable(type:Data.self),let image=UIImage(data:data),
                      image.size.width>0,image.size.height>0 else { error="无法读取图片";return }
                let scale=min(1,1200/max(image.size.width,image.size.height))
                let size=CGSize(width:image.size.width*scale,height:image.size.height*scale)
                let format=UIGraphicsImageRendererFormat()
                format.scale=1
                let photo=UIGraphicsImageRenderer(size:size,format:format).image { _ in image.draw(in:CGRect(origin:.zero,size:size)) }
                guard let jpg=photo.jpegData(compressionQuality:0.68),jpg.count<1_200_000 else { error="图片较大，请选取较小的照片";return }
                if !Task.isCancelled { receipt=jpg.base64EncodedString();error="" }
            }
        }
    }
}
