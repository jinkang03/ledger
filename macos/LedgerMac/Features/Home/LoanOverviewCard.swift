import SwiftUI

struct LoanOverviewSnapshot: Sendable {
    struct Item: Identifiable, Sendable {
        let loan: Loan
        var id: String { loan.id }
        let accountName: String
        let originalPrincipal: Int64
        let remainingPrincipal: Int64
        let paidPrincipal: Int64
        let paidInterest: Int64
        let remainingInterest: Int64
        let donePeriods: Int
        let totalPeriods: Int
        let remainingPeriods: Int
        let periodProgress: Double
        let principalProgress: Double
        let payoffDate: String?
        let nextInstallment: PlanResult.Instalment?
        let nextDaysDelta: Int?
        let isOverdue: Bool
        let isDueSoon: Bool
        let duplicateCount: Int
        let aprText: String
        let invalidPayoff: Bool
    }

    let isLoading: Bool
    let activeItems: [Item]
    let settledCount: Int
    let settledPaidInterest: Int64
    let totalOriginalPrincipal: Int64
    let totalRemainingPrincipal: Int64
    let totalPaidPrincipal: Int64
    let totalPaidInterest: Int64
    let totalRemainingInterest: Int64
    let totalRemainingObligation: Int64
    let monthlyPaymentTotal: Int64
    let totalDonePeriods: Int
    let totalPeriods: Int
    let overallPeriodProgress: Double
    let overallPrincipalProgress: Double
    let overdueCount: Int
    let overdueCents: Int64
    let currentMonthDueCount: Int
    let currentMonthDueCents: Int64
    let latestPayoffDate: String?
    let overlapCount: Int
    let invalidPayoffCount: Int

