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
    @State private var detail = false
    let plan: PlanResult
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { detail = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.document.plan.frequency == .irregular ? "到月底还能花多少？" : "下次发薪前还能花多少？")
                            .font(.subheadline.weight(.medium))
                        Text("截至 " + plan.end + " · 已留 " + state.cash(plan.reserve))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(state.cash(plan.available)).font(.headline).monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .macHoverHighlight(cornerRadius: 8)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !state.hideAmounts {
                CardWarnings(plan: plan)
            }
        }.sheet(isPresented: $detail) { Group { 
            AvailableBreakdownSheet(plan: state.planResult ?? plan) }.macPanel()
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
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                if frequency != .irregular { Stepper("工资日 · 每月 \(first) 日", value: $first, in: 1...31) }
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
                }
                .adaptivePrimaryButtonStyle()
                .controlSize(.small)
                .disabled(frequency == .twice && first >= second)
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
                LabeledContent("净支出", value: state.money(summary.expense))
                LabeledContent("实际结余", value: state.money(summary.balance)).font(.headline)
                if !state.hideAmounts, let delta = summary.balanceDelta { DeltaBadge(delta, prefix: "比上月") }
                LabeledContent("其中贷款还款 · \(repayments.count) 笔", value: state.money(paid))
                LabeledContent("账户间转账（另列）", value: state.money(summary.transferVolume))
            }
            Section("钱花在哪里？") {
                if top.isEmpty { Text("暂无计入统计的支出") }
                ForEach(top.prefix(5)) { item in
                    Button {
                        state.selectedYear = year
                        state.selectedMonth = month
                        state.jumpToLedger(category: item.name, type: .expense)
                        state.ledgerFilter.throughDate = cutoff
                    } label: {
                        LabeledContent(item.name, value: state.money(item.amount))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .macHoverHighlight(cornerRadius: 6)
                }
            }
            Section("预算执行") {
                if budget.totalBudget > 0 {
                    LabeledContent("当月预算", value: state.money(budget.totalBudget))
                    LabeledContent(budget.remaining < 0 ? "超支" : "剩余", value: state.money(abs(budget.remaining)))
                } else { Text("未设月预算") }
                ForEach(budget.items.filter { $0.isOver }) { item in
                    LabeledContent(item.name + " 超出", value: state.money(item.spent - item.budget))
                }
            }
            Section("储蓄进度 · 按当前目标回看月末") {
                if doc.goals.isEmpty && doc.plan.pockets.isEmpty { Text("可在「资产 → 储蓄」添加目标") }
                ForEach(doc.goals) { g in
                    let value = LedgerCalculator.goalProgress(for: g, in: doc, asOf: cutoff).current
                    LabeledContent(g.name, value: state.money(value) + " / " + state.money(g.target))
                }
                ForEach(doc.plan.pockets) { pocket in
                    LabeledContent(pocket.name + " · 分罐", value: state.cash(pocket.balanceCents(asOf: cutoff)) + " / " + state.cash(pocket.target))
                }
            }
            if year == LedgerDate.year(of: state.today) && month == LedgerDate.month(of: state.today) {
                NavigationLink("回顾上月") {
                    MonthlyReview(year: month == 1 ? year - 1 : year, month: month == 1 ? 12 : month - 1)
                }
            }
        }.navigationTitle(String(year) + " 年 " + String(month) + " 月总结")
    }
}
