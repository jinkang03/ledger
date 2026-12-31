import SwiftUI

public enum AssetsSegment: String, CaseIterable, Identifiable {
    case accounts = "账户"
    case flow = "资金流向"
    case goals = "储蓄"

    public var id: String { rawValue }
}

public struct AssetsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedIncome: Transaction?
    @State private var showArchivedAccounts = false

    private var accent: Color { appState.accentColor(for: colorScheme) }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let netWorth = state.cachedSummary.netWorth
        let years = Array(Set(state.cachedSummary.years + [state.selectedYear, state.selectedYear - 1])).sorted(by: >)

        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    LazyVStack(spacing: 16) {
                        netWorthHeroCard(netWorth: netWorth)
                        LedgerCard(padding: 12) {
                            let columns = Array(
                                repeating: GridItem(.flexible(), spacing: 8),
                                count: typeSize >= .xxLarge ? 2 : 4
                            )
                            LazyVGrid(columns: columns, spacing: 8) {
                                NavigationLink { ReconcileAccounts() } label: {
                                    quickActionTile(title: "对账", systemImage: "checkmark.seal", tint: accent)
                                }
                                .buttonStyle(.plain)

                                NavigationLink { LoanList() } label: {
                                    quickActionTile(title: "贷款", systemImage: "building.columns", tint: AppTheme.transferColor)
                                }
                                .buttonStyle(.plain)

                                NavigationLink { IncomeDistribution() } label: {
                                    quickActionTile(title: "分配收入", systemImage: "arrow.triangle.branch", tint: AppTheme.incomeColor)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.selection()
                                    state.selectedAssetsSegment = .goals
                                } label: {
                                    quickActionTile(
                                        title: "存钱",
                                        systemImage: "target",
                                        tint: accent,
                                        isActive: state.selectedAssetsSegment == .goals
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(state.selectedAssetsSegment == .goals ? .isSelected : [])
                            }
                        }

                        Picker("资产视角", selection: $state.selectedAssetsSegment) {
                            ForEach(AssetsSegment.allCases) { seg in
                                Text(seg.rawValue).tag(seg)
                            }
                        }
                        .pickerStyle(.segmented)

                        switch state.selectedAssetsSegment {
                        case .accounts:
                            accountsSection
                        case .flow:
                            PeriodPickerBar(
                                year: $state.selectedYear,
                                month: $state.selectedMonth,
                                availableYears: years
                            )
                            .onChange(of: state.selectedYear) { _, _ in
                                appState.flowDestination = nil
                                state.syncPeriodToFilter()
                            }
                            .onChange(of: state.selectedMonth) { _, _ in
                                appState.flowDestination = nil
                                state.syncPeriodToFilter()
                            }

                            flowSection
                        case .goals:
                            goalsSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 140)
                }
                .scrollIndicators(.hidden)
            }
            .onChange(of: state.bookID) { _, _ in state.flowDestination = nil }
            .sheet(item: $selectedIncome) { tx in
                NavigationStack { IncomePlanner(income: tx).toolbar { Button("关闭") { selectedIncome = nil } } }
            }
            .navigationTitle("资产")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    QuickEntryButton(inToolbar: true, iconOnly: typeSize.isAccessibilitySize)
                        .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Haptics.selection()
                        state.hideAmounts.toggle()
                    } label: {
                        Image(systemName: state.hideAmounts ? "eye.slash" : "eye")
                    }
                    .accessibilityLabel(state.hideAmounts ? "显示金额" : "隐藏金额")

                    Button {
                        Haptics.light()
                        switch state.selectedAssetsSegment {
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

    // MARK: - Quick Action Tile

    private func quickActionTile(title: String, systemImage: String, tint: Color, isActive: Bool = false) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(isActive ? tint : tint.opacity(colorScheme == .dark ? 0.22 : 0.13))
                    .frame(width: 38, height: 38)
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isActive ? appState.onAccentForeground(for: colorScheme) : tint)
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isActive ? tint : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isActive ? tint.opacity(colorScheme == .dark ? 0.16 : 0.09) : Color.clear)
        )
        .contentShape(Rectangle())
    }

    // MARK: - Net Worth Hero Card

    private func netWorthHeroCard(netWorth: Double) -> some View {
        let debitTotal = appState.document.accounts
            .filter { $0.effectiveKind == .debit }
            .reduce(0.0) { $0 + LedgerCalculator.accountBalance(for: $1.id, in: appState.document, asOf: appState.today) }
        let creditTotal = appState.document.accounts
            .filter { $0.effectiveKind == .credit }
            .reduce(0.0) { $0 + LedgerCalculator.accountBalance(for: $1.id, in: appState.document, asOf: appState.today) }
        let loanRemainingCents = appState.planResult?.loans.reduce(Int64(0)) { $0 + $1.remaining } ?? 0
        let loanRemaining = MoneyMath.fromCents(loanRemainingCents)

        return LedgerCard(padding: 20) {
            VStack(alignment: .leading, spacing: 10) {
                let heroHeaderLayout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                heroHeaderLayout {
                    Text("账面净资产（账户合计）")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                        .minimumScaleFactor(0.8)
                    if typeSize < .xxLarge { Spacer(minLength: 4) }
                    Text("\(appState.document.activeAccounts.count) 个常用账户")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                MoneyText(
                    netWorth,
                    hidden: appState.hideAmounts,
                    size: 36,
                    weight: .bold,
                    color: (appState.hideAmounts || netWorth >= 0) ? .primary : AppTheme.expenseColor
                )

                VStack(alignment: .leading, spacing: 5) {
                    if !appState.hideAmounts && creditTotal != 0 {
                        let subLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                            : AnyLayout(HStackLayout(spacing: 14))
                        subLayout {
                            Text("储蓄账户 \(MoneyMath.format(debitTotal, hidden: appState.hideAmounts))")
                                .lineLimit(1).minimumScaleFactor(0.75)
                            Text(creditTotal < 0
                                 ? "信用欠款 \(MoneyMath.format(abs(creditTotal), hidden: appState.hideAmounts))"
                                 : "信用溢缴 +\(MoneyMath.format(creditTotal, hidden: appState.hideAmounts))")
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    if !appState.hideAmounts && loanRemainingCents > 0 {
                        let estimatedAfterLoans = MoneyMath.round2(netWorth - loanRemaining)
                        let subLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                            : AnyLayout(HStackLayout(spacing: 14))
                        subLayout {
                            Text("贷款剩余本金 \(MoneyMath.format(loanRemaining, hidden: appState.hideAmounts))")
                                .lineLimit(1).minimumScaleFactor(0.75)
                            Text("扣贷款估算净值 \(MoneyMath.format(estimatedAfterLoans, hidden: appState.hideAmounts))")
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        Text("贷款本金独立核算，不与上方信用账户重复扣减。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let p = appState.planResult {
                        Divider().padding(.vertical, 2)
                        let planLineLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        planLineLayout {
                            Text("参与发薪计算余额 \(appState.cash(p.balance)) · 已预留 \(appState.cash(p.reserve))")
                            if typeSize < .xxLarge { Spacer(minLength: 4) }
                            NavigationLink { PlanSettings() } label: {
                                HStack(spacing: 3) {
                                    Text("调整")
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(accent.opacity(0.12), in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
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
                                .foregroundStyle(appState.onAccentForeground(for: colorScheme))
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
                                .saturation(0.45)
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
        let balance = LedgerCalculator.accountBalance(for: acc.id, in: appState.document, asOf: appState.today)
        let stats = LedgerCalculator.accountPeriodStats(
            for: acc.id,
            year: appState.selectedYear,
            month: appState.selectedMonth,
            in: appState.document,
            asOf: appState.today
        )
        let now = LedgerDate.date(from: appState.today) ?? Date()
        let creditInfo = LedgerCalculator.creditCardInfo(for: acc, in: appState.document, now: now)
        let normalizedHex = acc.tint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tintColor = (colorScheme == .dark && (normalizedHex == "#636366" || normalizedHex == "636366"))
            ? Color(hex: "#98989d")
            : Color(hex: acc.tint)

        return LedgerCard(padding: 18, moodTint: tintColor) {
            VStack(alignment: .leading, spacing: 14) {
                let cardHeaderLayout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                cardHeaderLayout {
                    VStack(alignment: .leading, spacing: 3) {
                        let nameBadgeLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 6))
                        nameBadgeLayout {
                            HStack(spacing: 6) {
                                Image(systemName: acc.effectiveKind == .credit ? "creditcard.fill" : "building.columns.fill")
                                    .foregroundStyle(tintColor).accessibilityHidden(true)
                                Text(acc.name)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            HStack(spacing: 5) {
                                if acc.effectiveKind == .credit {
                                    Text("信用账户")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.13), in: Capsule())
                                }
                                if acc.isArchived {
                                    Text("已归档")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                        Text(walletBankLine(acc))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                    }

                    if typeSize < .xxLarge { Spacer(minLength: 4) }

                    HStack(spacing: 4) {
                        Button {
                            Haptics.selection()
                            appState.jumpToLedger(accountId: acc.id)
                        } label: {
                            Text("明细")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.light()
                            appState.activeSheet = .accountEditor(acc)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                                .frame(width: 30, height: 30)
                                .background(Color.secondary.opacity(0.12), in: Circle())
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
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
                    color: .primary
                )

                // Credit Card Limit & Statement/Due Countdown Strip (C8)
                if let cc = creditInfo {
                    VStack(alignment: .leading, spacing: 6) {
                        let ccStripLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                            : AnyLayout(HStackLayout(spacing: 6))
                        ccStripLayout {
                            if let sd = cc.statementDay {
                                Text("账单 \(sd)日")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.12), in: Capsule())
                            }
                            if let dd = cc.dueDay, let left = cc.daysUntilDue {
                                let urgent = !appState.hideAmounts && left <= 3 && appState.document.statementDue(acc, now: now) > 0
                                let urgentColor = left == 0 ? AppTheme.expenseColor : AppTheme.warningColor
                                let dueText = left == 0 ? "今天还款日(\(dd)日)" : "距还款(\(dd)日) \(left)天"
                                Text(dueText)
                                    .font(.caption2.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(urgent ? urgentColor : .primary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(
                                        urgent ? urgentColor.opacity(colorScheme == .dark ? 0.24 : 0.14) : Color.secondary.opacity(0.13),
                                        in: Capsule()
                                    )
                            }
                            if typeSize < .xxLarge { Spacer(minLength: 4) }
                            if let avail = cc.availableCredit {
                                Text("可用 \(MoneyMath.format(avail, hidden: appState.hideAmounts))")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                        }

                        let billed = appState.document.statementDue(acc, now: now)
                        if cc.statementDay != nil {
                            let billedLayout = typeSize >= .xxLarge
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                : AnyLayout(HStackLayout(spacing: 4))
                            billedLayout {
                                Text("本期估算待还 " + appState.money(billed))
                                if typeSize < .xxLarge { Text("·").foregroundStyle(.secondary) }
                                Text("未出账 " + appState.money(max(0, cc.usedAmount - billed)))
                            }
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        }
                        if let limit = cc.creditLimit, limit > 0, !appState.hideAmounts {
                            VStack(alignment: .leading, spacing: 4) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.secondary.opacity(0.13))
                                        Capsule()
                                            .fill(cc.utilizationRatio >= 1.0 ? AppTheme.expenseColor : (cc.utilizationRatio >= 0.85 ? AppTheme.warningColor : accent))
                                            .frame(width: geo.size.width * min(max(cc.utilizationRatio, 0), 1))
                                    }
                                }
                                .frame(height: 5)

                                let limitRowLayout = typeSize >= .xxLarge
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                    : AnyLayout(HStackLayout(spacing: 8))
                                limitRowLayout {
                                    Text("已用 \(MoneyMath.format(cc.usedAmount, hidden: appState.hideAmounts))")
                                    if typeSize < .xxLarge { Spacer() }
                                    Text("额度 \(MoneyMath.format(limit, hidden: appState.hideAmounts)) (\(Int((cc.utilizationRatio * 100).rounded()))%)")
                                }
                                .font(.caption2.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }

                Divider()
                let periodPrefix = appState.selectedMonth == 0 ? "\(String(appState.selectedYear))年" : "\(appState.selectedMonth)月"
                if typeSize >= .xxLarge {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(periodPrefix)收 " + appState.money(stats.income))
                        Text("\(periodPrefix)支 " + appState.money(stats.expense))
                        if stats.transferIn > 0 { Text("转入 " + appState.money(stats.transferIn)) }
                        if stats.transferOut > 0 { Text("转出 " + appState.money(stats.transferOut)) }
                        if acc.effectiveInitialBalance != 0 { Text("期初 " + appState.money(acc.effectiveInitialBalance)) }
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), alignment: .leading)], alignment: .leading, spacing: 6) {
                        Text("\(periodPrefix)收 " + appState.money(stats.income))
                        Text("\(periodPrefix)支 " + appState.money(stats.expense))
                        if stats.transferIn > 0 { Text("转入 " + appState.money(stats.transferIn)) }
                        if stats.transferOut > 0 { Text("转出 " + appState.money(stats.transferOut)) }
                        if acc.effectiveInitialBalance != 0 { Text("期初 " + appState.money(acc.effectiveInitialBalance)) }
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private func walletBankLine(_ acc: Account) -> String {
        let bank = acc.bank.isEmpty ? acc.effectiveKind.title : acc.bank
        return acc.tail.isEmpty ? bank : "\(bank)  •••• \(acc.tail)"
    }

    // MARK: - Vertical Interactive Flow Section

    private var legacyAllocation: some View {
        Button {
            Haptics.light()
            appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
        } label: {
            Text("补录旧计划")
                .font(.caption.weight(.semibold))
                .frame(minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)
    }

    private var flowSection: some View {
        let flow = LedgerCalculator.flowOverview(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)

        let focus = flow.destinationSummaries.contains { $0.accountId == appState.flowDestination } ? appState.flowDestination : nil
        return VStack(spacing: 14) {
            IncomeTreeCard(tree: appState.incomeTree)
            if flow.count == 0 {
                LedgerCard {
                    let emptyActionLayout = typeSize >= .xxLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 10))
                    VStack(alignment: .leading, spacing: 10) {
                        Text("本期暂无已保存的资金分配明细")
                            .font(.subheadline.weight(.semibold))
                        Text("点击上方收入节点可按收入分配去向，或切到往月补录旧计划。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        emptyActionLayout {
                            NavigationLink {
                                IncomeDistribution()
                            } label: {
                                Text("分配到账收入")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(appState.onAccentForeground(for: colorScheme))
                                    .frame(minHeight: 28)
                            }
                            .buttonStyle(.glassProminent)
                            .frame(minHeight: 44)
                            legacyAllocation
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                // Summary & Destination Filter Pills
                LedgerCard {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("按计划日期汇总 · 含独立补录")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                MoneyText(flow.grandTotal, hidden: appState.hideAmounts, size: 26, weight: .bold)
                            }
                            let flowActionLayout = typeSize >= .xxLarge
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                : AnyLayout(HStackLayout(spacing: 8))
                            flowActionLayout {
                                NavigationLink { IncomeDistribution() } label: {
                                    Label("分配收入", systemImage: "slider.horizontal.3")
                                        .font(.caption.weight(.semibold))
                                        .frame(minHeight: 28)
                                }
                                .buttonStyle(.glass)
                                .frame(minHeight: 44)
                                legacyAllocation
                            }
                        }

                        if let focus, let name = flow.destinationSummaries.first(where: { $0.accountId == focus })?.accountName {
                            let focusLayout = typeSize >= .xxLarge
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                : AnyLayout(HStackLayout(spacing: 8))
                            focusLayout {
                                Text("只看 " + name).font(.subheadline.bold())
                                if typeSize < .xxLarge { Spacer() }
                                Button {
                                    Haptics.selection()
                                    appState.flowDestination = nil
                                } label: {
                                    Text("显示全部去向")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(accent)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(accent.opacity(0.12), in: Capsule())
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text("按去向账户汇总（点击可聚焦高亮）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(flow.destinationSummaries) { dest in
                                    let selected = focus == dest.accountId
                                    let destColor = Color(hex: dest.tint)
                                    Button {
                                        Haptics.selection()
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            appState.flowDestination = selected ? nil : dest.accountId
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 5) {
                                                Circle()
                                                    .fill(selected ? appState.onAccentForeground(for: colorScheme) : destColor)
                                                    .frame(width: 8, height: 8)
                                                Text(dest.accountName)
                                                    .font(.caption.weight(.semibold))
                                            }
                                            Text(MoneyMath.format(dest.total, hidden: appState.hideAmounts))
                                                .font(.subheadline.weight(.bold))
                                                .monospacedDigit()
                                        }
                                        .foregroundStyle(selected ? appState.onAccentForeground(for: colorScheme) : Color.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .frame(minHeight: 44)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(selected ? accent : destColor.opacity(0.12))
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }
                    }
                }

                // Vertical Source Groups -> Allocation Cards
                ForEach(flow.sourceGroups) { group in
                    let filteredAllocs = group.allocations.filter {
                        focus == nil || $0.toAccountId == focus
                    }
                    if !filteredAllocs.isEmpty {
                        let filteredTotal = MoneyMath.fromCents(filteredAllocs.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) })
                        let filteredFromNames = Array(Set(filteredAllocs.compactMap { appState.document.account(by: $0.fromAccountId)?.name })).sorted()
                        LedgerCard {
                            VStack(alignment: .leading, spacing: 12) {
                                let groupHeaderLayout = typeSize >= .xxLarge
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                    : AnyLayout(HStackLayout(spacing: 8))
                                groupHeaderLayout {
                                    HStack(spacing: 8) {
                                        Image(systemName: "arrow.down.right.circle.fill")
                                            .foregroundStyle(accent)
                                        Text(group.source)
                                            .font(.headline)
                                    }
                                    if typeSize < .xxLarge { Spacer() }
                                    Text(MoneyMath.format(filteredTotal, hidden: appState.hideAmounts))
                                        .font(.headline.weight(.bold))
                                        .monospacedDigit()
                                }

                                if !filteredFromNames.isEmpty {
                                    Text("来源卡：\(filteredFromNames.joined(separator: "、"))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                ForEach(filteredAllocs) { al in
                                    let fromAcc = appState.document.account(by: al.fromAccountId)
                                    let toAcc = appState.document.account(by: al.toAccountId)
                                    let destColor = Color(hex: toAcc?.tint ?? "#007aff")
                                    let allocRowLayout = typeSize >= .xxLarge
                                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                        : AnyLayout(HStackLayout(spacing: 8))

                                    Button {
                                        Haptics.light()
                                        if let id = appState.document.incomeReference(for: al),
                                           let tx = appState.document.transactions.first(where: { $0.id == id }) {
                                            selectedIncome = tx
                                        } else { appState.activeSheet = .allocationEditor(al) }
                                    } label: {
                                        allocRowLayout {
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 6) {
                                                    Text(fromAcc?.name ?? "账户")
                                                        .foregroundStyle(.secondary)
                                                    Image(systemName: "arrow.right")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                    Circle()
                                                        .fill(destColor)
                                                        .frame(width: 8, height: 8)
                                                    Text(toAcc?.name ?? "账户")
                                                        .fontWeight(.semibold)
                                                        .foregroundStyle(.primary)
                                                }
                                                .font(.subheadline)

                                                Text((appState.hideAmounts || al.note.isEmpty) ? al.date : "\(al.date) · \(al.note)")
                                                    .font(.caption)
                                                    .monospacedDigit()
                                                    .foregroundStyle(.secondary)
                                            }

                                            if typeSize < .xxLarge { Spacer() }

                                            Text(MoneyMath.format(al.amount, hidden: appState.hideAmounts))
                                                .font(.callout.weight(.bold))
                                                .monospacedDigit()
                                                .foregroundStyle(.primary)
                                        }
                                        .padding(12)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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

    private var goalsSection: some View { SavingsDashboard() }
}
