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

        var items: [Item] = []
        var settledCnt = 0
        var settledInt: Int64 = 0
        var origPrincipalSum: Int64 = 0
        var remPrincipalSum: Int64 = 0
        var paidPrincipalSum: Int64 = 0
        var paidInterestSum: Int64 = 0
        var remInterestSum: Int64 = 0
        var monthlySum: Int64 = 0
        var doneSum = 0
        var totalPeriodSum = 0
        var overdueCnt = 0
        var overdueAmt: Int64 = 0
        var monthDueCnt = 0
        var monthDueAmt: Int64 = 0
        var latestPayoff: String? = nil
        var invalidPayoffCnt = 0

        for loan in doc.plan.loans {
            guard let debt = debtById[loan.id] else { continue }
            if debt.isSettled {
                settledCnt += 1
                settledInt += max(0, debt.paidInterest)
                continue
            }
            guard !debt.items.isEmpty else { continue }

            let origP = max(0, loan.principal)
            let remP = max(0, debt.remaining)
            let paidP = debt.items.filter(\.paid).reduce(Int64(0)) { $0 + $1.principal }
            let paidI = max(0, debt.paidInterest)
            let remI = max(0, debt.interest - debt.paidInterest)
            let totalP = max(debt.items.count, debt.done)
            let doneP = max(0, debt.done)
            let remPeriods = max(0, totalP - doneP)
            let periodProg = totalP > 0 ? min(1.0, max(0.0, Double(doneP) / Double(totalP))) : 0.0
            let effectiveTotalP = paidP + remP
            let principalProg = effectiveTotalP > 0 ? min(1.0, max(0.0, Double(paidP) / Double(effectiveTotalP))) : 0.0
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
                if inst.date < today {
                    overdueCnt += 1
                    overdueAmt += inst.cents
                }
                if String(inst.date.prefix(7)) == todayYM {
                    monthDueCnt += 1
                    monthDueAmt += inst.cents
                }
            }

            origPrincipalSum += origP
            remPrincipalSum += remP
            paidPrincipalSum += paidP
            paidInterestSum += paidI
            remInterestSum += remI
            monthlySum += nextInst?.cents ?? 0
            doneSum += doneP
            totalPeriodSum += totalP
            if badPayoff { invalidPayoffCnt += 1 }
            if let payoff {
                latestPayoff = latestPayoff.map { max($0, payoff) } ?? payoff
            }

            items.append(Item(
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

        items.sort { lhs, rhs in
            if lhs.isOverdue != rhs.isOverdue { return lhs.isOverdue }
            let lDate = lhs.nextInstallment?.date ?? "9999-12-31"
            let rDate = rhs.nextInstallment?.date ?? "9999-12-31"
            if lDate != rDate { return lDate < rDate }
            if lhs.remainingPrincipal != rhs.remainingPrincipal { return lhs.remainingPrincipal > rhs.remainingPrincipal }
            if lhs.loan.name != rhs.loan.name { return lhs.loan.name < rhs.loan.name }
            return lhs.id < rhs.id
        }

        activeItems = items
        settledCount = settledCnt
        settledPaidInterest = settledInt
        totalOriginalPrincipal = origPrincipalSum
        totalRemainingPrincipal = remPrincipalSum
        totalPaidPrincipal = paidPrincipalSum
        totalPaidInterest = paidInterestSum
        totalRemainingInterest = remInterestSum
        totalRemainingObligation = remPrincipalSum + remInterestSum
        monthlyPaymentTotal = monthlySum
        totalDonePeriods = doneSum
        totalPeriods = totalPeriodSum
        let periodProgressValue = totalPeriodSum > 0 ? min(1.0, max(0.0, Double(doneSum) / Double(totalPeriodSum))) : 0.0
        overallPeriodProgress = periodProgressValue
        let effectivePortfolioPrincipal = paidPrincipalSum + remPrincipalSum
        overallPrincipalProgress = effectivePortfolioPrincipal > 0
            ? min(1.0, max(0.0, Double(paidPrincipalSum) / Double(effectivePortfolioPrincipal)))
            : periodProgressValue
        overdueCount = overdueCnt
        overdueCents = overdueAmt
        currentMonthDueCount = monthDueCnt
        currentMonthDueCents = monthDueAmt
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

    @State private var expanded = false
    @State private var isWide = false

    private var accent: Color { state.accentColor(for: colorScheme) }

    private var rowLayout: AnyLayout {
        typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
    }

    private func itemAccent(_ index: Int) -> Color {
        let palette: [Color] = [accent, AppTheme.refundColor, AppTheme.transferColor, AppTheme.warningColor, AppTheme.expenseColor, AppTheme.chartPalette[6]]
        return palette[index % palette.count]
    }

    var body: some View {
        LedgerCard {
            VStack(alignment: .leading, spacing: 14) {
                if state.hideAmounts {
                    LabeledContent("贷款与分期", value: "已隐藏")
                        .accessibilityLabel("贷款与分期，金额已隐藏")
                } else if let error = state.planError {
                    cardHeader(badgeText: nil, badgeColor: accent)
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    NavigationLink { LoanList() } label: {
                        CardHeaderActionLabel("查看贷款与分期", color: accent)
                    }
                } else if snapshot.isLoading {
                    cardHeader(badgeText: nil, badgeColor: accent)
                    ProgressView("正在计算贷款进度")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                } else if snapshot.activeItems.isEmpty && snapshot.settledCount == 0 {
                    cardHeader(badgeText: nil, badgeColor: accent)
                    emptyStateBody
                } else if snapshot.activeItems.isEmpty && snapshot.settledCount > 0 {
                    cardHeader(badgeText: "全部结清", badgeColor: AppTheme.incomeColor)
                    allSettledBody
                } else {
                    activeLoansBody
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: Bool.self) { geo in
                geo.size.width >= 540
            } action: { wide in
                isWide = wide
            }
        }
    }

    @ViewBuilder
    private func cardHeader(badgeText: String?, badgeColor: Color) -> some View {
        if typeSize >= .xxLarge {
            VStack(alignment: .leading, spacing: 6) {
                Label("贷款与分期", systemImage: "building.columns.fill")
                    .font(.headline)
                if let badgeText {
                    Text(badgeText)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(badgeColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badgeColor.opacity(0.14), in: Capsule())
                }
                NavigationLink { LoanList() } label: {
                    CardHeaderActionLabel("管理", color: accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .center, spacing: 8) {
                Label("贷款与分期", systemImage: "building.columns.fill")
                    .font(.headline)
                    .lineLimit(1)
                if let badgeText {
                    Text(badgeText)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(badgeColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badgeColor.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 4)
                NavigationLink { LoanList() } label: {
                    CardHeaderActionLabel("管理", color: accent)
                }
            }
        }
    }

    private var emptyStateBody: some View {
        VStack(spacing: 10) {
            Image(systemName: "building.columns")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("暂无在还贷款或分期")
                .font(.subheadline.weight(.semibold))
            Text("录入房贷、车贷或免息分期，自动追踪剩余本息、还款进度与每月应还。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            NavigationLink {
                LoanList()
            } label: {
                Label("添加贷款或分期", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 8)
                    .frame(minHeight: 30)
            }
            .buttonStyle(.glass)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private var allSettledBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            rowLayout {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.incomeColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("全部 \(snapshot.settledCount) 笔贷款已结清")
                            .font(.subheadline.weight(.bold))
                        Text("累计已付利息 \(state.cash(snapshot.settledPaidInterest)) · 后续预留与提醒已停止")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                if typeSize < .xxLarge { Spacer(minLength: 4) }
                NavigationLink { LoanList() } label: {
                    Text("查看归档")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 8)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.incomeColor.opacity(colorScheme == .dark ? 0.14 : 0.09))
        )
    }

    @ViewBuilder
    private var activeLoansBody: some View {
        let badge = snapshot.overdueCount > 0 ? "逾期 \(snapshot.overdueCount) 期" : "\(snapshot.activeItems.count) 笔在还"
        let badgeTint = snapshot.overdueCount > 0 ? AppTheme.expenseColor : accent
        cardHeader(badgeText: badge, badgeColor: badgeTint)

        heroSummaryPanel

        if snapshot.overdueCount > 0 || snapshot.overlapCount > 0 || snapshot.invalidPayoffCount > 0 {
            alertStrip
        }

        let visibleItems = expanded ? snapshot.activeItems : Array(snapshot.activeItems.prefix(3))
        VStack(spacing: 10) {
            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                loanSubCard(item, tint: itemAccent(index))
            }
        }

        if snapshot.activeItems.count > 3 {
            Button {
                Haptics.selection()
                if reduceMotion {
                    expanded.toggle()
                } else {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
            } label: {
                Text(expanded ? "收起" : "展开其余 \(snapshot.activeItems.count - 3) 笔贷款")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var heroSummaryPanel: some View {
        let kpiColumnsCount: Int = {
            if typeSize >= .xxLarge { return 1 }
            if isWide { return 4 }
            return 2
        }()
        let kpiColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: kpiColumnsCount)

        return VStack(alignment: .leading, spacing: 12) {
            rowLayout {
                VStack(alignment: .leading, spacing: 3) {
                    Text("剩余待还本金")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(state.cash(snapshot.totalRemainingPrincipal))
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("含息共待还 \(state.cash(snapshot.totalRemainingObligation))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if typeSize < .xxLarge { Spacer(minLength: 8) }
                progressRing(progress: snapshot.overallPrincipalProgress)
            }

            LazyVGrid(columns: kpiColumns, alignment: .leading, spacing: 10) {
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
                        sub: snapshot.overdueCount > 0 ? "另有 \(snapshot.overdueCount) 期往月逾期" : "本月已结清"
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
                    sub: snapshot.settledCount > 0 ? "另已结清 \(snapshot.settledCount) 笔" : "按计划末期估算"
                )
            }

            compositionBar
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04))
        )
    }

    private func progressRing(progress: Double) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let pct = Int((clamped * 100).rounded())
        let ringSize: CGFloat = typeSize >= .xxLarge ? 68 : 58
        return ZStack {
            Circle()
                .stroke(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09), lineWidth: 5)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(pct)%")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("已还")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("本金已还进度 \(pct)%")
    }

    private func kpiCell(title: String, value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(typeSize >= .xxLarge ? 2 : 1)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            Text(sub)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func segmentWidths(amounts: [Int64], availableWidth: CGFloat, spacing: CGFloat) -> [CGFloat] {
        guard !amounts.isEmpty, availableWidth > 0 else { return [] }
        let totalSpacing = CGFloat(max(0, amounts.count - 1)) * spacing
        let usable = max(0, availableWidth - totalSpacing)
        let total = amounts.reduce(Int64(0), +)
        guard usable > 0, total > 0 else { return Array(repeating: 0, count: amounts.count) }
        let minSeg: CGFloat = 2.5
        if usable < CGFloat(amounts.count) * minSeg {
            return amounts.map { usable * CGFloat($0) / CGFloat(total) }
        }
        var widths = amounts.map { usable * CGFloat($0) / CGFloat(total) }
        var locked = Array(repeating: false, count: amounts.count)
        for _ in 0..<amounts.count {
            var changed = false
            var lockedWidth: CGFloat = 0
            var unlockedTotal: Int64 = 0
            for i in amounts.indices {
                if locked[i] || widths[i] < minSeg {
                    if !locked[i] {
                        locked[i] = true
                        widths[i] = minSeg
                        changed = true
                    }
                    lockedWidth += widths[i]
                } else {
                    unlockedTotal += amounts[i]
                }
            }
            let remaining = max(0, usable - lockedWidth)
            if unlockedTotal > 0 {
                for i in amounts.indices where !locked[i] {
                    widths[i] = remaining * CGFloat(amounts[i]) / CGFloat(unlockedTotal)
                }
            }
            if !changed { break }
        }
        return widths
    }

    private var compositionBar: some View {
        let paidP = max(Int64(0), snapshot.totalPaidPrincipal)
        let remP = max(Int64(0), snapshot.totalRemainingPrincipal)
        let remI = max(Int64(0), snapshot.totalRemainingInterest)
        let activeSegments: [(id: String, amount: Int64, color: Color)] = [
            ("paidP", paidP, AppTheme.incomeColor),
            ("remP", remP, accent),
            ("remI", remI, AppTheme.warningColor)
        ].filter { $0.amount > 0 }
        let legendLayout = typeSize >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))

        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let spacing: CGFloat = 1.5
                let widths = Self.segmentWidths(
                    amounts: activeSegments.map(\.amount),
                    availableWidth: geo.size.width,
                    spacing: spacing
                )
                HStack(spacing: spacing) {
                    ForEach(Array(activeSegments.enumerated()), id: \.element.id) { idx, seg in
                        seg.color
                            .frame(width: idx < widths.count ? widths[idx] : 0)
                    }
                }
                .frame(width: geo.size.width, alignment: .leading)
                .clipShape(Capsule())
            }
            .frame(height: 7)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .accessibilityHidden(true)

            legendLayout {
                legendDot(color: AppTheme.incomeColor, label: "已还本金")
                legendDot(color: accent, label: "剩余本金")
                legendDot(color: AppTheme.warningColor, label: "剩余预计利息")
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var alertStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            if snapshot.overdueCount > 0 {
                Label(
                    "有 \(snapshot.overdueCount) 期贷款已逾期（共 \(state.cash(snapshot.overdueCents))），请及时核对或关联已有支出",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.expenseColor)
                .fixedSize(horizontal: false, vertical: true)
            }
            if snapshot.overlapCount > 0 {
                Label(
                    "检测到 \(snapshot.overlapCount) 处贷款与固定账单疑似重叠，请前往贷款页核对以免重复预留",
                    systemImage: "exclamationmark.circle.fill"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.warningColor)
                .fixedSize(horizontal: false, vertical: true)
            }
            if snapshot.invalidPayoffCount > 0 {
                Label(
                    "有 \(snapshot.invalidPayoffCount) 笔贷款的提前结清记录未生效或已失效，请在贷款页检查",
                    systemImage: "exclamationmark.circle"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.warningColor)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill((snapshot.overdueCount > 0 ? AppTheme.expenseColor : AppTheme.warningColor).opacity(0.10))
        )
    }

    private func loanSubCard(_ item: LoanOverviewSnapshot.Item, tint: Color) -> some View {
        let showPayoffCell = !isWide || typeSize >= .xxLarge
        let metricsColumns: [GridItem] = {
            if typeSize >= .xxLarge {
                return [GridItem(.flexible())]
            }
            if !isWide {
                return Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
            }
            return Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: Name + APR + Account + Countdown pill
            rowLayout {
                HStack(spacing: 8) {
                    Circle().fill(tint).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.loan.name)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                        Text("\(item.aprText) · \(item.accountName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                    }
                }
                if typeSize < .xxLarge { Spacer(minLength: 4) }
                countdownPill(for: item)
            }

            // Row 2: Adaptive 2x2 (iPhone portrait), 3-col (wide), or 1-col (XXXL)
            LazyVGrid(columns: metricsColumns, alignment: .leading, spacing: 10) {
                kpiCell(
                    title: "剩余本金",
                    value: state.cash(item.remainingPrincipal),
                    sub: "原始 \(state.cash(item.originalPrincipal))"
                )
                kpiCell(
                    title: "本期应还",
                    value: state.cash(item.nextInstallment?.cents ?? item.loan.installment),
                    sub: item.nextInstallment.map { "本 \(state.cash($0.principal)) · 息 \(state.cash($0.interest))" } ?? "月供"
                )
                kpiCell(
                    title: "剩余利息",
                    value: state.cash(item.remainingInterest),
                    sub: "已付 \(state.cash(item.paidInterest))"
                )
                if showPayoffCell {
                    kpiCell(
                        title: "计划结清",
                        value: item.payoffDate ?? "—",
                        sub: "共 \(item.totalPeriods) 期"
                    )
                }
            }

            // Row 3: Progress bar + done/total & (on wide) payoff date
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(item.isOverdue ? AppTheme.expenseColor : tint)
                            .frame(width: geo.size.width * min(1.0, max(0.0, item.periodProgress)))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)

                rowLayout {
                    Text("已还 \(item.donePeriods)/\(item.totalPeriods) 期 · 余 \(item.remainingPeriods) 期")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if typeSize < .xxLarge { Spacer(minLength: 4) }
                    if !showPayoffCell, let payoff = item.payoffDate {
                        Text("结清 \(payoff)")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Row 4: One-tap check/confirm + detail link
            Divider().opacity(0.6)
            rowLayout {
                if let next = item.nextInstallment {
                    let ctaTint = item.duplicateCount > 0 ? AppTheme.warningColor : (item.isOverdue ? AppTheme.expenseColor : accent)
                    Button {
                        Haptics.selection()
                        onCheckInstallment(item.loan.id, next.id)
                    } label: {
                        Label(
                            item.duplicateCount > 0
                                ? "发现 \(item.duplicateCount) 笔疑似已记 · 去核对"
                                : "核对 / 确认本期 · \(state.cash(next.cents))",
                            systemImage: item.duplicateCount > 0 ? "link.circle.fill" : "checkmark.circle"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ctaTint)
                        .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(ctaTint.opacity(colorScheme == .dark ? 0.22 : 0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(ctaTint.opacity(0.30), lineWidth: 0.75))
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if typeSize < .xxLarge { Spacer(minLength: 4) }
                NavigationLink {
                    LoanList()
                } label: {
                    HStack(spacing: 3) {
                        Text("详情")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.032))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    item.isOverdue
                        ? AppTheme.expenseColor.opacity(0.42)
                        : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08),
                    lineWidth: 0.75
                )
        )
    }

    @ViewBuilder
    private func countdownPill(for item: LoanOverviewSnapshot.Item) -> some View {
        let info: (text: String, fg: Color, bg: Color)? = {
            if item.isOverdue {
                let days = abs(item.nextDaysDelta ?? 0)
                return ("已逾期 \(days) 天", AppTheme.expenseColor, AppTheme.expenseColor.opacity(0.14))
            }
            if let delta = item.nextDaysDelta {
                if delta == 0 {
                    return ("今日应还", AppTheme.warningColor, AppTheme.warningColor.opacity(0.16))
                }
                if item.isDueSoon {
                    return ("\(delta) 天后", AppTheme.warningColor, AppTheme.warningColor.opacity(0.14))
                }
            }
            if let next = item.nextInstallment {
                return (next.date, .secondary, Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
            }
            return nil
        }()

        if let info {
            Text(info.text)
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(info.fg)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(info.bg, in: Capsule())
        }
    }
}
