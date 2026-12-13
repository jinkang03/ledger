import SwiftUI

public enum MacAssetsSegment: String, CaseIterable, Identifiable {
    case accounts = "账户"
    case flow = "资金流向"
    case goals = "储蓄目标"

    public var id: String { rawValue }
}

public struct MacAssetsView: View {
    @Environment(MacAppState.self) private var appState
    @State private var segment: MacAssetsSegment = .accounts
    @State private var highlightedDestId: String? = nil
    @State private var showArchived = false

    public init() {}

    public var body: some View {
        let netWorth = LedgerCalculator.netWorth(in: appState.document)

        ScrollView {
            VStack(spacing: 18) {
                MacCard(padding: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("总净资产").font(.subheadline).foregroundStyle(.secondary)
                            MoneyText(netWorth, hidden: appState.hideAmounts, size: 36, weight: .bold, color: netWorth >= 0 ? .primary : AppTheme.expenseColor)
                        }
                        Spacer()
                        Picker("视角", selection: $segment) {
                            ForEach(MacAssetsSegment.allCases) { s in
                                Text(s.rawValue).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 280)

                        Button {
                            switch segment {
                            case .accounts: appState.activeSheet = .accountEditor(nil)
                            case .flow: appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
                            case .goals: appState.activeSheet = .goalEditor(nil)
                            }
                        } label: {
                            Label(segment == .accounts ? "新账户" : (segment == .flow ? "记分配" : "新目标"), systemImage: "plus")
                        }
                        .adaptivePrimaryButtonStyle()
                    }
                }

                switch segment {
                case .accounts:
                    accountsGrid
                case .flow:
                    flowSection
                case .goals:
                    goalsGrid
                }
            }
            .padding(24)
            .padding(.bottom, 32)
        }
    }

    private var accountsGrid: some View {
        let active = appState.document.activeAccounts
        let archived = appState.document.accounts.filter(\.isArchived)
        let columns = [GridItem(.adaptive(minimum: 290), spacing: 16)]

        return VStack(alignment: .leading, spacing: 16) {
            if active.isEmpty {
                MacCard {
                    VStack(spacing: 10) {
                        Text("还没有添加账户").font(.headline)
                        Text("添加你的银行卡、支付宝或信用卡，支持设置期初余额和卡片颜色。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("添加账户") { appState.activeSheet = .accountEditor(nil) }
                            .adaptivePrimaryButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(active) { acc in accountCard(acc) }
                }
            }

            if !archived.isEmpty {
                DisclosureGroup("已归档账户（\(archived.count)）", isExpanded: $showArchived) {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(archived) { acc in accountCard(acc).opacity(0.68) }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            }
        }
    }

    private func accountCard(_ acc: Account) -> some View {
        let bal = LedgerCalculator.accountBalance(for: acc.id, in: appState.document)
        let stats = LedgerCalculator.accountPeriodStats(
            for: acc.id,
            year: appState.selectedYear,
            month: appState.selectedMonth,
            in: appState.document
        )
        let creditInfo = LedgerCalculator.creditCardInfo(for: acc, in: appState.document)
        let tint = Color(hex: acc.tint)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return ZStack(alignment: .topTrailing) {
            shape
                .fill(
                    LinearGradient(
                        colors: [tint, tint.opacity(0.84), tint.opacity(0.68)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    shape.fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.28), Color.clear],
                            center: .topLeading,
                            startRadius: 8,
                            endRadius: 220
                        )
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )

            Image(systemName: acc.effectiveKind == .credit ? "creditcard.fill" : "building.columns.fill")
                .font(.system(size: 76, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.10))
                .offset(x: 12, y: -10)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(acc.name)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                            if acc.effectiveKind == .credit {
                                Text("信用")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.white.opacity(0.22), in: Capsule())
                            }
                        }
                        Text(acc.tail.isEmpty ? (acc.bank.isEmpty ? acc.effectiveKind.title : acc.bank) : "\(acc.bank)  •••• \(acc.tail)")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.82))
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Button("明细") { appState.jumpToLedger(accountId: acc.id) }
                            .buttonStyle(.plain)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Color.white.opacity(0.20), in: Capsule())

                        Button { appState.activeSheet = .accountEditor(acc) } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Color.white.opacity(0.20), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                MoneyText(bal, hidden: appState.hideAmounts, size: 30, weight: .bold, color: .white)

                // Credit Card Limit & Statement/Due Countdown Strip (C8)
                if let cc = creditInfo {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            if let sd = cc.statementDay {
                                Text("账单 \(sd)日")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.white.opacity(0.18), in: Capsule())
                            }
                            if let dd = cc.dueDay, let left = cc.daysUntilDue {
                                let urgent = left <= 3 && cc.usedAmount > 0
                                let dueText = left == 0 ? "今天还款日(\(dd)日)" : "距还款(\(dd)日) \(left)天"
                                Text(dueText)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(urgent ? Color.black : .white)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(urgent ? Color.yellow : Color.white.opacity(0.22), in: Capsule())
                            }
                            Spacer(minLength: 0)
                            if let avail = cc.availableCredit {
                                Text("可用 \(MoneyMath.format(avail, hidden: appState.hideAmounts))")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }

                        if let limit = cc.creditLimit, limit > 0 {
                            VStack(alignment: .leading, spacing: 4) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.22))
                                        Capsule()
                                            .fill(cc.utilizationRatio >= 0.85 ? Color.yellow : Color.white)
                                            .frame(width: geo.size.width * min(max(cc.utilizationRatio, 0), 1))
                                    }
                                }
                                .frame(height: 5)

                                HStack {
                                    Text("已用 \(MoneyMath.format(cc.usedAmount, hidden: appState.hideAmounts))")
                                    Spacer()
                                    Text("额度 \(MoneyMath.format(limit, hidden: appState.hideAmounts)) (\(Int((cc.utilizationRatio * 100).rounded()))%)")
                                }
                                .font(.caption2.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.86))
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    Text("收 \(MoneyMath.format(stats.income, hidden: appState.hideAmounts))")
                    Text("支 \(MoneyMath.format(stats.expense, hidden: appState.hideAmounts))")
                    if stats.transferIn > 0 { Text("转入 \(MoneyMath.format(stats.transferIn, hidden: appState.hideAmounts))") }
                    if stats.transferOut > 0 { Text("转出 \(MoneyMath.format(stats.transferOut, hidden: appState.hideAmounts))") }
                    Spacer(minLength: 0)
                    if acc.effectiveInitialBalance != 0 {
                        Text("期初 \(MoneyMath.format(acc.effectiveInitialBalance, hidden: appState.hideAmounts))")
                    }
                }
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(18)
        }
        .clipShape(shape)
        .shadow(color: tint.opacity(0.24), radius: 12, x: 0, y: 6)
    }

    private var flowSection: some View {
        let flow = LedgerCalculator.flowOverview(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)

        return VStack(spacing: 16) {
            if flow.count == 0 {
                MacCard {
                    VStack(spacing: 10) {
                        Text("当前周期没有资金分配").font(.headline)
                        Text("记录工资、绩效或奖金的资金分配去向，切换顶部年月即可随时补记往月分配。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("记一笔 / 补记分配") {
                            appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
                        }
                        .adaptivePrimaryButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                MacCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("本期分配总额：\(MoneyMath.format(flow.grandTotal, hidden: appState.hideAmounts))")
                                .font(.headline)
                                .monospacedDigit()
                            Spacer()
                            Text("点击下方去向卡可高亮聚焦").font(.caption).foregroundStyle(.secondary)
                            Button {
                                appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
                            } label: {
                                Label("补记分配", systemImage: "plus.circle.fill")
                            }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                        }
                        HStack(spacing: 10) {
                            ForEach(flow.destinationSummaries) { dest in
                                let selected = highlightedDestId == dest.accountId
                                let tint = Color(hex: dest.tint)
                                Button {
                                    highlightedDestId = selected ? nil : dest.accountId
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(dest.accountName).font(.caption.weight(.semibold))
                                        Text(MoneyMath.format(dest.total, hidden: appState.hideAmounts))
                                            .font(.subheadline.weight(.bold)).monospacedDigit()
                                    }
                                    .foregroundStyle(selected ? .white : tint)
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? tint : tint.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                    }
                }

                let columns = [GridItem(.adaptive(minimum: 340), spacing: 16)]
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(flow.sourceGroups) { group in
                        let items = group.allocations.filter { highlightedDestId == nil || $0.toAccountId == highlightedDestId }
                        if !items.isEmpty {
                            MacCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text(group.source).font(.headline)
                                        Spacer()
                                        Text(MoneyMath.format(group.total, hidden: appState.hideAmounts))
                                            .font(.headline).monospacedDigit()
                                    }
                                    ForEach(items) { al in
                                        let from = appState.document.account(by: al.fromAccountId)
                                        let to = appState.document.account(by: al.toAccountId)
                                        let color = Color(hex: to?.tint ?? "#007aff")
                                        Button {
                                            appState.activeSheet = .allocationEditor(al)
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("\(from?.name ?? "账户") → \(to?.name ?? "账户")")
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(color)
                                                    Text("\(al.date)\(al.note.isEmpty ? "" : " · \(al.note)")")
                                                        .font(.caption).foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                                Text(MoneyMath.format(al.amount, hidden: appState.hideAmounts))
                                                    .font(.subheadline.weight(.bold)).monospacedDigit()
                                                    .foregroundStyle(.primary)
                                            }
                                            .padding(10)
                                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(0.08)))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var goalsGrid: some View {
        let columns = [GridItem(.adaptive(minimum: 320), spacing: 16)]

        return Group {
            if appState.document.goals.isEmpty {
                MacCard {
                    VStack(spacing: 10) {
                        Text("还没有储蓄目标").font(.headline)
                        Text("可按总净值或绑定特定储蓄卡追踪存款目标。").font(.subheadline).foregroundStyle(.secondary)
                        Button("新增储蓄目标") { appState.activeSheet = .goalEditor(nil) }
                            .adaptivePrimaryButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(appState.document.goals) { goal in
                        let p = LedgerCalculator.goalProgress(for: goal, in: appState.document)
                        let scope = goal.accountId.flatMap { appState.document.account(by: $0)?.name } ?? "全部总净值"
                        Button {
                            appState.activeSheet = .goalEditor(goal)
                        } label: {
                            MacCard {
                                HStack(spacing: 16) {
                                    ZStack {
                                        Circle().stroke(Color.primary.opacity(0.08), lineWidth: 7)
                                        Circle()
                                            .trim(from: 0, to: min(max(p.ratio, 0), 1))
                                            .stroke(p.ratio >= 1 ? AppTheme.incomeColor : Color.accentColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                            .rotationEffect(.degrees(-90))
                                        Text(String(format: "%.0f%%", p.ratio * 100))
                                            .font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                                    }
                                    .frame(width: 64, height: 64)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(goal.name).font(.headline)
                                            Spacer()
                                            Text(goal.due).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Text("目标 \(MoneyMath.format(goal.target, hidden: appState.hideAmounts)) · \(scope)")
                                            .font(.caption).foregroundStyle(.secondary)
                                        HStack {
                                            Text("已达 \(MoneyMath.format(p.current, hidden: appState.hideAmounts))").foregroundStyle(AppTheme.incomeColor)
                                            Spacer()
                                            Text(p.remaining > 0 ? "还差 \(MoneyMath.format(p.remaining, hidden: appState.hideAmounts))" : "已达成 🎉")
                                                .foregroundStyle(p.remaining > 0 ? .secondary : AppTheme.incomeColor)
                                        }
                                        .font(.caption.weight(.semibold)).monospacedDigit()
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Asset Editor Sheets (Account, Allocation, Goal)

public struct MacAccountEditorSheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existing: Account?
    @State private var name: String
    @State private var bank: String
    @State private var tail: String
    @State private var tint: String
    @State private var kind: AccountKind
    @State private var initialBalanceText: String
    @State private var creditLimitText: String
    @State private var statementDay: Int
    @State private var dueDay: Int

    public init(existing: Account?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _bank = State(initialValue: existing?.bank ?? "")
        _tail = State(initialValue: existing?.tail ?? "")
        _tint = State(initialValue: existing?.tint ?? "#007aff")
        _kind = State(initialValue: existing?.effectiveKind ?? .debit)
        if let initBal = existing?.initialBalance, initBal != 0 {
            _initialBalanceText = State(initialValue: String(format: "%.2f", initBal))
        } else {
            _initialBalanceText = State(initialValue: "")
        }
        if let lim = existing?.creditLimit, lim > 0 {
            _creditLimitText = State(initialValue: String(format: "%.0f", lim))
        } else {
            _creditLimitText = State(initialValue: "")
        }
        _statementDay = State(initialValue: existing?.statementDay ?? 0)
        _dueDay = State(initialValue: existing?.dueDay ?? 0)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existing == nil ? "新增账户" : "编辑账户").font(.title3.weight(.bold))
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { save() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .adaptivePrimaryButtonStyle()
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(18)

            Divider()

            Form {
                TextField("账户名称", text: $name)
                TextField("银行 / 平台（可选）", text: $bank)
                TextField("尾号（可选）", text: $tail)
                Picker("账户类型", selection: $kind) {
                    ForEach(AccountKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("期初余额（默认 0，负债可填负数）", text: $initialBalanceText)

                if kind == .credit {
                    Section("信用卡额度与账单提醒（可选）") {
                        TextField("信用额度（元，可选）", text: $creditLimitText)
                        Picker("每月账单日", selection: $statementDay) {
                            Text("不设置").tag(0)
                            ForEach(1...31, id: \.self) { Text("每月 \($0) 日").tag($0) }
                        }
                        Picker("每月还款日", selection: $dueDay) {
                            Text("不设置").tag(0)
                            ForEach(1...31, id: \.self) { Text("每月 \($0) 日").tag($0) }
                        }
                    }
                }

                LabeledContent("识别色") {
                    HStack(spacing: 8) {
                        ForEach(AppTheme.accountSwatches, id: \.hex) { s in
                            Button {
                                tint = s.hex
                            } label: {
                                ZStack {
                                    Circle().fill(Color(hex: s.hex)).frame(width: 24, height: 24)
                                    if tint.lowercased() == s.hex.lowercased() {
                                        Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let existing {
                    Section {
                        HStack {
                            Button(existing.isArchived ? "恢复使用" : "归档账户") {
                                appState.archiveAccount(id: existing.id, archived: !existing.isArchived)
                                dismiss()
                            }
                            Spacer()
                            Button("删除账户", role: .destructive) {
                                appState.deleteAccount(id: existing.id)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 460, height: kind == .credit ? 540 : (existing == nil ? 390 : 450))
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let initBal = Double(initialBalanceText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
        let parsedLimit = Double(creditLimitText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
        let acc = Account(
            id: existing?.id ?? ("ac-" + UUID().uuidString.prefix(8).lowercased()),
            name: trimmed,
            bank: bank.trimmingCharacters(in: .whitespacesAndNewlines),
            tail: String(tail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8)),
            tint: tint,
            initialBalance: initBal.map(MoneyMath.round2),
            kind: kind,
            archived: existing?.archived,
            creditLimit: kind == .credit ? parsedLimit : nil,
            statementDay: (kind == .credit && statementDay > 0) ? statementDay : nil,
            dueDay: (kind == .credit && dueDay > 0) ? dueDay : nil
        )
        appState.upsertAccount(acc)
        dismiss()
    }
}

public struct MacAllocationEditorSheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existing: Allocation?
    private let targetHint: String?
    @State private var amountText: String
    @State private var date: Date
    @State private var source: String
    @State private var fromAccountId: String
    @State private var toAccountId: String
    @State private var note: String

    public init(existing: Allocation?, defaultYear: Int? = nil, defaultMonth: Int? = nil) {
        self.existing = existing
        _amountText = State(initialValue: existing.map { String(format: "%.2f", $0.amount).replacingOccurrences(of: ".00", with: "") } ?? "")

        let initialDate: Date
        var hint: String? = nil
        let now = Date()
        let cal = Calendar.current
        let nowY = cal.component(.year, from: now)
        let nowM = cal.component(.month, from: now)
        if let existing, let parsed = LedgerDate.date(from: existing.date) {
            initialDate = parsed
        } else if let y = defaultYear, let m = defaultMonth, y > 0, m > 0 {
            if y == nowY && m == nowM {
                initialDate = now
            } else {
                let day = min(15, LedgerDate.daysInMonth(year: y, month: m, calendar: cal))
                let iso = String(format: "%04d-%02d-%02d", y, m, day)
                initialDate = LedgerDate.date(from: iso, calendar: cal) ?? now
                hint = "默认已定位到当前查看的 \(String(y))年\(m)月，可自由调整日期补记往月分配。"
            }
        } else if let y = defaultYear, y > 0, y != nowY {
            let iso = String(format: "%04d-12-15", y)
            initialDate = LedgerDate.date(from: iso, calendar: cal) ?? now
            hint = "默认已定位到 \(String(y))年，可自由调整具体月份与日期补记。"
        } else {
            initialDate = now
        }
        self.targetHint = hint
        _date = State(initialValue: initialDate)
        _source = State(initialValue: existing?.source ?? "工资")
        _fromAccountId = State(initialValue: existing?.fromAccountId ?? "")
        _toAccountId = State(initialValue: existing?.toAccountId ?? "")
        _note = State(initialValue: existing?.note ?? "")
    }

    public var body: some View {
        let accounts = appState.document.activeAccounts
        let sources = Array(Set(["工资", "绩效", "奖金", "储蓄", "其他"] + appState.document.incomeCategories)).sorted()

        VStack(spacing: 0) {
            HStack {
                Text(existing == nil ? "记一笔资金分配" : "编辑资金分配").font(.title3.weight(.bold))
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { save() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .adaptivePrimaryButtonStyle()
                    .disabled(MoneyMath.parseAmount(amountText) == nil || fromAccountId.isEmpty || toAccountId.isEmpty)
            }
            .padding(18)

            Divider()

            Form {
                Section {
                    TextField("分配金额（元）", text: $amountText)
                    DatePicker("日期（支持补记往月）", selection: $date, displayedComponents: .date)
                    if let targetHint {
                        Text(targetHint)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Section {
                    Picker("来源", selection: $source) {
                        ForEach(sources, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("来源账户", selection: $fromAccountId) {
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                    Picker("去向账户", selection: $toAccountId) {
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                    TextField("备注", text: $note)
                }

                if let existing {
                    Section {
                        Button("删除分配", role: .destructive) {
                            appState.deleteAllocation(id: existing.id)
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 450, height: targetHint == nil ? 430 : 460)
        .onAppear {
            if fromAccountId.isEmpty { fromAccountId = accounts.first?.id ?? "" }
            if toAccountId.isEmpty { toAccountId = accounts.dropFirst().first?.id ?? accounts.first?.id ?? "" }
        }
    }

    private func save() {
        guard let amount = MoneyMath.parseAmount(amountText), !fromAccountId.isEmpty, !toAccountId.isEmpty else { return }
        let al = Allocation(
            id: existing?.id ?? ("al-" + UUID().uuidString.lowercased()),
            date: LedgerDate.isoString(from: date),
            source: source,
            fromAccountId: fromAccountId,
            toAccountId: toAccountId,
            amount: amount,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: existing?.createdAt ?? Date().timeIntervalSince1970
        )
        appState.upsertAllocation(al)
        dismiss()
    }
}

public struct MacGoalEditorSheet: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existing: SavingsGoal?
    @State private var name: String
    @State private var targetText: String
    @State private var dueDate: Date
    @State private var boundAccountId: String

    public init(existing: SavingsGoal?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _targetText = State(initialValue: existing.map { String(format: "%.0f", $0.target) } ?? "")
        _dueDate = State(initialValue: existing.flatMap { LedgerDate.date(from: $0.due) } ?? Calendar.current.date(byAdding: .month, value: 6, to: Date()) ?? Date())
        _boundAccountId = State(initialValue: existing?.accountId ?? "")
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existing == nil ? "新增储蓄目标" : "编辑储蓄目标").font(.title3.weight(.bold))
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { save() }
                    .adaptivePrimaryButtonStyle()
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || MoneyMath.parseAmount(targetText) == nil)
            }
            .padding(18)

            Divider()

            Form {
                TextField("目标名称", text: $name)
                TextField("目标金额（元）", text: $targetText)
                DatePicker("截止日期", selection: $dueDate, displayedComponents: .date)
                Picker("追踪口径", selection: $boundAccountId) {
                    Text("全部总净值").tag("")
                    ForEach(appState.document.activeAccounts) { Text("仅追踪「\($0.name)」").tag($0.id) }
                }

                if let existing {
                    Section {
                        Button("删除目标", role: .destructive) {
                            appState.deleteGoal(id: existing.id)
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 420, height: 340)
    }

    private func save() {
        guard let target = MoneyMath.parseAmount(targetText) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let g = SavingsGoal(
            id: existing?.id ?? ("g-" + UUID().uuidString.prefix(8).lowercased()),
            name: trimmed,
            target: target,
            due: LedgerDate.isoString(from: dueDate),
            accountId: boundAccountId.isEmpty ? nil : boundAccountId
        )
        appState.upsertGoal(g)
        dismiss()
    }
}
