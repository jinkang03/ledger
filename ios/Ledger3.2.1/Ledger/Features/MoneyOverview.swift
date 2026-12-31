import SwiftUI

struct CardWarnings: View {
    @Environment(AppState.self) private var state
    let plan: PlanResult
    var body: some View {
        ForEach(plan.cardRisks ?? []) { risk in
            let name = state.document.account(by: risk.id)?.name ?? "扣款账户"
            VStack(alignment: .leading, spacing: 4) {
                Label(name + " 还差 " + state.cash(risk.shortfall), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppTheme.warningColor).font(.subheadline.bold())
                Text("余额 \(state.cash(risk.balance))，至 \(plan.nextDate ?? plan.end) 待扣 \(state.cash(risk.need))，含交界日。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct PaydayOverview: View {
    @Environment(AppState.self) var state
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var detail = false
    let plan: PlanResult
    var body: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        VStack(alignment: .leading, spacing: 10) {
            Button { detail = true } label: {
                layout {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.document.plan.frequency == .irregular ? "到月底还能花多少？" : "下次发薪前还能花多少？")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("截至 " + plan.end + " · 已留 " + state.cash(plan.reserve))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !stacked { Spacer() }
                    HStack(spacing: 6) {
                        Text(state.cash(plan.available))
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(!state.hideAmounts && plan.available < 0 ? AppTheme.expenseColor : .primary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !state.hideAmounts {
                CardWarnings(plan: plan)
            }
        }.sheet(isPresented: $detail) {
            AvailableBreakdownSheet(plan: state.planResult ?? plan)
        }
    }
}

struct MoneyGuide: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) private var dismiss
    @State private var frequency = PaydayFrequency.twice
    @State private var first = 15
    @State private var second = 28
    @State private var loaded = false
    var body: some View {
        Form {
            Section("钱什么时候到账？") {
                Picker("收入规律", selection: $frequency) {
                    ForEach(PaydayFrequency.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented)
                if frequency != .irregular {
                    Stepper("工资日 · 每月 \(first) 日", value: $first, in: 1...(frequency == .twice ? 30 : 31))
                }
                if frequency == .twice {
                    Stepper("第二次 · 每月 \(second) 日", value: $second, in: 2...31)
                    if first >= second { Text("第二次应晚于工资日").foregroundStyle(AppTheme.expenseColor) }
                }
                Text(frequency == .irregular ? "按自然月安排，只计算实际到账收入。" : "每个发薪日开始一段新的消费周期。更多日期可在发薪设置添加。")
                    .font(.footnote)
                Button("使用这个周期") {
                    state.changePlan {
                        $0.frequency = frequency
                        $0.salary = first
                        $0.bonus = second
                    }
                    dismiss()
                }.disabled(frequency == .twice && first >= second)
            }
            Section("接下来这样记") {
                Label("在资产里添加账户，填今天的余额。专用储蓄卡关闭日常消费。", systemImage: "creditcard")
                Label("到账后记收入，选分配方案。已有收入若计入期初余额，避免重复补记。", systemImage: "arrow.down.circle")
                Label("自己的卡之间记转账，付给商家记支出。已经记过的转账可直接关联。", systemImage: "arrow.left.arrow.right")
                Label("月供在贷款中设一次即可。还款日核对已有支出，或确认新记。", systemImage: "calendar")
                Label("总览看发薪前能花多少，预算看整月花了多少，储蓄看离目标还差多少。", systemImage: "chart.bar")
            }.font(.subheadline)
        }
        .navigationTitle("按我的习惯记账")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: frequency) { _, newValue in
            if newValue == .twice {
                first = min(first, 30)
                second = max(first + 1, second)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            frequency = state.document.plan.frequency
            first = state.document.plan.salary
            second = state.document.plan.bonus
        }
    }
}

struct MonthlyReview: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let year: Int
    let month: Int

    private var cutoff: String {
        min(LedgerDate.clampedISO(year: year, month: month, day: 31), state.today)
    }
    var body: some View {
        let doc = state.document
        let summary = LedgerCalculator.periodSummary(year: year, month: month, in: doc, asOf: cutoff)
        let budget = LedgerCalculator.budgetOverview(year: year, month: month, in: doc, asOf: cutoff)
        let repayments = summary.countedTransactions.filter { $0.paymentKey != nil && $0.type == .expense }
        let paid = repayments.reduce(0.0) { $0 + $1.amount }
        let top = LedgerCalculator.categoryBreakdown(rows: summary.countedTransactions, type: .expense)
        List {
            Section("收支 · 截至 " + cutoff) {
                LabeledContent("到账收入", value: state.money(summary.income))
                    .monospacedDigit()
                LabeledContent("净支出", value: state.money(summary.expense))
                    .monospacedDigit()
                LabeledContent("实际结余", value: state.money(summary.balance))
                    .font(.headline)
                    .monospacedDigit()
                if !state.hideAmounts, let delta = summary.balanceDelta { DeltaBadge(delta, prefix: "比上月") }
                LabeledContent("其中贷款还款 · \(repayments.count) 笔", value: state.money(paid))
                    .monospacedDigit()
                LabeledContent("账户间转账（另列）", value: state.money(summary.transferVolume))
                    .monospacedDigit()
            }
            Section("钱花在哪里？") {
                if state.hideAmounts {
                    Label("隐私模式下已隐藏明细", systemImage: "eye.slash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if top.isEmpty {
                    Text("暂无计入统计的支出")
                        .foregroundStyle(.secondary)
                } else {
                    let rowLayout = typeSize >= .xxLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                    ForEach(top.prefix(5)) { item in
                        let vis = CategoryVisuals.resolve(category: item.name, type: .expense, customStyles: doc.categoryStyles)
                        let iconColor = vis.displayColor(for: colorScheme)
                        Button {
                            state.selectedYear = year
                            state.selectedMonth = month
                            state.jumpToLedger(category: item.name, type: .expense)
                            state.ledgerFilter.throughDate = cutoff
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(iconColor.opacity(0.14))
                                        .frame(width: 30, height: 30)
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(iconColor)
                                }
                                rowLayout {
                                    Text(item.name)
                                        .foregroundStyle(Color.primary)
                                    if typeSize < .xxLarge { Spacer(minLength: 8) }
                                    Text(state.money(item.amount))
                                        .monospacedDigit()
                                        .foregroundStyle(Color.secondary)
                                }
                                if typeSize >= .xxLarge { Spacer(minLength: 4) }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
            Section("预算执行") {
                if budget.totalBudget > 0 {
                    LabeledContent("当月预算", value: state.money(budget.totalBudget))
                        .monospacedDigit()
                    LabeledContent(state.hideAmounts ? "预算余量" : (budget.remaining < 0 ? "超支" : "剩余"),
                                   value: state.money(abs(budget.remaining)))
                        .monospacedDigit()
                } else {
                    Text("未设月预算")
                        .foregroundStyle(.secondary)
                }
                if state.hideAmounts {
                    Label("隐私模式下已隐藏明细", systemImage: "eye.slash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(budget.items.filter { $0.isOver }) { item in
                        LabeledContent(item.name + " 超出") {
                            Text(state.money(item.spent - item.budget))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.expenseColor)
                        }
                    }
                }
            }
            Section("储蓄进度 · 按当前目标回看月末") {
                if doc.goals.isEmpty && doc.plan.pockets.isEmpty {
                    Text("可在「资产 → 储蓄」添加目标")
                        .foregroundStyle(.secondary)
                }
                ForEach(doc.goals) { g in
                    let value = LedgerCalculator.goalProgress(for: g, in: doc, asOf: cutoff).current
                    LabeledContent(g.name, value: state.money(value) + " / " + state.money(g.target))
                        .monospacedDigit()
                }
                ForEach(doc.plan.pockets) { pocket in
                    LabeledContent(pocket.name + " · 分罐", value: state.cash(pocket.balanceCents(asOf: cutoff)) + " / " + state.cash(pocket.target))
                        .monospacedDigit()
                }
            }
            if year == LedgerDate.year(of: state.today) && month == LedgerDate.month(of: state.today) {
                NavigationLink("回顾上月") {
                    MonthlyReview(year: month == 1 ? year - 1 : year, month: month == 1 ? 12 : month - 1)
                }
            }
        }
        .navigationTitle(String(year) + " 年 " + String(month) + " 月总结")
        .navigationBarTitleDisplayMode(.inline)
    }
}