    init(doc: LedgerDocument, plan: PlanResult?, today: String) {
        if doc.plan.loans.isEmpty {
            isLoading = false
            activeItems = []
            settledCount = 0
            settledPaidInterest = 0
            totalOriginalPrincipal = 0
            totalRemainingPrincipal = 0
            totalPaidPrincipal = 0
            totalPaidInterest = 0
            totalRemainingInterest = 0
            totalRemainingObligation = 0
            monthlyPaymentTotal = 0
            totalDonePeriods = 0
            totalPeriods = 0
            overallPeriodProgress = 0
            overallPrincipalProgress = 0
            overdueCount = 0
            overdueCents = 0
            currentMonthDueCount = 0
            currentMonthDueCents = 0
            latestPayoffDate = nil
            overlapCount = 0
            invalidPayoffCount = 0
            return
        }

        guard let plan else {
            isLoading = true
            activeItems = []
            settledCount = 0
            settledPaidInterest = 0
            totalOriginalPrincipal = 0
            totalRemainingPrincipal = 0
            totalPaidPrincipal = 0
            totalPaidInterest = 0
            totalRemainingInterest = 0
            totalRemainingObligation = 0
            monthlyPaymentTotal = 0
            totalDonePeriods = 0
            totalPeriods = 0
            overallPeriodProgress = 0
            overallPrincipalProgress = 0
            overdueCount = 0
            overdueCents = 0
            currentMonthDueCount = 0
            currentMonthDueCents = 0
            latestPayoffDate = nil
            overlapCount = 0
            invalidPayoffCount = 0
            return
        }

        isLoading = false
        let debtById = Dictionary(plan.loans.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let accountNames = Dictionary(doc.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let todayYM = LedgerDate.yearMonth(of: today)

        var active: [Item] = []
        var settled = 0
        var settledInterest: Int64 = 0
        var origPrincipalSum: Int64 = 0
        var remPrincipalSum: Int64 = 0
        var paidPrincipalSum: Int64 = 0
        var paidInterestSum: Int64 = 0
        var remInterestSum: Int64 = 0
        var monthlySum: Int64 = 0
        var doneSum = 0
        var totalPeriodSum = 0
        var overdueCnt = 0
        var overdueSum: Int64 = 0
        var monthDueCnt = 0
        var monthDueSum: Int64 = 0
        var latestPayoff: String? = nil
        var invalidPayoffCnt = 0

        for loan in doc.plan.loans {
            guard let debt = debtById[loan.id] else { continue }
            if debt.isSettled {
                settled += 1
                settledInterest += max(0, debt.paidInterest)
                continue
            }
            guard !debt.items.isEmpty else { continue }

            let origP = max(0, loan.principal)
            let remP = max(0, debt.remaining)
            let paidP = debt.items.filter(\.paid).reduce(Int64(0)) { $0 + max(0, $1.principal) }
            let effectiveTotalP = paidP + remP
            let paidI = max(0, debt.paidInterest)
            let remI = max(0, debt.interest - debt.paidInterest)
            let doneP = max(0, debt.done)
            let totalP = max(debt.items.count, doneP)
            let remPeriods = max(0, totalP - doneP)
            let periodProg = totalP > 0 ? min(1.0, max(0.0, Double(doneP) / Double(totalP))) : 0.0
            let principalProg = effectiveTotalP > 0
                ? min(1.0, max(0.0, Double(paidP) / Double(effectiveTotalP)))
                : 0.0
            let payoff = debt.items.last?.date
            let unpaid = debt.items.filter { !$0.paid }
            let nextInst = unpaid.first
            let daysDelta = nextInst.flatMap { LedgerCalculator.dayDistance(from: today, to: $0.date) }
            let overdue = nextInst.map { $0.date < today } ?? false
            let dueSoon = !overdue && (daysDelta.map { $0 >= 0 && $0 <= 7 } ?? false)
            let dups = nextInst.map {
                LedgerCalculator.probableDuplicateLoanExpenses(for: loan, installment: $0, in: doc, today: today).count
            } ?? 0
            let aprLabel = loan.apr == 0 ? "免息" : String(format: "年化 %.2f%%", Double(loan.apr) / 100.0)
            let badPayoff = loan.payoff != nil && !debt.isSettled

            for inst in unpaid {
                let cents = max(0, inst.cents)
                if inst.date < today {
                    overdueCnt += 1
                    overdueSum += cents
                }
                if String(inst.date.prefix(7)) == todayYM {
                    monthDueCnt += 1
                    monthDueSum += cents
                }
            }

            origPrincipalSum += origP
            remPrincipalSum += remP
            paidPrincipalSum += paidP
            paidInterestSum += paidI
            remInterestSum += remI
            monthlySum += max(0, nextInst?.cents ?? 0)
            doneSum += doneP
            totalPeriodSum += totalP
            if badPayoff { invalidPayoffCnt += 1 }
            if let payoff {
                latestPayoff = latestPayoff.map { max($0, payoff) } ?? payoff
            }

            active.append(Item(
                loan: loan,
                accountName: accountNames[loan.account] ?? "未指定账户",
                originalPrincipal: origP,
                remainingPrincipal: remP,
                paidPrincipal: paidP,
                paidInterest: paidI,
                remainingInterest: remI,
                donePeriods: doneP,
                totalPeriods: totalP,
                remainingPeriods: remPeriods,
                periodProgress: periodProg,
                principalProgress: principalProg,
                payoffDate: payoff,
                nextInstallment: nextInst,
                nextDaysDelta: daysDelta,
                isOverdue: overdue,
                isDueSoon: dueSoon,
                duplicateCount: dups,
                aprText: aprLabel,
                invalidPayoff: badPayoff
            ))
        }

        active.sort { a, b in
            if a.isOverdue != b.isOverdue { return a.isOverdue }
            let da = a.nextInstallment?.date ?? "9999-12-31"
            let db = b.nextInstallment?.date ?? "9999-12-31"
            if da != db { return da < db }
            if a.remainingPrincipal != b.remainingPrincipal { return a.remainingPrincipal > b.remainingPrincipal }
            if a.loan.name != b.loan.name { return a.loan.name < b.loan.name }
            return a.loan.id < b.loan.id
        }

        let periodProgressAll = totalPeriodSum > 0
            ? min(1.0, max(0.0, Double(doneSum) / Double(totalPeriodSum)))
            : 0.0
        let principalDenominator = paidPrincipalSum + remPrincipalSum
        let principalProgressAll = principalDenominator > 0
            ? min(1.0, max(0.0, Double(paidPrincipalSum) / Double(principalDenominator)))
            : periodProgressAll

        activeItems = active
        settledCount = settled
        settledPaidInterest = settledInterest
        totalOriginalPrincipal = origPrincipalSum
        totalRemainingPrincipal = remPrincipalSum
        totalPaidPrincipal = paidPrincipalSum
        totalPaidInterest = paidInterestSum
        totalRemainingInterest = remInterestSum
        totalRemainingObligation = remPrincipalSum + remInterestSum
        monthlyPaymentTotal = monthlySum
        totalDonePeriods = doneSum
        totalPeriods = totalPeriodSum
        overallPeriodProgress = periodProgressAll
        overallPrincipalProgress = principalProgressAll
        overdueCount = overdueCnt
        overdueCents = overdueSum
        currentMonthDueCount = monthDueCnt
        currentMonthDueCents = monthDueSum
        latestPayoffDate = latestPayoff
        overlapCount = ScheduleOverlapDetector.existingLoanRecurringOverlaps(in: doc, asOf: today).count
        invalidPayoffCount = invalidPayoffCnt
    }
}

struct LoanOverviewCard: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let snapshot: LoanOverviewSnapshot
    let onCheckInstallment: (_ loanId: String, _ installmentId: String) -> Void

    @State private var isWide = false
    @State private var showAllLoans = false

    private var accent: Color { state.accentColor(for: colorScheme) }
    private var isAllSettled: Bool { snapshot.activeItems.isEmpty && snapshot.settledCount > 0 }

    private func loanTint(at index: Int) -> Color {
        let palette: [Color] = [accent, .indigo, .teal, AppTheme.warningColor, .purple, .pink]
        return palette[index % palette.count]
    }

    var body: some View {
        MacCard {
            VStack(alignment: .leading, spacing: 14) {
                if state.hideAmounts {
                    LabeledContent("贷款与分期", value: "已隐藏")
                        .accessibilityLabel("贷款与分期，金额已隐藏")
                } else if let error = state.planError {
                    headerView
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warningColor)
                            .accessibilityHidden(true)
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else if snapshot.isLoading {
                    headerView
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在计算贷款与分期计划…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10)
                } else if snapshot.activeItems.isEmpty && snapshot.settledCount == 0 {
                    headerView
                    emptyView
                } else if isAllSettled {
                    headerView
                    allSettledView
                } else {
                    headerView
                    heroDebtPanel
                    alertStrip
                    loanItemsList
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: Bool.self) { geo in
                geo.size.width >= 600
            } action: { wide in
                isWide = wide
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 8) {
            Label("贷款与分期", systemImage: "building.columns.fill")
                .font(.headline)
                .lineLimit(1)

            if snapshot.overdueCount > 0 {
                statusBadge("逾期 \(snapshot.overdueCount) 期", color: AppTheme.expenseColor)
            } else if !snapshot.activeItems.isEmpty {
                statusBadge("\(snapshot.activeItems.count) 笔在还", color: accent)
            } else if isAllSettled {
                statusBadge("全部结清", color: AppTheme.incomeColor)
            }

            Spacer(minLength: 4)

            NavigationLink {
                LoanList()
            } label: {
                MacCardHeaderLinkLabel(isAllSettled ? "管理" : "管理全部", color: accent)
            }
            .buttonStyle(.plain)
        }
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(color.opacity(colorScheme == .dark ? 0.20 : 0.13), in: Capsule())
            .fixedSize()
    }

    // MARK: - Empty & All-Settled States

    private var emptyView: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accent.opacity(colorScheme == .dark ? 0.18 : 0.11))
                    .frame(width: 44, height: 44)
                Image(systemName: "building.columns.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text("暂无在还贷款或分期")
                    .font(.subheadline.weight(.semibold))
                Text("添加房贷、车贷或免息分期后，自动汇总剩余本息、还款进度、月供与结清倒计时。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                NavigationLink {
                    LoanList()
                } label: {
                    Label("添加贷款或分期", systemImage: "plus.circle")
                        .font(.caption.weight(.semibold))
                }
                .adaptiveSecondaryButtonStyle()
                .controlSize(.small)
                .padding(.top, 3)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private var allSettledView: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(AppTheme.incomeColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("全部 \(snapshot.settledCount) 笔贷款已结清")
                    .font(.subheadline.weight(.bold))
                Text("当前无在还债务 · 累计已付利息 \(state.cash(snapshot.settledPaidInterest))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            NavigationLink("查看归档") {
                LoanList()
            }
            .adaptiveSecondaryButtonStyle()
            .controlSize(.small)
            .fixedSize()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            AppTheme.incomeColor.opacity(colorScheme == .dark ? 0.14 : 0.08),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.incomeColor.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 1)
        )
    }

