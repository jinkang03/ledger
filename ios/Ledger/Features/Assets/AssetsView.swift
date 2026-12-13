import SwiftUI

public enum AssetsSegment: String, CaseIterable, Identifiable {
    case accounts = "账户"
    case flow = "资金流向"
    case goals = "储蓄目标"

    public var id: String { rawValue }
}

public struct AssetsView: View {
    @Environment(AppState.self) private var appState
    @State private var segment: AssetsSegment = .accounts
    @State private var highlightedDestAccountId: String? = nil
    @State private var showArchivedAccounts = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let netWorth = LedgerCalculator.netWorth(in: state.document)
        let years = Array(Set(LedgerCalculator.availableYears(in: state.document) + [state.selectedYear, state.selectedYear - 1])).sorted(by: >)

        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    LazyVStack(spacing: 16) {
                        netWorthHeroCard(netWorth: netWorth)

                        Picker("资产视角", selection: $segment) {
                            ForEach(AssetsSegment.allCases) { seg in
                                Text(seg.rawValue).tag(seg)
                            }
                        }
                        .pickerStyle(.segmented)

                        switch segment {
                        case .accounts:
                            accountsSection
                        case .flow:
                            PeriodPickerBar(
                                year: $state.selectedYear,
                                month: $state.selectedMonth,
                                availableYears: years
                            )
                            .onChange(of: state.selectedYear) { _, _ in state.syncPeriodToFilter() }
                            .onChange(of: state.selectedMonth) { _, _ in state.syncPeriodToFilter() }

                            flowSection
                        case .goals:
                            goalsSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 110)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("资产")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Haptics.selection()
                        state.hideAmounts.toggle()
                    } label: {
                        Image(systemName: state.hideAmounts ? "eye.slash.fill" : "eye.fill")
                    }

