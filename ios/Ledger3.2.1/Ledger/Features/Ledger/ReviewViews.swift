import SwiftUI

struct LedgerCalendar: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @State private var month = Date()
    @State private var choice = Date()
    private let cal = Calendar(identifier:.gregorian)
    private var accent: Color { state.accentColor(for: colorScheme) }
    private var year:Int { cal.component(.year,from:month) }
    private var number:Int { cal.component(.month,from:month) }
    private var prefix:String { String(format:"%04d-%02d",year,number) }
    private var selected:String { LedgerDate.isoString(from:choice) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { move(-1) } label: {
                            Image(systemName: "chevron.left")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("上个月")
                        Spacer()
                        Button {
                            let todayDate = LedgerDate.date(from: state.today) ?? Date()
                            month = todayDate
                            choice = todayDate
                        } label: {
                            Text(prefix)
                                .font(.headline)
                                .monospacedDigit()
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        Spacer()
                        Button { move(1) } label: {
                            Image(systemName: "chevron.right")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("下个月")
                    }.buttonStyle(.borderless)
                    let first = LedgerDate.date(from:prefix+"-01") ?? month
                    let spaces = (cal.component(.weekday,from:first)+5)%7
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:7),spacing:5) {
                        ForEach(["一","二","三","四","五","六","日"],id:\.self) {
                            Text($0).font(.caption).foregroundStyle(.secondary).dynamicTypeSize(...DynamicTypeSize.xLarge)
                        }
                        ForEach(0..<spaces,id:\.self) { _ in Color.clear.frame(height:30) }
                        ForEach(1...LedgerDate.daysInMonth(year:year,month:number),id:\.self) { d in
                            cell(d)
                        }
                    }
                    Text("上行收入，下行净支出（青色为净退）。圆点代表发薪或到期安排，长按日期补记。").font(.caption).foregroundStyle(.secondary)
                }
                Section(selected) {
                    Button("补记当天流水",systemImage:"plus.circle") { add(choice) }
                    ForEach(LedgerCalculator.sortNewestFirst(state.document.transactions.filter { $0.date==selected })) { t in
                        let fromName = state.document.account(by: t.accountId)?.name ?? "账户"
                        let toName = t.toAccountId.flatMap { state.document.account(by: $0)?.name }
                        let titleText = t.type == .transfer ? "\(fromName) → \(toName ?? "账户")" : t.category
                        let sign = t.type == .income ? "+" : (t.type == .expense ? "−" : "")
                        let amountColor: Color = !t.include ? .secondary : (t.isExpenseOffset ? AppTheme.refundColor : AppTheme.color(for: t.type))
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(titleText).font(.subheadline.weight(.medium))
                                    if !t.include {
                                        Text("不计入").font(.caption2).foregroundStyle(AppTheme.warningColor)
                                    } else if t.isPendingPlanned == true {
                                        Text("计划").font(.caption2).foregroundStyle(AppTheme.transferColor)
                                    } else if t.balanceOnly == true {
                                        Text("仅余额").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                if !state.hideAmounts && !t.note.isEmpty {
                                    Text(t.note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            Text(state.hideAmounts ? "¥••••" : "\(sign)\(MoneyMath.format(t.amount))")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(amountColor)
                                .accessibilityLabel(state.hideAmounts ? "金额已隐藏" : "\(sign)\(MoneyMath.format(t.amount))")
                        }
                    }
                }
            }.navigationTitle("记账日历").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                let m = state.selectedMonth == 0 ? 1 : state.selectedMonth
                let key=String(format:"%04d-%02d",state.selectedYear,m)
                month=LedgerDate.date(from:key+"-01") ?? Date()
                choice=state.today.hasPrefix(key) ? (LedgerDate.date(from: state.today) ?? month) : month
            }
        }
    }
    private func move(_ delta:Int) {
        month=cal.date(byAdding:.month,value:delta,to:month) ?? month
        choice=month
    }
    private func add(_ date:Date) {
        state.calendarDate=date
        dismiss()
    }
    private func cell(_ d:Int) -> some View {
        let iso=prefix+String(format:"-%02d",d)
        let row=state.planResult?.daysByDate[iso]
        let maxDay=LedgerDate.daysInMonth(year:year,month:number)
        let plan = state.document.plan
        let paydays: [Int] = switch plan.frequency {
        case .once: [plan.salary]
        case .twice: [plan.salary, plan.bonus] + plan.extraDays
        case .irregular: []
        }
        let mark = paydays.contains { min(maxDay, $0) == d }
            || state.planResult?.scheduled.contains(where: { $0.date==iso }) == true
            || state.document.activeAccounts.contains(where: { min(maxDay,$0.dueDay ?? 0)==d })
        let value = row?.expense ?? 0
        let intensity = !state.hideAmounts && value > 0 ? min(0.24, 0.05 + Double(value) / 120000) : 0
        return VStack(spacing: 2) {
            Text("\(d)").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text(tiny(row?.income ?? 0)).foregroundStyle(AppTheme.incomeColor).lineLimit(1).minimumScaleFactor(0.45)
            Text(tiny(value)).foregroundStyle(value < 0 ? AppTheme.refundColor : AppTheme.expenseColor).lineLimit(1).minimumScaleFactor(0.45)
            Circle().fill(mark ? accent : .clear).frame(width: 4, height: 4)
        }.font(.caption2).monospacedDigit()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, minHeight: 48).padding(.vertical, 4)
        .background(AppTheme.expenseColor.opacity(intensity), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(iso == selected ? accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(iso == selected ? [.isButton, .isSelected] : .isButton)
        .onTapGesture { choice = LedgerDate.date(from: iso) ?? month }
        .onLongPressGesture { add(LedgerDate.date(from: iso) ?? month) }
    }
    private func tiny(_ n:Int64)->String {
        guard n != 0 else { return " " }
        if state.hideAmounts { return "••" }
        let absVal = abs(MoneyMath.fromCents(n))
        let sign = n < 0 ? "-" : ""
        if absVal >= 10_000 {
            let wan = absVal / 10_000
            return sign + (wan >= 10 ? String(format: "%.0f万", wan) : String(format: "%.1f万", wan))
        }
        return sign + String(format:"%.2f",absVal).replacingOccurrences(of:".00",with:"")
    }
}

