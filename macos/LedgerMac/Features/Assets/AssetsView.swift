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
        let netWorth = state.desktopSummary.netWorth


        NavigationStack {
            ZStack {
                Color.clear

                ScrollView {
                    LazyVStack(spacing: 16) {
                        netWorthHeroCard(netWorth: netWorth)

                        MacCard(padding: 12) {
                            let columns = Array(
                                repeating: GridItem(.flexible(), spacing: 10),
                                count: typeSize >= .xxLarge ? 2 : 4
                            )
                            LazyVGrid(columns: columns, spacing: 10) {
                                NavigationLink { ReconcileAccounts() } label: {
                                    assetsQuickActionTile("账户对账", icon: "checkmark.seal")
                                }.buttonStyle(.plain)
                                NavigationLink { LoanList() } label: {
                                    assetsQuickActionTile("贷款与分期", icon: "building.columns")
                                }.buttonStyle(.plain)
                                NavigationLink { IncomeDistribution() } label: {
                                    assetsQuickActionTile("分配收入", icon: "arrow.triangle.branch")
                                }.buttonStyle(.plain)
                                Button { state.selectedAssetsSegment = .goals } label: {
                                    assetsQuickActionTile("储蓄目标", icon: "target")
                                }.buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 12) {
                            Picker("资产视角", selection: $state.selectedAssetsSegment) {
                                ForEach(AssetsSegment.allCases) { seg in
                                    Text(seg.rawValue).tag(seg)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 340, alignment: .leading)

                            Spacer()

                            switch state.selectedAssetsSegment {
                            case .accounts:
                                Button {
                                    MacFeedback.light()
                                    state.activeSheet = .accountEditor(nil)
                                } label: {
                                    Label("新建账户", systemImage: "plus")
                                }
                                .adaptivePrimaryButtonStyle()
                                .controlSize(.small)
                            case .flow:
                                Button {
                                    MacFeedback.light()
                                    state.activeSheet = .allocationEditor(nil, defaultYear: state.selectedYear, defaultMonth: state.selectedMonth)
                                } label: {
                                    Label("补录旧计划", systemImage: "plus")
                                }
                                .adaptiveSecondaryButtonStyle()
                                .controlSize(.small)
                            case .goals:
                                Button {
                                    MacFeedback.light()
                                    state.activeSheet = .goalEditor(nil)
                                } label: {
                                    Label("新建储蓄目标", systemImage: "plus")
                                }
                                .adaptivePrimaryButtonStyle()
                                .controlSize(.small)
                            }
                        }

                        switch state.selectedAssetsSegment {
                        case .accounts:
                            accountsSection
                        case .flow:
                            flowSection
                        case .goals:
                            goalsSection
                        }
                    }
                    .frame(maxWidth: 1240)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 28)
                }
            }
            .onChange(of: state.selectedYear) { _, _ in
                guard state.selectedAssetsSegment == .flow else { return }
                appState.flowDestination = nil
                state.syncPeriodToFilter()
            }
            .onChange(of: state.selectedMonth) { _, _ in
                guard state.selectedAssetsSegment == .flow else { return }
                appState.flowDestination = nil
                state.syncPeriodToFilter()
            }
            .onChange(of: state.bookID) { _, _ in state.flowDestination = nil }
            .sheet(item: $selectedIncome) { tx in Group {
                NavigationStack { IncomePlanner(income: tx).toolbar { Button("关闭") { selectedIncome = nil } } } }.macPanel()
            }
            .navigationTitle("资产")
        }
    }

    private func assetsQuickActionTile(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 38)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035))
        )
        .macHoverHighlight(cornerRadius: 10)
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

        return MacCard(padding: 20) {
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
                            .foregroundStyle(.tertiary)
                    }
                    if let p = appState.planResult {
                        Divider().padding(.vertical, 2)
                        let planLineLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        planLineLayout {
                            Text("参与发薪计算余额 \(appState.cash(p.balance)) · 已预留 \(appState.cash(p.reserve))")
                            if typeSize < .xxLarge { Spacer(minLength: 4) }
                            NavigationLink {
                                PlanSettings()
                            } label: {
                                MacCardHeaderLinkLabel("调整发薪预留", color: accent)
                            }
                            .buttonStyle(.plain)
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
                MacCard {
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
                            MacFeedback.light()
                            appState.activeSheet = .accountEditor(nil)
                        } label: {
                            Label("添加第一个账户", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                        }
                        .adaptivePrimaryButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14)], spacing: 14) {
                    ForEach(active) { acc in
                        accountCard(acc)
                    }
                }
            }

            if !archived.isEmpty {
                DisclosureGroup("已归档账户（\(archived.count)）", isExpanded: $showArchivedAccounts) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14)], spacing: 14) {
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
        let tintColor = Color(hex: acc.tint)

        return MacCard(padding: 18) {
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
                        }
                        Text(walletBankLine(acc))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                    }

                    if typeSize < .xxLarge { Spacer(minLength: 4) }

                    HStack(spacing: 6) {
                        Button {
                            MacFeedback.selection()
                            appState.jumpToLedger(accountId: acc.id)
                        } label: {
                            Text("明细")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            MacFeedback.light()
                            appState.activeSheet = .accountEditor(acc)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                                .frame(width: 28, height: 28)
                                .background(Color.secondary.opacity(0.12), in: Circle())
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
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.12), in: Capsule())
                            }
                            if let dd = cc.dueDay, let left = cc.daysUntilDue {
                                let urgent = !appState.hideAmounts && left <= 3 && appState.document.statementDue(acc, now: now) > 0
                                let dueText = left == 0 ? "今天还款日(\(dd)日)" : "距还款(\(dd)日) \(left)天"
                                Text(dueText)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(urgent ? AppTheme.warningColor : .primary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(urgent ? AppTheme.warningColor.opacity(0.18) : Color.secondary.opacity(0.13), in: Capsule())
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
                            Text("本期估算待还 " + appState.money(billed) + " · 未出账 " + appState.money(max(0,cc.usedAmount-billed)))
                                .font(.caption2).foregroundStyle(.primary)
                        }
                        if let limit = cc.creditLimit, limit > 0, !appState.hideAmounts {
                            VStack(alignment: .leading, spacing: 4) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.secondary.opacity(0.13))
                                        Capsule()
                                            .fill(cc.utilizationRatio >= 0.85 ? AppTheme.warningColor : accent)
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
                                .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }

                Divider()
                let periodPrefix = appState.selectedMonth == 0 ? "\(String(appState.selectedYear))年" : "\(appState.selectedMonth)月"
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

    private func walletBankLine(_ acc: Account) -> String {
        let bank = acc.bank.isEmpty ? acc.effectiveKind.title : acc.bank
        return acc.tail.isEmpty ? bank : "\(bank)  •••• \(acc.tail)"
    }

    // MARK: - Vertical Interactive Flow Section

    private var legacyAllocation: some View {
        Button("补录旧计划") {
            appState.activeSheet = .allocationEditor(nil, defaultYear: appState.selectedYear, defaultMonth: appState.selectedMonth)
        }.font(.caption).adaptiveSecondaryButtonStyle()
    }

    private var flowSection: some View {
        let flow = LedgerCalculator.flowOverview(year: appState.selectedYear, month: appState.selectedMonth, in: appState.document)

        let focus = flow.destinationSummaries.contains { $0.accountId == appState.flowDestination } ? appState.flowDestination : nil
        return VStack(spacing: 14) {
            IncomeTreeCard(tree: appState.incomeTree)
            if flow.count == 0 {
                MacCard {
                    HStack(spacing: 12) {
                        NavigationLink("分配到账收入") { IncomeDistribution() }.adaptivePrimaryButtonStyle()
                        legacyAllocation
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else {
                // Summary & Destination Filter Pills
                MacCard {
                    VStack(alignment: .leading, spacing: 12) {
                        let flowHeaderLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                            : AnyLayout(HStackLayout(spacing: 8))
                        flowHeaderLayout {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("按计划日期汇总 · 含独立补录")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                MoneyText(flow.grandTotal, hidden: appState.hideAmounts, size: 26, weight: .bold)
                            }
                            if typeSize < .xxLarge { Spacer() }
                            HStack(spacing: 8) {
                                NavigationLink { IncomeDistribution() } label: {
                                    Label("分配收入", systemImage: "slider.horizontal.3")
                                        .font(.caption.weight(.semibold))
                                }
                                .adaptiveSecondaryButtonStyle()
                                legacyAllocation
                            }
                        }

                        if let focus, let name = flow.destinationSummaries.first(where: { $0.accountId == focus })?.accountName {
                            HStack {
                                Text("只看 " + name).font(.subheadline.bold())
                                Spacer()
                                Button("显示全部去向") { appState.flowDestination = nil }
                                    .adaptiveSecondaryButtonStyle()
                                    .controlSize(.mini)
                            }
                        }
                        Text("按去向账户汇总（点击可聚焦高亮）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(flow.destinationSummaries) { dest in
                                    let selected = focus == dest.accountId
                                    let tint = Color(hex: dest.tint)
                                    Button {
                                        MacFeedback.selection()
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            appState.flowDestination = selected ? nil : dest.accountId
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(dest.accountName)
                                                .font(.caption.weight(.semibold))
                                            Text(MoneyMath.format(dest.total, hidden: appState.hideAmounts))
                                                .font(.subheadline.weight(.bold))
                                                .monospacedDigit()
                                        }
                                        .foregroundStyle(selected ? appState.onAccentForeground(for: colorScheme) : Color.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(selected ? accent : tint.opacity(0.12))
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
                        focus == nil || $0.toAccountId == focus
                    }
                    if !filteredAllocs.isEmpty {
                        let filteredTotal = MoneyMath.fromCents(filteredAllocs.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) })
                        let filteredFromNames = Array(Set(filteredAllocs.compactMap { appState.document.account(by: $0.fromAccountId)?.name })).sorted()
                        MacCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    HStack(spacing: 8) {
                                        Image(systemName: "arrow.down.right.circle.fill")
                                            .foregroundStyle(accent)
                                        Text(group.source)
                                            .font(.headline)
                                    }
                                    Spacer()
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

                                    Button {
                                        MacFeedback.light()
                                        if let id = appState.document.incomeReference(for: al),
                                           let tx = appState.document.transactions.first(where: { $0.id == id }) {
                                            selectedIncome = tx
                                        } else { appState.activeSheet = .allocationEditor(al) }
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

                                                Text((appState.hideAmounts || al.note.isEmpty) ? al.date : "\(al.date) · \(al.note)")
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

    private var goalsSection: some View { SavingsDashboard() }
}