                    Button {
                        Haptics.light()
                        switch segment {
                        case .accounts:
                            state.activeSheet = .accountEditor(nil)
                        case .flow:
                            state.activeSheet = .allocationEditor(nil, defaultYear: state.selectedYear, defaultMonth: state.selectedMonth)
                        case .goals:
                            state.activeSheet = .goalEditor(nil)
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新增")
                }
            }
        }
    }

    // MARK: - Net Worth Hero Card

    private func netWorthHeroCard(netWorth: Double) -> some View {
        let debitTotal = appState.document.accounts
            .filter { $0.effectiveKind == .debit }
            .reduce(0.0) { $0 + LedgerCalculator.accountBalance(for: $1.id, in: appState.document) }
        let creditTotal = appState.document.accounts
            .filter { $0.effectiveKind == .credit }
            .reduce(0.0) { $0 + LedgerCalculator.accountBalance(for: $1.id, in: appState.document) }

        return LedgerCard(padding: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("总净资产")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(appState.document.activeAccounts.count) 个常用账户")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                MoneyText(
                    netWorth,
                    hidden: appState.hideAmounts,
                    size: 36,
                    weight: .bold,
                    color: netWorth >= 0 ? .primary : AppTheme.expenseColor
                )

                if creditTotal != 0 {
                    HStack(spacing: 16) {
                        Text("储蓄账户 \(MoneyMath.format(debitTotal, hidden: appState.hideAmounts))")
                        Text("信用/负债 \(MoneyMath.format(creditTotal, hidden: appState.hideAmounts))")
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Accounts (Wallet Style)

    private var accountsSection: some View {
        let active = appState.document.activeAccounts
        let archived = appState.document.accounts.filter(\.isArchived)

        return VStack(spacing: 12) {
            if active.isEmpty {
                LedgerCard {
                    VStack(spacing: 12) {
                        Image(systemName: "creditcard")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("还没有添加账户")
                            .font(.headline)
                        Text("添加工资卡、生活卡、储蓄卡或信用卡，随时掌握每张卡的真实余额。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            Haptics.light()
                            appState.activeSheet = .accountEditor(nil)
                        } label: {
                            Label("添加第一个账户", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else {
                ForEach(active) { acc in
                    accountCard(acc)
                }
            }

            if !archived.isEmpty {
                DisclosureGroup("已归档账户（\(archived.count)）", isExpanded: $showArchivedAccounts) {
                    VStack(spacing: 10) {
                        ForEach(archived) { acc in
                            accountCard(acc)
                                .opacity(0.7)
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            }
        }
    }

    private func accountCard(_ acc: Account) -> some View {
        let balance = LedgerCalculator.accountBalance(for: acc.id, in: appState.document)
        let stats = LedgerCalculator.accountPeriodStats(
            for: acc.id,
            year: appState.selectedYear,
            month: appState.selectedMonth,
            in: appState.document
        )
        let creditInfo = LedgerCalculator.creditCardInfo(for: acc, in: appState.document)
        let tintColor = Color(hex: acc.tint)
        let cardShape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return ZStack(alignment: .topTrailing) {
            // Apple Wallet full-color luminous gradient surface
            cardShape
                .fill(
                    LinearGradient(
                        colors: [tintColor, tintColor.opacity(0.82), tintColor.opacity(0.66)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    cardShape.fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.28), Color.clear],
                            center: .topLeading,
                            startRadius: 10,
                            endRadius: 240
                        )
                    )
                )
                .overlay(
                    cardShape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )

            // Subtle Apple Wallet watermark glyph
            Image(systemName: acc.effectiveKind == .credit ? "creditcard.fill" : "building.columns.fill")
                .font(.system(size: 86, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.10))
                .offset(x: 16, y: -12)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(acc.name)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                            if acc.effectiveKind == .credit {
                                Text("信用账户")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.white.opacity(0.22), in: Capsule())
                            }
                        }
                        Text(walletBankLine(acc))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.82))
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        Button {
                            Haptics.selection()
                            appState.jumpToLedger(accountId: acc.id)
                        } label: {
                            Text("明细")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.20), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.light()
                            appState.activeSheet = .accountEditor(acc)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.white.opacity(0.20), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("编辑账户")
                    }
                }

                MoneyText(
                    balance,
                    hidden: appState.hideAmounts,
                    size: 32,
                    weight: .bold,
                    color: .white
                )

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

                // Frosted bottom telemetry bar
                HStack(spacing: 12) {
                    Text("收 \(MoneyMath.format(stats.income, hidden: appState.hideAmounts))")
                    Text("支 \(MoneyMath.format(stats.expense, hidden: appState.hideAmounts))")
                    if stats.transferIn > 0 {
                        Text("转入 \(MoneyMath.format(stats.transferIn, hidden: appState.hideAmounts))")
                    }
                    if stats.transferOut > 0 {
                        Text("转出 \(MoneyMath.format(stats.transferOut, hidden: appState.hideAmounts))")
                    }
                    Spacer(minLength: 0)
                    if acc.effectiveInitialBalance != 0 {
                        Text("期初 \(MoneyMath.format(acc.effectiveInitialBalance, hidden: appState.hideAmounts))")
                    }
                }
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(18)
        }
        .clipShape(cardShape)
        .shadow(color: tintColor.opacity(0.28), radius: 14, x: 0, y: 8)
    }

    private func walletBankLine(_ acc: Account) -> String {
        let bank = acc.bank.isEmpty ? acc.effectiveKind.title : acc.bank
        return acc.tail.isEmpty ? bank : "\(bank)  •••• \(acc.tail)"
    }

    // MARK: - Vertical Interactive Flow Section

    private var flowSection: some View {
        let flow = LedgerCalculator.flowOverview(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)

        return VStack(spacing: 14) {
            if flow.count == 0 {
                LedgerCard {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("当前周期没有资金分配")
                            .font(.headline)
                        Text("记录工资、绩效或奖金打算划入哪张卡；切到任意往月也可随时补记。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            Haptics.light()
                            appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
                        } label: {
                            Label(appState.selectedMonth == 0 ? "记一笔资金分配" : "为 \(appState.selectedMonth) 月记一笔分配", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else {
                // Summary & Destination Filter Pills
                LedgerCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("本期分配总额")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                MoneyText(flow.grandTotal, hidden: appState.hideAmounts, size: 26, weight: .bold)
                            }
                            Spacer()
                            Button {
                                Haptics.light()
                                appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
                            } label: {
                                Label("补记分配", systemImage: "plus")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.glass)
                        }

                        Text("按去向账户汇总（点击可聚焦高亮）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(flow.destinationSummaries) { dest in
                                    let selected = highlightedDestAccountId == dest.accountId
                                    let tint = Color(hex: dest.tint)
                                    Button {
                                        Haptics.selection()
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            highlightedDestAccountId = selected ? nil : dest.accountId
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(dest.accountName)
                                                .font(.caption.weight(.semibold))
                                            Text(MoneyMath.format(dest.total, hidden: appState.hideAmounts))
                                                .font(.subheadline.weight(.bold))
                                                .monospacedDigit()
                                        }
                                        .foregroundStyle(selected ? .white : tint)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(selected ? tint : tint.opacity(0.12))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Vertical Source Groups -> Allocation Cards
                ForEach(flow.sourceGroups) { group in
                    let filteredAllocs = group.allocations.filter {
                        highlightedDestAccountId == nil || $0.toAccountId == highlightedDestAccountId
                    }
                    if !filteredAllocs.isEmpty {
                        LedgerCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    HStack(spacing: 8) {
                                        Image(systemName: "arrow.down.right.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                        Text(group.source)
                                            .font(.headline)
                                    }
                                    Spacer()
                                    Text(MoneyMath.format(group.total, hidden: appState.hideAmounts))
                                        .font(.headline.weight(.bold))
                                        .monospacedDigit()
                                }

                                if !group.fromAccountNames.isEmpty {
                                    Text("来源卡：\(group.fromAccountNames.joined(separator: "、"))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                ForEach(filteredAllocs) { al in
                                    let fromAcc = appState.document.account(by: al.fromAccountId)
                                    let toAcc = appState.document.account(by: al.toAccountId)
                                    let destColor = Color(hex: toAcc?.tint ?? "#007aff")

                                    Button {
                                        Haptics.light()
                                        appState.activeSheet = .allocationEditor(al)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 6) {
                                                    Text(fromAcc?.name ?? "账户")
                                                        .foregroundStyle(.secondary)
                                                    Image(systemName: "arrow.right")
                                                        .font(.caption2)
                                                        .foregroundStyle(destColor)
                                                    Text(toAcc?.name ?? "账户")
                                                        .fontWeight(.semibold)
                                                        .foregroundStyle(destColor)
                                                }
                                                .font(.subheadline)

                                                Text("\(al.date)\(al.note.isEmpty ? "" : " · \(al.note)")")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Spacer()

                                            Text(MoneyMath.format(al.amount, hidden: appState.hideAmounts))
                                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                                .monospacedDigit()
                                                .foregroundStyle(.primary)
                                        }
                                        .padding(12)
                                        .contentShape(Rectangle())
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(destColor.opacity(0.08))
                                        )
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

    // MARK: - Savings Goals Section

    private var goalsSection: some View {
        VStack(spacing: 12) {
            if appState.document.goals.isEmpty {
                LedgerCard {
                    VStack(spacing: 12) {
                        Image(systemName: "target")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("还没有设定储蓄目标")
                            .font(.headline)
                        Text("设定年底存款目标或指定某张储蓄卡的阶段目标，实时追踪达成进度。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            Haptics.light()
                            appState.activeSheet = .goalEditor(nil)
                        } label: {
                            Label("新增储蓄目标", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else {
                ForEach(appState.document.goals) { goal in
                    let progress = LedgerCalculator.goalProgress(for: goal, in: appState.document)
                    let clamped = min(max(progress.ratio, 0), 1)
                    let scopeLabel = goal.accountId.flatMap { appState.document.account(by: $0)?.name } ?? "全部总净值"

                    Button {
                        Haptics.light()
                        appState.activeSheet = .goalEditor(goal)
                    } label: {
                        LedgerCard {
                            HStack(spacing: 16) {
                                ZStack {
                                    Circle()
                                        .stroke(Color.primary.opacity(0.08), lineWidth: 7)
                                    Circle()
                                        .trim(from: 0, to: clamped)
                                        .stroke(
                                            progress.ratio >= 1 ? AppTheme.incomeColor : Color.accentColor,
                                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                                        )
                                        .rotationEffect(.degrees(-90))
                                    Text(String(format: "%.0f%%", progress.ratio * 100))
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                }
                                .frame(width: 66, height: 66)

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(goal.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if !goal.due.isEmpty {
                                            Text(goal.due)
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    Text("目标 \(MoneyMath.format(goal.target, hidden: appState.hideAmounts)) · 口径：\(scopeLabel)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                    HStack {
                                        Text("已达 \(MoneyMath.format(progress.current, hidden: appState.hideAmounts))")
                                            .foregroundStyle(AppTheme.incomeColor)
                                        Spacer()
                                        Text(progress.remaining > 0 ? "还差 \(MoneyMath.format(progress.remaining, hidden: appState.hideAmounts))" : "已达成 🎉")
                                            .foregroundStyle(progress.remaining > 0 ? .secondary : AppTheme.incomeColor)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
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