    // MARK: - Hero Debt Summary Panel

    private var heroDebtPanel: some View {
        let pct = Int((snapshot.overallPrincipalProgress * 100).rounded())
        let colCount = typeSize >= .xxLarge ? 1 : (isWide ? 4 : 2)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading),
            count: colCount
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("剩余待还本金")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(state.cash(snapshot.totalRemainingPrincipal))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("含息共待还 \(state.cash(snapshot.totalRemainingObligation))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1, max(0, snapshot.overallPrincipalProgress))))
                        .stroke(
                            snapshot.overdueCount > 0 ? AppTheme.expenseColor : accent,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(pct)%")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("已还")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 48, height: 48)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("本金已还进度 \(pct)%")
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                if snapshot.currentMonthDueCount > 0 {
                    kpiCell(
                        title: "本月待还",
                        value: state.cash(snapshot.currentMonthDueCents),
                        sub: "\(snapshot.currentMonthDueCount) 笔 · 月供 \(state.cash(snapshot.monthlyPaymentTotal))"
                    )
                } else {
                    kpiCell(
                        title: "月供合计",
                        value: state.cash(snapshot.monthlyPaymentTotal),
                        sub: snapshot.overdueCount > 0
                            ? "另有 \(snapshot.overdueCount) 期往月逾期"
                            : "本月已结清"
                    )
                }
                kpiCell(
                    title: "剩余预计利息",
                    value: state.cash(snapshot.totalRemainingInterest),
                    sub: "已付 \(state.cash(snapshot.totalPaidInterest))"
                )
                kpiCell(
                    title: "总体还款进度",
                    value: "\(snapshot.totalDonePeriods) / \(snapshot.totalPeriods) 期",
                    sub: "已还本金 \(state.cash(snapshot.totalPaidPrincipal))"
                )
                kpiCell(
                    title: "预计全部结清",
                    value: snapshot.latestPayoffDate ?? "—",
                    sub: snapshot.settledCount > 0 ? "另已结清 \(snapshot.settledCount) 笔" : "按当前计划推算"
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                compositionBar
                HStack(spacing: 12) {
                    legendDot(color: AppTheme.incomeColor, title: "已还本金")
                    legendDot(color: accent, title: "剩余本金")
                    legendDot(color: AppTheme.warningColor, title: "剩余预计利息")
                    Spacer(minLength: 0)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05), lineWidth: 0.75)
        )
    }