struct FilterSummary: View {
    @Environment(AppState.self) var state
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    var edit: () -> Void

    private var details: String {
        let f = state.ledgerFilter
        var parts: [String] = []
        if f.ignorePeriod { parts.append("跨月") }
        if let category = f.category { parts.append(category) }
        if f.type != .all { parts.append(f.netCategory && f.type == .expense ? "净支出（含冲抵）" : f.type.rawValue) }
        if let id = f.accountId { parts.append(state.document.account(by: id)?.name ?? "原账户") }
        if let from = f.fromDate { parts.append(from + " 起") }
        if let through = f.throughDate { parts.append("截至 " + (through == state.today ? "今天" : through)) }
        if let low = f.minAmount { parts.append("最低 " + state.money(low)) }
        if let high = f.maxAmount { parts.append("最高 " + state.money(high)) }
        if !f.query.isEmpty { parts.append("搜索「" + f.query + "」") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button(action: edit) {
                    Text(state.ledgerFilter.fromBudget && size < .xxLarge ? "来自预算 · 修改筛选" : "修改筛选")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                if size < .xxLarge { Spacer(minLength: 0) }
                if state.ledgerFilter.fromBudget {
                    Button {
                        state.selectedTab = .budget
                    } label: {
                        Text("返回预算")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
                Button {
                    state.ledgerFilter = LedgerFilter(year: state.selectedYear, month: state.selectedMonth)
                } label: {
                    Text("清除全部")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            Button(action: edit) {
                Text(details)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(size >= .xxLarge ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .font(.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 6)
        .background(state.accentColor(for: scheme).opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct AdvancedFilter: View {
    private enum Field: Hashable { case query, low, high }
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    @FocusState private var focusedField: Field?
    @State private var selection = LedgerFilter(year: 2000, month: 1)
    @State private var from = Date()
    @State private var through = Date()
    @State private var low = ""
    @State private var high = ""
    @State private var startEnabled = false
    @State private var endEnabled = false
    @State private var crossMonth = false
    @State private var initialized = false

    private var categories: [String] {
        let document = state.document
        var values = Set(document.expenseCategories.map(\.name) + document.incomeCategories)
        values.formUnion(document.transactions.map(\.category))
        values.formUnion(document.transactions.compactMap(\.offsetExpenseCategory))
        if let cat = selection.category { values.insert(cat) }
        return values.filter { !$0.isEmpty }.sorted()
    }

    private var invalid: Bool {
        guard let minimum = strictNonNegativeCents(low), let maximum = strictNonNegativeCents(high) else { return true }
        return (!high.isEmpty && maximum < minimum) ||
            (startEnabled && endEnabled && LedgerDate.isoString(from: from) > LedgerDate.isoString(from: through))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("流水条件") {
                    Picker("类型", selection: $selection.type) {
                        ForEach(LedgerTypeFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("分类", selection: $selection.category) {
                        Text("全部分类").tag(String?.none)
                        ForEach(categories, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                    if selection.category != nil && selection.type == .expense {
                        Toggle("包含退款及报销冲抵", isOn: $selection.netCategory)
                    }
                    Picker("账户", selection: $selection.accountId) {
                        Text("全部账户").tag(String?.none)
                        ForEach(state.document.accounts) { Text($0.name).tag(Optional($0.id)) }
                    }
                    TextField("搜索类别、备注、账户、金额", text: $selection.query)
                        .focused($focusedField, equals: .query)
                }
                Section("时间范围") {
                    Toggle("跨月查询", isOn: $crossMonth)
                    if !crossMonth {
                        Text(String(selection.year) + " 年 " + (selection.month == 0 ? "全年" : "\(selection.month) 月"))
                    }
                    Toggle("限定起始日", isOn: $startEnabled)
                    if startEnabled { DatePicker("从", selection: $from, displayedComponents: .date) }
                    Toggle("限定结束日", isOn: $endEnabled)
                    if endEnabled { DatePicker("至", selection: $through, displayedComponents: .date) }
                }
                Section("金额范围") {
                    TextField("最低金额", text: $low)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .low)
                    TextField("最高金额", text: $high)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .high)
                    if invalid { Text("请核对日期顺序和金额范围。").foregroundStyle(AppTheme.expenseColor) }
                }
                Section {
                    Button("清除全部条件", role: .destructive) {
                        state.ledgerFilter = LedgerFilter(year: state.selectedYear, month: state.selectedMonth)
                        dismiss()
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("筛选明细").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !initialized else { return }
                initialized = true
                let f = state.ledgerFilter
                selection = f
                startEnabled = f.fromDate != nil
                endEnabled = f.throughDate != nil
                crossMonth = f.ignorePeriod
                from = f.fromDate.flatMap { LedgerDate.date(from:$0) } ?? Date()
                through = f.throughDate.flatMap { LedgerDate.date(from:$0) } ?? Date()
                low = f.minAmount.map { String($0) } ?? ""
                high = f.maxAmount.map { String($0) } ?? ""
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        selection.setDateRange(from: startEnabled ? LedgerDate.isoString(from:from) : nil,
                            through: endEnabled ? LedgerDate.isoString(from:through) : nil, crossMonth: crossMonth)
                        selection.minAmount = Double(low)
                        selection.maxAmount = Double(high)
                        if selection.category == nil || selection.type != .expense { selection.netCategory = false }
                        state.ledgerFilter = selection
                        dismiss()
                    }.disabled(invalid)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

struct TrashView: View {
    @Environment(AppState.self) var state
    @State private var confirm = false
    var body: some View {
        Group {
            if state.document.plan.trash.isEmpty {
                ContentUnavailableView(
                    "暂无已删除的流水",
                    systemImage: "trash",
                    description: Text("删除的流水会暂存于此，可随时恢复。")
                )
            } else {
                List {
                    ForEach(state.document.plan.trash.reversed()) { item in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.row.date + " · " + item.row.category)
                                    .font(.subheadline.weight(.medium))
                                Text(state.money(item.row.amount))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Button {
                                state.restoreItem(item)
                            } label: {
                                Text("恢复")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minHeight: 32)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    Section {
                        Button("清空回收站", role: .destructive) { confirm = true }
                    }
                }
            }
        }
        .navigationTitle("流水回收站")
        .alert("清空后只能从历史快照找回", isPresented: $confirm) {
            Button("清空", role: .destructive) { state.clearTrash() }
            Button("取消", role: .cancel) {}
        }
    }
}
struct FinanceReport: View {
    @Environment(AppState.self) var state
    @State private var yearly=false
    var body: some View {
        @Bindable var appState = state
        let year=state.selectedYear
        let month=yearly ? 0 : state.selectedMonth
        let summary=LedgerCalculator.periodSummary(
            year:year,
            month:month,
            in:state.document,
            asOf: state.today,
            includePlanned: state.includePlannedInReports
        )
        let list=summary.countedTransactions
        let netRows=LedgerCalculator.categoryNetBreakdown(rows: list)
        let positiveRows=netRows.filter { $0.netExpense > 0 }
        let netRefundRows=netRows.filter { $0.netExpense < 0 }
        let gross=list.filter { $0.type == .expense }.reduce(Int64(0)) { $0+MoneyMath.toCents($1.amount) }
        let refunds=list.filter(\.isExpenseOffset).reduce(Int64(0)) { $0+MoneyMath.toCents($1.amount) }
        List {
            if state.selectedMonth != 0 {
                Picker("周期", selection: $yearly) {
                    Text("月报").tag(false)
                    Text("年报").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Toggle("包含未来 / 待确认计划流水", isOn: $appState.includePlannedInReports)
            Section(String(year) + "年" + (month == 0 ? "全年" : String(month) + "月")) {
                LabeledContent("收入", value: state.money(summary.income)).monospacedDigit()
                LabeledContent("原始支出", value: state.cash(gross)).monospacedDigit()
                LabeledContent("退款与报销回款", value: state.cash(refunds)).monospacedDigit()
                LabeledContent("净支出", value: state.money(summary.expense)).monospacedDigit()
                LabeledContent("结余", value: state.money(summary.balance)).monospacedDigit()
                if !state.hideAmounts, let rate = summary.savingsRate {
                    LabeledContent("储蓄率", value: String(format: "%.1f%%", rate)).monospacedDigit()
                }
                if !state.hideAmounts {
                    ShareLink(item:state.currentName+" "+String(year)+"年"+(month==0 ? "" : String(month)+"月")+"\n收入 "+state.money(summary.income)+"\n净支出 "+state.money(summary.expense)+"\n结余 "+state.money(summary.balance)) {
                        Label("分享收支摘要",systemImage:"square.and.arrow.up")
                    }
                }
            }
            Section("净支出排行（原始支出 / 回款 / 净额）") {
                if positiveRows.isEmpty {
                    Text("本期无正向净支出").foregroundStyle(.secondary)
                }
                ForEach(positiveRows) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(row.name).fontWeight(.medium)
                            Spacer()
                            Text(state.money(row.netExpense)).monospacedDigit().fontWeight(.semibold)
                        }
                        if row.refundOffset > 0 {
                            Text("原始 \(state.money(row.grossExpense)) · 回款 −\(state.money(row.refundOffset))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !netRefundRows.isEmpty {
                Section("本期净退款（冲抵后小于 0，不虚增收入）") {
                    ForEach(netRefundRows) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(row.name).fontWeight(.medium)
                                Spacer()
                                Text(state.money(row.netExpense))
                                    .monospacedDigit()
                                    .fontWeight(.semibold)
                                    .foregroundStyle(AppTheme.refundColor)
                            }
                            Text("原始 \(state.money(row.grossExpense)) · 回款 −\(state.money(row.refundOffset))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("汽车费用") {
                let car=netRows.filter { LedgerCalculator.isVehicleCategory($0.name, customVehicleCategories: state.document.plan.vehicle) }
                if car.isEmpty {
                    Text("本期暂无车辆相关记录").foregroundStyle(.secondary)
                }
                ForEach(car) { c in
                    HStack {
                        Text(c.name)
                        Spacer()
                        Text(state.money(c.netExpense))
                            .monospacedDigit()
                            .foregroundStyle(c.netExpense < 0 ? AppTheme.refundColor : Color.primary)
                    }
                }
                LabeledContent("净合计", value: state.money(car.reduce(0.0) { $0 + $1.netExpense })).monospacedDigit()
                let missingCarCats = ["汽车油费","汽车保养","汽车保险","停车费","高速费"].filter { name in
                    !state.document.expenseCategories.contains(where: { $0.name == name })
                }
                Button(missingCarCats.isEmpty ? "常用汽车分类已全部添加" : "添加常用汽车分类") {
                    for name in missingCarCats {
                        state.addExpenseCategory(name:name)
                    }
                }
                .disabled(missingCarCats.isEmpty)
            }
            if let p=state.planResult {
                let avgCount = p.averageMonths ?? 0
                Section("本自然月趋势 · " + String(state.today.prefix(7))) {
                    LabeledContent("已发生固定与贷款项", value: state.cash(p.fixedSpent ?? 0)).monospacedDigit()
                    if let upcoming = p.upcomingMonthFixed, upcoming > 0 {
                        LabeledContent("本月待付支出（含逾期）", value: state.cash(upcoming)).monospacedDigit()
                    }
                    LabeledContent("本月日常净支出", value: state.cash(p.variableSpent ?? 0)).monospacedDigit()
                    LabeledContent("已付固定项 + 日常支出推算", value: state.cash(p.projection)).monospacedDigit()
                    Text("本自然月趋势按截至今日实记推算（不含未到账计划与待付项目）。转账只影响账户余额。").font(.caption).foregroundStyle(.secondary)
                    LabeledContent("上月净支出", value: state.cash(p.previous)).monospacedDigit()
                    LabeledContent(avgCount > 0 ? "近 \(avgCount) 个完整月平均支出" : "历史月平均支出（样本不足）", value: state.cash(p.average)).monospacedDigit()
                    if !state.hideAmounts {
                        ForEach(p.alerts, id: \.self) { Text($0).foregroundStyle(AppTheme.warningColor) }
                    }
                }
            }
        }.navigationTitle("收支报告")
    }
}