    private func kpiCell(title: String, value: String, sub: String, valueColor: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func normalizedSegmentWidths(amounts: [Int64], usable: CGFloat) -> [CGFloat] {
        guard !amounts.isEmpty, usable > 0 else { return [] }
        let total = amounts.reduce(Int64(0), +)
        guard total > 0 else { return Array(repeating: 0, count: amounts.count) }
        let floorWidth = min(2.5, usable / CGFloat(amounts.count))
        var resolved = Array<CGFloat?>(repeating: nil, count: amounts.count)
        while true {
            let fixedSum = resolved.compactMap { $0 }.reduce(CGFloat(0), +)
            let remainingUsable = max(0, usable - fixedSum)
            let flexTotal = amounts.indices.filter { resolved[$0] == nil }.reduce(Int64(0)) { $0 + amounts[$1] }
            guard flexTotal > 0 else { break }
            var clampedAny = false
            for i in amounts.indices where resolved[i] == nil {
                let proposed = remainingUsable * CGFloat(Double(amounts[i]) / Double(flexTotal))
                if proposed < floorWidth {
                    resolved[i] = floorWidth
                    clampedAny = true
                }
            }
            if !clampedAny {
                for i in amounts.indices where resolved[i] == nil {
                    resolved[i] = remainingUsable * CGFloat(Double(amounts[i]) / Double(flexTotal))
                }
                break
            }
        }
        return resolved.map { $0 ?? 0 }
    }

    private var compositionBar: some View {
        let segments: [(amount: Int64, color: Color)] = [
            (snapshot.totalPaidPrincipal, AppTheme.incomeColor),
            (snapshot.totalRemainingPrincipal, accent),
            (snapshot.totalRemainingInterest, AppTheme.warningColor)
        ].filter { $0.amount > 0 }

        return GeometryReader { geo in
            let spacing: CGFloat = segments.count > 1 ? 1.5 : 0
            let totalSpacing = spacing * CGFloat(max(0, segments.count - 1))
            let usable = max(0, geo.size.width - totalSpacing)
            let widths = normalizedSegmentWidths(amounts: segments.map(\.amount), usable: usable)

            HStack(spacing: spacing) {
                if segments.isEmpty || usable <= 0 {
                    Capsule().fill(Color.primary.opacity(0.10))
                } else {
                    ForEach(Array(segments.enumerated()), id: \.offset) { idx, seg in
                        Rectangle()
                            .fill(seg.color)
                            .frame(width: widths[idx])
                    }
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .clipShape(Capsule())
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }

    private func legendDot(color: Color, title: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(title)
                .lineLimit(1)
        }
    }

    // MARK: - Conditional Alerts

    @ViewBuilder
    private var alertStrip: some View {
        if snapshot.overdueCount > 0 || snapshot.overlapCount > 0 || snapshot.invalidPayoffCount > 0 {
            VStack(alignment: .leading, spacing: 6) {
                if snapshot.overdueCount > 0 {
                    alertBanner(
                        icon: "exclamationmark.circle.fill",
                        color: AppTheme.expenseColor,
                        text: "有 \(snapshot.overdueCount) 期已逾期待核对（共 \(state.cash(snapshot.overdueCents))），请及时核对入账。"
                    )
                }
                if snapshot.overlapCount > 0 {
                    alertBanner(
                        icon: "exclamationmark.triangle.fill",
                        color: AppTheme.warningColor,
                        text: "检测到 \(snapshot.overlapCount) 处贷款与固定账单疑似重叠，请前往管理核对以免重复预留。"
                    )
                }
                if snapshot.invalidPayoffCount > 0 {
                    alertBanner(
                        icon: "exclamationmark.triangle.fill",
                        color: AppTheme.warningColor,
                        text: "有 \(snapshot.invalidPayoffCount) 笔贷款的提前结清标记未生效或已失效，请在贷款详情中核对。"
                    )
                }
            }
        }
    }

    private func alertBanner(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(colorScheme == .dark ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 0.75)
        )
    }

    // MARK: - Per-Loan Detail Sub-Cards

    private var loanItemsList: some View {
        let visibleItems = showAllLoans ? snapshot.activeItems : Array(snapshot.activeItems.prefix(3))

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                loanSubCard(item, tint: item.isOverdue ? AppTheme.expenseColor : loanTint(at: index))
            }

            if snapshot.activeItems.count > 3 {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                        showAllLoans.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(showAllLoans ? "收起" : "展开其余 \(snapshot.activeItems.count - 3) 笔贷款")
                        Image(systemName: showAllLoans ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func loanSubCard(_ item: LoanOverviewSnapshot.Item, tint: Color) -> some View {
        let borderColor = item.isOverdue
            ? AppTheme.expenseColor.opacity(colorScheme == .dark ? 0.36 : 0.28)
            : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07)
        let actionTint = item.duplicateCount > 0
            ? AppTheme.warningColor
            : (item.isOverdue ? AppTheme.expenseColor : accent)
        let metricColCount = typeSize >= .xxLarge ? 1 : (isWide ? 3 : 2)
        let metricColumns = Array(
            repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading),
            count: metricColCount
        )

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: Identity & countdown status pill
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(tint)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(item.loan.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .help(item.loan.name)
                    Text("\(item.aprText) · \(item.accountName)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if let next = item.nextInstallment {
                    countdownPill(item: item, next: next)
                }
            }

            // Row 2: Adaptive metrics (1-col at xxLarge, 2x2 narrow Bento, 3-col wide)
            LazyVGrid(columns: metricColumns, alignment: .leading, spacing: 8) {
                subMetric(
                    title: "剩余本金",
                    value: state.cash(item.remainingPrincipal),
                    sub: "原始 \(state.cash(item.originalPrincipal))"
                )
                subMetric(
                    title: "本期应还",
                    value: state.cash(item.nextInstallment?.cents ?? item.loan.installment),
                    sub: item.nextInstallment.map { "本 \(state.cash($0.principal)) · 息 \(state.cash($0.interest))" } ?? "固定月供"
                )
                subMetric(
                    title: "剩余利息",
                    value: state.cash(item.remainingInterest),
                    sub: "已付 \(state.cash(item.paidInterest))"
                )
                if !isWide || typeSize >= .xxLarge {
                    subMetric(
                        title: "计划结清",
                        value: item.payoffDate ?? "—",
                        sub: "余 \(item.remainingPeriods) 期"
                    )
                }
            }

            // Row 3: 6pt progress bar + period & payoff summary
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(tint)
                            .frame(width: geo.size.width * CGFloat(min(max(item.periodProgress, 0), 1)))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)

                HStack(spacing: 6) {
                    Text("已还 \(item.donePeriods)/\(item.totalPeriods) 期 · 余 \(item.remainingPeriods) 期")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isWide && typeSize < .xxLarge, let payoff = item.payoffDate {
                        Text("预计结清 \(payoff)")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            if item.invalidPayoff {
                Label("结清标记未生效或已失效，请在详情中核对", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppTheme.warningColor)
            }

            // Row 4: Quick reconcile action + detail navigation
            HStack(spacing: 8) {
                if let next = item.nextInstallment {
                    Button {
                        onCheckInstallment(item.loan.id, next.id)
                    } label: {
                        Label(
                            item.duplicateCount > 0
                                ? "发现 \(item.duplicateCount) 笔疑似已记 · 去核对"
                                : "核对 / 确认本期 · \(state.cash(next.cents))",
                            systemImage: item.duplicateCount > 0 ? "link.circle.fill" : "checkmark.circle"
                        )
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    .macTintedButtonStyle(actionTint)
                    .controlSize(.small)
                }

                Spacer(minLength: 4)

                NavigationLink {
                    LoanList()
                } label: {
                    HStack(spacing: 2) {
                        Text("详情")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .accessibilityHidden(true)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.032),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
    }

    private func countdownPill(item: LoanOverviewSnapshot.Item, next: PlanResult.Instalment) -> some View {
        let label: String
        let fg: Color
        let bg: Color
        if item.isOverdue {
            let days = abs(item.nextDaysDelta ?? 0)
            label = days > 0 ? "已逾期 \(days) 天" : "已逾期"
            fg = AppTheme.expenseColor
            bg = AppTheme.expenseColor.opacity(colorScheme == .dark ? 0.22 : 0.14)
        } else if item.nextDaysDelta == 0 {
            label = "今日应还"
            fg = AppTheme.warningColor
            bg = AppTheme.warningColor.opacity(colorScheme == .dark ? 0.22 : 0.15)
        } else if item.isDueSoon, let delta = item.nextDaysDelta {
            label = "\(delta) 天后"
            fg = AppTheme.warningColor
            bg = AppTheme.warningColor.opacity(colorScheme == .dark ? 0.22 : 0.15)
        } else {
            label = next.date
            fg = .secondary
            bg = Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)
        }

        return Text(label)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg, in: Capsule())
            .fixedSize()
    }

    private func subMetric(title: String, value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
