import SwiftUI
@preconcurrency import UserNotifications

extension AppState {
    func cash(_ cents: Int64) -> String {
        MoneyMath.format(MoneyMath.fromCents(cents), hidden: hideAmounts)
    }
    func money(_ amount: Double) -> String { MoneyMath.format(amount, hidden: hideAmounts) }
}

func centsInput(_ text: String) -> Int64 {
    MoneyMath.toCents(MoneyMath.parseAmount(text) ?? 0)
}
func showInput(_ cents: Int64) -> String {
    cents == 0 ? "" : String(format: "%.2f", MoneyMath.fromCents(cents))
}

struct PlanSettings: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var frequency = PaydayFrequency.twice
    @State private var extraDays = Set<Int>()
    @State private var preview: PlanResult?
    @State private var previewBudget: BudgetOverview?
    @State private var first = 15
    @State private var second = 28
    @State private var capA = ""
    @State private var capB = ""
    @State private var hold = ""
    @State private var choices = Set<String>()
    @State private var useCustomAccounts = false
    @State private var touchedAccounts = false
    @State private var roll = false
    @State private var remind = false
    @State private var alerts = false
    @State private var refundRestoresCap = false
    @State private var reserveSameDay = false
    @State private var matchByCategory = true
    @State private var salaryRuleId = ""
    @State private var bonusRuleId = ""
    @State private var livingTarget = ""
    @State private var limitsRedacted = false
    @State private var error = ""
    @State private var loaded = false

    private var valid: Bool {
        (frequency != .twice || second > first) &&
        (limitsRedacted || [capA, capB, hold, livingTarget].allSatisfy { strictNonNegativeCents($0) != nil })
    }

    private var draft: FinancePlan {
        var p = state.document.plan
        p.frequency = frequency
        p.extraDays = extraDays.filter { $0 != first && $0 != second }.sorted()
        p.salary = first
        p.bonus = second
        if !limitsRedacted {
            p.firstLimit = centsInput(capA)
            p.secondLimit = centsInput(capB)
            p.reserve = centsInput(hold)
            p.livingBudget = centsInput(livingTarget)
        }
        p.updateParticipatingAccounts(useCustom: useCustomAccounts, selectedActiveIds: choices.sorted(), touchedSelection: touchedAccounts)
        p.rollover = roll
        p.refundRestoresPhaseCap = refundRestoresCap
        p.reserveSameDayPaydayBills = reserveSameDay
        p.matchPaydayByCategory = matchByCategory
        p.salaryRuleId = salaryRuleId.isEmpty ? nil : salaryRuleId
        p.bonusRuleId = bonusRuleId.isEmpty ? nil : bonusRuleId
        return p
    }

    private var cycleSettings: some View {
        let accent = state.accentColor(for: colorScheme)
        return Section {
            Picker("收入规律", selection: $frequency) {
                ForEach(PaydayFrequency.allCases, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented)
            if frequency != .irregular {
                Stepper("工资日 · 每月 \(first) 日", value: $first, in: 1...(frequency == .twice ? 30 : 31))
            }
            if frequency == .twice {
                Stepper("绩效日 · 每月 \(second) 日", value: $second, in: 2...31)
                if second <= first { Text("绩效日需晚于工资日").foregroundStyle(AppTheme.expenseColor) }
                DisclosureGroup("其他发薪日 · " + (extraDays.isEmpty ? "未设置" : extraDays.sorted().map(String.init).joined(separator: "、"))) {
                    ForEach(1...31, id: \.self) { day in
                        if day != first && day != second {
                            let selected = extraDays.contains(day)
                            Button {
                                if !extraDays.insert(day).inserted { extraDays.remove(day) }
                            } label: {
                                HStack {
                                    Text("每月 \(day) 日").foregroundStyle(Color.primary)
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .fontWeight(.semibold)
                                            .foregroundStyle(accent)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
            Text(frequency == .irregular ? "按自然月安排，到月底还可以花多少？只统计实际到账的钱。" : "每次发薪日开始新阶段。提前留好下次发薪前的账单，预计收入不提前算入。")
                .font(.footnote).foregroundStyle(.secondary)
            if limitsRedacted {
                Button {
                    Haptics.selection()
                    let p = state.document.plan
                    capA = showInput(p.firstLimit)
                    capB = showInput(p.secondLimit)
                    hold = showInput(p.reserve)
                    livingTarget = showInput(p.livingBudget)
                    limitsRedacted = false
                } label: {
                    Label("隐私模式已隐藏原上限与预留，点击显示并编辑", systemImage: "eye")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
            } else {
                LabeledContent(frequency == .irregular ? "本月日常上限" : "工资后阶段上限") {
                    TextField("选填", text: $capA)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                }
                if frequency == .twice {
                    LabeledContent("绩效后阶段上限") {
                        TextField("选填", text: $capB)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    }
                }
                LabeledContent("额外备用金") {
                    TextField("选填", text: $hold)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                }
                LabeledContent("月生活费参考") {
                    TextField("选填", text: $livingTarget)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                }
            }
        } header: { Text("什么时候有收入？") }
          footer: { Text("以上金额均可留空。阶段上限按日常消费扣减，固定账单和贷款单独预留。生活费目标只显示月度进度。") }
    }

    private var previewSection: some View {
        Section("按当前设置试算") {
            if !valid {
                Text("请检查日期和金额，金额最多两位小数。").foregroundStyle(AppTheme.expenseColor)
            } else if let preview {
                LabeledContent("阶段", value: preview.start + " 至 " + preview.end)
                LabeledContent("可用账户合计", value: state.cash(preview.balance))
                    .monospacedDigit()
                LabeledContent("待扣和备用金", value: state.cash(preview.reserve))
                    .monospacedDigit()
                LabeledContent("可花金额 · 保存前 → 保存后", value: state.cash(state.planResult?.available ?? preview.available) + " → " + state.cash(preview.available))
                    .monospacedDigit()
                    .foregroundStyle(.tint)
                if let budget = previewBudget {
                    LabeledContent("本月总预算（含结转）", value: state.money(budget.totalBudget))
                        .monospacedDigit()
                }
                CardWarnings(plan: preview)
            } else { Text("正在计算…") }
        }
    }

    var body: some View {
        let incomeRules = state.document.recurringRules.filter { $0.type == .income }
        Form {
            cycleSettings
            previewSection
            Section("退款和到账怎么处理？") {
                Toggle("上阶段的退款可增加本阶段额度吗？", isOn: $refundRestoresCap)
                Text("关闭时消费上限为硬上限，上阶段退款只补充账户余额；开启后允许释放本阶段可花上限并注明退款返还。").font(.caption)
                Toggle("下一阶段首日的账单提前留钱", isOn: $reserveSameDay)
                Text("关闭时仅在卡片内单独提示发薪日当天待扣风险；开启后提前计入预留，防止早于发薪扣款透支。").font(.caption)
                Toggle("记工资或绩效时自动标记到账", isOn: $matchByCategory)
                if !incomeRules.isEmpty {
                    Picker("绑定工资规则", selection: $salaryRuleId) {
                        Text("不指定").tag("")
                        ForEach(incomeRules) { r in Text(r.title).tag(r.id) }
                    }
                    Picker("绑定绩效规则", selection: $bonusRuleId) {
                        Text("不指定").tag("")
                        ForEach(incomeRules) { r in Text(r.title).tag(r.id) }
                    }
                }
                Text("仅影响余额的平账记录不会触发发薪已到账确认。").font(.caption)
            }
            Section("哪些账户的钱可以日常花？") {
                Toggle("自己选择日常账户", isOn: Binding(
                    get: { useCustomAccounts },
                    set: { newValue in
                        touchedAccounts = true
                        useCustomAccounts = newValue
                        if !newValue { choices.removeAll() }
                    }
                ))
                if useCustomAccounts {
                    let accent = state.accentColor(for: colorScheme)
                    if choices.isEmpty {
                        Label("原指定参与账户均已归档或未选择，当前不会自动纳入其他存款卡。请勾选新账户，或关闭上方开关以自动使用全部常用储蓄卡。", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.warningColor)
                    }
                    ForEach(state.document.activeAccounts) { a in
                        let selected = choices.contains(a.id)
                        Button {
                            touchedAccounts = true
                            if !choices.insert(a.id).inserted { choices.remove(a.id) }
                        } label: {
                            HStack {
                                Text(a.name).foregroundStyle(Color.primary)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(accent)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                } else {
                    Text("当前为自动模式：合计在用日常账户。专用储蓄卡和信用账户默认排除。").font(.caption).foregroundStyle(.secondary)
                }
                Text("手动指定后，若指定卡全部被归档，保存其他设置仍会保持提醒重选，绝不静默并入其他存款卡。").font(.caption)
            }
            Section("预算与提醒") {
                Toggle("上月没用完的预算留到本月", isOn:$roll)
                Text("只结转有流水的上个自然月的基础预算余款，全年预算不重复累计。").font(.caption)
                if let budget = previewBudget, roll {
                    Text("本月增加 " + state.money(budget.rolloverAmount) + " 预算，账户余额不变。").font(.footnote)
                }
                Toggle("账单到期提醒",isOn:$remind)
                Toggle("预算预警与消费异常提醒",isOn:$alerts)
                Text("预算使用达到 80% 或消费异常、预留不足时，尝试安排当天 20:00 提醒。").font(.caption)
                Text("账单提前 3 天、1 天和当天 09:00 提醒；通知仅对当前账本安排，最多保留系统队列前 60 条。贷款月供与固定账单均自动进入日程，请勿重复添加。").font(.caption)
                if !error.isEmpty { Text(error).foregroundStyle(AppTheme.expenseColor) }
            }
            Section("系统通知真实状态（仅当前账本）") {
                LabeledContent("当前账本", value: state.currentName)
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.notificationStatus.summaryText)
                        .font(.subheadline.weight(.medium))
                    Text("说明：此处显示已排入 iOS 本地通知队列的状态，系统队列不等于真机已送达。切换账本时会清理旧账本通知。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if case .scheduled(_, _, _, let entries) = state.notificationStatus, !entries.isEmpty {
                    DisclosureGroup("已入队通知明细（\(entries.count) 条）") {
                        ForEach(entries.prefix(20)) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(state.hideAmounts ? "隐私保护已开启 · 待确认安排" : item.title)
                                        .font(.caption.weight(.medium))
                                    Text("\(item.source == "loan" ? "来自贷款与分期" : (item.source == "recurring" ? "来自固定账单" : (item.source == "credit" ? "信用卡" : "预算"))) · 到期 \(item.dueDate)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(NotificationQueueStatus.formatFireDate(item.fireDate))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if let p = state.planResult {
                Section("已保存的近期计划安排（逾期及未来 62 天）") {
                    if p.scheduled.isEmpty {
                        Text("当前窗口内暂无待核对安排").foregroundStyle(.secondary)
                    }
                    ForEach(p.scheduled.prefix(40)) { b in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.date + " · " + b.title)
                                Text(b.sourceLabel + " · " + b.dashboardStatus).font(.caption2)
                                    .foregroundStyle(b.isOverdue ? AppTheme.warningColor : Color.secondary)
                            }
                            Spacer()
                            Text(state.cash(b.cents)).monospacedDigit()
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("发薪与预留")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: frequency) { _, newValue in
            if newValue == .twice {
                first = min(first, 30)
                second = max(first + 1, second)
            }
        }
        .task(id: loaded ? draft : nil) {
            preview = nil
            previewBudget = nil
            guard valid, loaded else { return }
            var copy = state.document
            copy.plan = draft
            let day = state.today
            do {
                try await Task.sleep(for: .milliseconds(160))
                let next = try await Task.detached { [copy] in
                    try PlanEngine.run(copy, today: day)
                }.value
                guard !Task.isCancelled else { return }
                preview = next
                previewBudget = LedgerCalculator.budgetOverview(year: LedgerDate.year(of: day), month: LedgerDate.month(of: day), in: copy, asOf: day)
            } catch let problem {
                if !Task.isCancelled { error = problem.localizedDescription }
            }
        }
        .task {
            await state.refreshNotificationStatus()
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let p=state.document.plan
            frequency=p.frequency; extraDays=Set(p.extraDays)
            first=p.salary; second=p.bonus
            if state.hideAmounts {
                limitsRedacted = true
                capA = ""
                capB = ""
                hold = ""
                livingTarget = ""
            } else {
                limitsRedacted = false
                capA=showInput(p.firstLimit); capB=showInput(p.secondLimit); hold=showInput(p.reserve)
                livingTarget = showInput(p.livingBudget)
            }
            choices=Set(p.accounts).intersection(state.document.activeAccounts.map(\.id))
            useCustomAccounts = p.useCustomAccounts || !choices.isEmpty
            touchedAccounts = false
            roll=p.rollover; remind=p.remind; alerts=p.warnBudget
            refundRestoresCap = p.refundRestoresPhaseCap
            reserveSameDay = p.reserveSameDayPaydayBills
            matchByCategory = p.matchPaydayByCategory
            salaryRuleId = p.salaryRuleId ?? ""
            bonusRuleId = p.bonusRuleId ?? ""
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    Task {
                        if remind || alerts {
                            let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) ?? false
                            guard ok else { error="通知未获授权，请在系统设置中开启或关闭这两个提醒选项后保存"; return }
                        }
                        let oldRemind = state.document.plan.remind
                        let oldWarn = state.document.plan.warnBudget
                        let updated = draft
                        state.changePlan { $0 = updated }
                        if remind != oldRemind || alerts != oldWarn {
                            state.changeNotificationPrefs { p in
                                p.remind = remind
                                p.warnBudget = alerts
                            }
                        }
                        dismiss()
                    }
                }
                .fontWeight(.semibold)
                .disabled(!valid)
            }
        }
    }
}

struct IncomeDistribution: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var expandHistoryMatches = false
    @State private var pending: Allocation?
    @State private var deletingScheme: String?
    @State private var onlyOpen = false
    @State private var allPeriods = false
    private let initialPeriod: (year: Int, month: Int)?

    private var period: (year: Int, month: Int)? {
        if let initialPeriod { return initialPeriod }
        return allPeriods ? nil : (state.selectedYear, state.selectedMonth)
    }

    init(onlyOpen: Bool = false, period: (Int, Int)? = nil) {
        _onlyOpen = State(initialValue: onlyOpen)
        self.initialPeriod = period
    }

    private var incomes: [Transaction] {
        LedgerCalculator.sortNewestFirst(state.document.transactions.filter { tx in
            guard tx.canDistribute(on: state.today) else { return false }
            guard let period else { return true }
            return LedgerCalculator.inPeriod(iso: tx.date, year: period.year, month: period.month)
        })
    }

    private var currentAllocations: [Allocation] {
        state.document.allocations.reversed().filter { row in
            guard row.draft != true else { return false }
            guard let period else { return true }
            return LedgerCalculator.inPeriod(iso: row.date, year: period.year, month: period.month)
        }
    }

    private var accent: Color { state.accentColor(for: colorScheme) }

    var body: some View {
        let available = incomes
        let displayed = onlyOpen ? available.filter { state.document.allocationState($0) != .complete } : available
        let plans = currentAllocations
        let rowLayout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        let toggleLayout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))

        ZStack {
            AmbientBackground()
            ScrollView {
                LazyVStack(spacing: 16) {
                    if initialPeriod == nil && !allPeriods {
                        IncomeTreeCard(tree: state.incomeTree)
                    }

                    LedgerCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(period == nil ? "选择一笔到账收入" : "本期到账收入", systemImage: "arrow.down.circle")
                                .font(.headline)
                            toggleLayout {
                                if initialPeriod == nil {
                                    filterPill(title: "全部月份", systemImage: "calendar", active: allPeriods) {
                                        allPeriods.toggle()
                                    }
                                }
                                filterPill(title: "只看待分配", systemImage: "circle", active: onlyOpen) {
                                    onlyOpen.toggle()
                                }
                            }
                            if available.isEmpty {
                                ContentUnavailableView(
                                    "先记一笔到账收入",
                                    systemImage: "banknote",
                                    description: Text("记录工资、绩效或奖金后，可以一次安排多个去向。")
                                )
                                Button {
                                    state.activeSheet = .quickEntry(editing: nil, initialType: .income)
                                } label: {
                                    Text("记一笔收入")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(state.onAccentForeground(for: colorScheme))
                                        .frame(maxWidth: .infinity, minHeight: 32)
                                }
                                .buttonStyle(.glassProminent)
                            } else if displayed.isEmpty {
                                Label("这些收入都已分配完毕", systemImage: "checkmark.circle.fill")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppTheme.incomeColor)
                            } else {
                                ForEach(displayed) { tx in
                                    Divider()
                                    let status = state.document.allocationState(tx)
                                    let tint = status == .complete ? AppTheme.incomeColor : accent
                                    let subtitle = tx.date
                                        + " · " + (state.document.account(by: tx.accountId)?.name ?? "未知账户")
                                        + (state.hideAmounts || tx.note.isEmpty ? "" : " · " + tx.note)
                                    NavigationLink {
                                        IncomePlanner(income: tx)
                                    } label: {
                                        rowLayout {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(tx.category)
                                                    .font(.headline)
                                                    .foregroundStyle(.primary)
                                                Text(subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                            }
                                            if typeSize < .xxLarge { Spacer(minLength: 6) }
                                            HStack(spacing: 8) {
                                                Text(status.rawValue)
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(tint)
                                                    .padding(.vertical, 3)
                                                    .padding(.horizontal, 8)
                                                    .background(tint.opacity(0.12), in: Capsule())
                                                    .fixedSize(horizontal: true, vertical: false)
                                                Text(state.money(tx.amount))
                                                    .font(.subheadline.bold())
                                                    .monospacedDigit()
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.65)
                                                Image(systemName: "chevron.right")
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        .padding(.vertical, 4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    LedgerCard {
                        VStack(alignment: .leading, spacing: 12) {
                            rowLayout {
                                Label("计划与实记", systemImage: "arrow.left.arrow.right")
                                    .font(.headline)
                                if typeSize < .xxLarge { Spacer(minLength: 6) }
                                Button {
                                    state.openAssetsFlow()
                                    dismiss()
                                } label: {
                                    Text("查看资金流向")
                                        .font(.caption.weight(.semibold))
                                        .frame(minHeight: 28)
                                }
                                .buttonStyle(.glass)
                                .frame(minHeight: 44)
                            }
                            Toggle("匹配更早的转账", isOn: $expandHistoryMatches)
                                .font(.subheadline)
                            Text("只记录已经发生的转账。若明细里已有这笔转账，请选择关联。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if plans.isEmpty {
                                Text("还没有已确认的分配计划")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(plans) { a in
                                    Divider()
                                    allocationRow(a)
                                }
                            }
                        }
                    }

                    LedgerCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("常用分配方案", systemImage: "square.stack")
                                .font(.headline)
                            ForEach(state.document.savedSchemes, id: \.name) { scheme in
                                DisclosureGroup(scheme.name) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ForEach(scheme.rules) { rule in
                                            let value = rule.takesRemaining == true ? "全部余款" : (rule.percent ? showInput(rule.value) + "%" : state.cash(rule.value))
                                            LabeledContent(state.document.account(by: rule.to)?.name ?? "请重选账户", value: value)
                                                .font(.subheadline)
                                                .monospacedDigit()
                                        }
                                        Button(role: .destructive) {
                                            deletingScheme = scheme.name
                                        } label: {
                                            Text("删除方案")
                                                .font(.caption.weight(.semibold))
                                                .frame(minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.top, 6)
                                }
                            }
                            Text("在上方选择收入，添加去向并勾选「保存为常用方案」。下次同类收入会自动填好，可临时调整。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("分配收入")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: state.selectedYear) { _, _ in allPeriods = false }
        .onChange(of: state.selectedMonth) { _, _ in allPeriods = false }
        .confirmationDialog("已在银行完成转账？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { row in
            Button("已转账，记入今天的明细") { state.link(row) }
            Button("返回", role: .cancel) {}
        } message: { row in
            Text(matches(row).isEmpty ? "将更新两个账户的账面余额。" : "找到可关联的转账，请优先核对已有流水，避免重复记账。")
        }
        .confirmationDialog("删除常用分配方案？", isPresented: Binding(get: { deletingScheme != nil }, set: { if !$0 { deletingScheme = nil } }),
                            titleVisibility: .visible, presenting: deletingScheme) { name in
            Button("删除方案「\(name)」", role: .destructive) {
                state.removeScheme(name)
                deletingScheme = nil
            }
            Button("取消", role: .cancel) { deletingScheme = nil }
        } message: { _ in
            Text("删除后不会影响已生成的历史分配记录。")
        }
    }

    private func filterPill(title: String, systemImage: String, active: Bool, action: @escaping () -> Void) -> some View {
        let fg: Color = active ? state.onAccentForeground(for: colorScheme) : .primary
        let bg: Color = active ? accent : Color.primary.opacity(0.08)
        return Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: active ? "checkmark.circle.fill" : systemImage)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(bg, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func candidateLabel(_ t: Transaction) -> String {
        let base = "关联 \(t.date) \(state.money(t.amount))"
        return (state.hideAmounts || t.note.isEmpty) ? base : "\(base) \(t.note)"
    }

    @ViewBuilder
    private func allocationRow(_ a: Allocation) -> some View {
        let status = state.document.allocationLinkStatus(for: a, asOf: state.today)
        let notePart = (state.hideAmounts || a.note.isEmpty) ? "" : " · \(a.note)"
        let fromName = state.document.account(by: a.fromAccountId)?.name ?? "未知"
        let toName = state.document.account(by: a.toAccountId)?.name ?? "未知"
        let routeTitle = (fromName == toName && a.fromAccountId == a.toAccountId) ? fromName : "\(fromName) → \(toName)"
        let headerLayout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))

        VStack(alignment: .leading, spacing: 6) {
            headerLayout {
                Text(routeTitle)
                    .font(.subheadline.bold())
                    .lineLimit(2)
                if typeSize < .xxLarge { Spacer(minLength: 4) }
                Text(state.money(a.amount))
                    .font(.subheadline.bold())
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            Text("\(a.date)\(notePart)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            let actionLayout = typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 12))
            switch status {
            case .matched:
                actionLayout {
                    Label("已实记（核对一致）", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.incomeColor)
                    if typeSize < .xxLarge { Spacer() }
                    Button {
                        state.unlinkAllocation(a.id)
                    } label: {
                        Text("解除关联")
                            .foregroundStyle(Color.secondary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            case .selfRetained:
                Text("原卡留存").foregroundStyle(.secondary)
            case .partial(_, let transferred, let remaining):
                VStack(alignment: .leading, spacing: 2) {
                    Label("已转 \(state.cash(transferred))，还差 \(state.cash(remaining))", systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(AppTheme.warningColor)
                    VStack(alignment: .leading, spacing: 0) {
                        Menu {
                            Button("补记差额 \(state.cash(remaining))") { pending = a }
                            ForEach(matches(a)) { t in
                                Button(candidateLabel(t)) { state.link(a, existing: t) }
                            }
                        } label: {
                            Text("继续补转")
                                .font(.caption.weight(.semibold))
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        if state.document.incomeReference(for: a) == nil {
                            Button {
                                state.syncAllocationAmountWithLinkedTx(a.id)
                            } label: {
                                Text("按实转更新计划")
                                    .font(.caption.weight(.semibold))
                                    .frame(minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                        }
                        Button {
                            state.unlinkAllocation(a.id)
                        } label: {
                            Text("解除关联")
                                .foregroundStyle(Color.secondary)
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            case .mismatched(_, let reason):
                VStack(alignment: .leading, spacing: 2) {
                    Label("关联记录已变动：\(reason)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.expenseColor)
                    actionLayout {
                        if state.document.incomeReference(for: a) == nil {
                            Button {
                                state.syncAllocationAmountWithLinkedTx(a.id)
                            } label: {
                                Text("按实转更新计划")
                                    .font(.caption.weight(.semibold))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                        }
                        Button(role: .destructive) {
                            state.unlinkAllocation(a.id)
                        } label: {
                            Text("解除关联")
                                .foregroundStyle(AppTheme.expenseColor)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            case .unlinked:
                Menu {
                    Button("已转，补记账内转账") { pending = a }
                    ForEach(matches(a)) { t in
                        Button(candidateLabel(t)) { state.link(a, existing: t) }
                    }
                } label: {
                    Text("确认划转")
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .font(.caption)
        .padding(.vertical, 2)
    }

    private func matches(_ a: Allocation) -> [Transaction] {
        state.document.candidateTransfers(
            for: a,
            cycleStart: state.planResult?.start,
            cycleEnd: state.planResult?.end,
            includeHistory: expandHistoryMatches
        ).filter { $0.date <= state.today && $0.fixedRule == nil && $0.balanceOnly != true }
    }
}

extension PlanResult.Bill {
    var sourceLabel: String {
        kind == "loan" ? "来自贷款与分期" : "来自固定账单"
    }
    var dashboardKind: String {
        switch kind {
        case "income": return "来自固定账单 · 收入"
        case "transfer": return "来自固定账单 · 转账"
        case "loan": return "来自贷款与分期"
        default: return "来自固定账单 · 支出"
        }
    }
    var dashboardStatus: String {
        let prefix = isOverdue ? "已过期，待核对" : "待核对"
        return prefix + (affectsReserve ? " · 已预留" : " · 未扣预留")
    }
}
/// Native Sheet 1: 「可花金额怎么算」— transparent cent-exact breakdown of payday available cash.
struct AvailableBreakdownSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let plan: PlanResult

    private var accent: Color { state.accentColor(for: colorScheme) }

    private var participatingNames: String {
        let p = state.document.plan
        if plan.needsAccountReselect == true || (p.useCustomAccounts && p.accounts.isEmpty) {
            return "未选择（原指定账户已归档，请重新指定）"
        }
        let active = state.document.activeAccounts
        let chosen: [Account]
        if !p.accounts.isEmpty {
            let set = Set(p.accounts)
            chosen = active.filter { set.contains($0.id) }
        } else {
            chosen = active.filter { $0.effectiveKind != .credit && $0.savingsOnly != true }
        }
        return chosen.isEmpty ? "暂无参与账户" : chosen.map(\.name).joined(separator: "、")
    }

    private var activePhaseCap: Int64 {
        let isFirstPhase = plan.firstPhase ?? (plan.next == "绩效")
        return isFirstPhase ? state.document.plan.firstLimit : state.document.plan.secondLimit
    }

    var body: some View {
        let leftAfterReserve = plan.balance - plan.reserve
        let cap = activePhaseCap
        let capRemaining = cap > 0 ? (cap - plan.spent) : nil
        let limitedByCap = capRemaining != nil && (capRemaining ?? 0) < leftAfterReserve
        let livingTargetCents = state.document.plan.livingBudget
        let livingUsed = LedgerCalculator.livingExpense(
            year: LedgerDate.year(of: state.today),
            month: LedgerDate.month(of: state.today),
            in: state.document,
            asOf: state.today
        )

        NavigationStack {
            List {
                if state.hideAmounts {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("可花金额、预留明细与周期提醒已隐藏", systemImage: "eye.slash")
                                .font(.subheadline.weight(.semibold))
                            Button("显示金额") {
                                state.hideAmounts = false
                            }
                            .buttonStyle(.glass)
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    Section("计算步骤（\(plan.start) – \(plan.end)）") {
                        LabeledContent("参与计算账户") {
                            Text(participatingNames)
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent("参与账户实际余额", value: state.cash(plan.balance))
                            .monospacedDigit()
                        LabeledContent("减去待扣账单与额外预留", value: "−" + state.cash(plan.reserve))
                            .monospacedDigit()
                        LabeledContent("扣预留后账上余款", value: state.cash(leftAfterReserve))
                            .monospacedDigit()
                        if cap > 0, let capRem = capRemaining {
                            LabeledContent("本阶段消费上限", value: state.cash(cap))
                                .monospacedDigit()
                            LabeledContent("本阶段已用日常额度", value: state.cash(plan.spent))
                                .monospacedDigit()
                            if let credit = plan.priorPhaseRefundCredit, credit > 0 {
                                LabeledContent(
                                    state.document.plan.refundRestoresPhaseCap ? "上期退款返还（已释放额度）" : "上期退款（仅补余额，不扩上限）",
                                    value: "+" + state.cash(credit)
                                )
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.refundColor)
                            }
                            LabeledContent("本阶段剩余上限", value: state.cash(capRem))
                                .monospacedDigit()
                        }
                        LabeledContent(plan.available < 0 ? "发薪前资金缺口" : "发薪前可花") {
                            Text(state.cash(abs(plan.available)))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundStyle(plan.available < 0 ? AppTheme.expenseColor : accent)
                        }
                        LabeledContent("剩余天数（含今天，不含发薪日）", value: "\(plan.days) 天")
                        LabeledContent("每天可用（向下取到分）") {
                            Text(state.cash(plan.daily))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundStyle(accent)
                        }
                    }

                    if livingTargetCents > 0 {
                        let targetAmt = MoneyMath.fromCents(livingTargetCents)
                        let livingRemaining = MoneyMath.round2(targetAmt - livingUsed)
                        let livingRatio = targetAmt > 0 ? max(0, livingUsed / targetAmt) : 0
                        Section("本月生活费参考（不含固定账单与贷款）") {
                            LabeledContent("参考目标", value: state.money(targetAmt))
                                .monospacedDigit()
                            LabeledContent("本月已用生活费", value: state.money(livingUsed))
                                .monospacedDigit()
                            LabeledContent(livingRemaining < 0 ? "已超出参考" : "剩余参考额度") {
                                Text(state.money(abs(livingRemaining)))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundStyle(livingRemaining < 0 ? AppTheme.expenseColor : accent)
                            }
                            ProgressView(value: min(1.0, livingRatio))
                                .tint(livingRemaining < 0 ? AppTheme.expenseColor : (livingRatio >= 0.8 ? AppTheme.warningColor : accent))
                        }
                    }

                    if cap > 0 {
                        Section("当前瓶颈说明") {
                            Text(limitedByCap
                                 ? "本阶段最终受「阶段消费上限」限制（剩余上限低于账上扣除预留后的余款）。"
                                 : "本阶段最终受「参与账户余额扣除待扣预留」限制。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let sameDay = plan.sameDayReserve, sameDay > 0 {
                        Section("发薪同日风险提示") {
                            Text(state.document.plan.reserveSameDayPaydayBills
                                 ? "发薪日（\(plan.nextDate ?? "")）当天有待扣 \(state.cash(sameDay))，已按「同日优先」计入上方预留。"
                                 : "发薪日（\(plan.nextDate ?? "")）当天另有待扣 \(state.cash(sameDay))，当前未计入预留；若扣款早于入账，建议在「发薪与预留」中开启同日优先。")
                                .font(.caption)
                                .foregroundStyle(AppTheme.warningColor)
                        }
                    }

                    if !(plan.cardRisks ?? []).isEmpty {
                        Section("账户预留不足提醒") {
                            CardWarnings(plan: plan)
                        }
                    }
                    if !plan.alerts.isEmpty {
                        Section("当前提醒") {
                            ForEach(plan.alerts, id: \.self) { msg in
                                Label(msg, systemImage: "exclamationmark.circle")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.warningColor)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink("调整发薪日、上限与参与账户") {
                        PlanSettings()
                    }
                } footer: {
                    Text("未勾选的储蓄卡单独保留，未来未到账收入不提前计入。固定账单确认扣款后，余额与预留同步减少，可花金额保持稳定。")
                }
            }
            .navigationTitle("可花金额怎么算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

/// Native Sheet 2: 「账单核对」— unified confirmation, linking existing expense, unlinking, skip, or reopen for both recurring bills and loan installments.
struct BillCheckSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let bill: PlanResult.Bill?
    let confirmedRule: (rule: RecurringRule, month: String, tx: Transaction?)?
    var loanTarget: (loanId: String, installmentId: String)? = nil

    @State private var duplicateWarningPending = false
    @State private var showBlockedLoanDetails = false

    private var accent: Color { state.accentColor(for: colorScheme) }

    private var matchingRule: RecurringRule? {
        if let rId = bill?.ruleId, !rId.isEmpty {
            return state.document.recurringRules.first(where: { $0.id == rId })
        }
        if let id = confirmedRule?.rule.id {
            return state.document.recurringRules.first(where: { $0.id == id }) ?? confirmedRule?.rule
        }
        return nil
    }

    private var matchingLoan: (loan: Loan, item: PlanResult.Instalment, scheduledBill: PlanResult.Bill?)? {
        guard let plan = state.planResult else { return nil }
        if let target = loanTarget {
            guard let loan = state.document.plan.loans.first(where: { $0.id == target.loanId }),
                  let debt = plan.loans.first(where: { $0.id == target.loanId }),
                  let inst = debt.items.first(where: { $0.id == target.installmentId }) else { return nil }
            let sb = plan.scheduled.first(where: { $0.id == inst.id && $0.kind == "loan" })
            return (loan, inst, sb)
        }
        guard let b = bill, b.kind == "loan" else { return nil }
        for debt in plan.loans {
            if let inst = debt.items.first(where: { $0.id == b.id }),
               let loan = state.document.plan.loans.first(where: { $0.id == debt.id }) {
                let sb = plan.scheduled.first(where: { $0.id == b.id })
                return (loan, inst, sb)
            }
        }
        return nil
    }

    private func candidateExistingTransactions(for rule: RecurringRule, month: String) -> [Transaction] {
        let rows = state.document.transactions.filter { tx in
            LedgerCalculator.canLinkBill(tx, to: rule, month: month, today: state.today)
        }
        return Array(LedgerCalculator.sortNewestFirst(rows).prefix(6))
    }

    private func linkedTransaction(for installmentId: String) -> Transaction? {
        state.document.transactions.first {
            $0.paymentKey == installmentId && state.document.isEffectiveLoanPayment($0, asOf: state.today)
        }
    }

    private func candidateOptionLabel(_ tx: Transaction, plannedDate: String) -> String {
        let diff = LedgerCalculator.dateDifferenceLabel(actualDate: tx.date, plannedDate: plannedDate)
        let amt = state.money(tx.amount)
        let notePart = (state.hideAmounts || tx.note.isEmpty) ? "" : " · \(tx.note)"
        return "\(tx.date)（\(diff)）· \(tx.category) · \(amt)\(notePart)"
    }

    var body: some View {
        NavigationStack {
            List {
                if let pair = matchingLoan {
                    loanInstallmentBody(loan: pair.loan, item: pair.item, scheduledBill: pair.scheduledBill)
                } else if let snapshot = bill,
                          let b = state.planResult?.scheduled.first(where: { $0.id == snapshot.id }) {
                    recurringBillBody(b: b)
                } else if bill != nil || loanTarget != nil {
                    Text("这笔安排已更新，请返回账单日程重新核对。")
                } else if let done = confirmedRule {
                    handledRecurringBody(done: done)
                }
            }
            .navigationTitle("账单核对")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .ledgerToastOverlay()
    }

    @ViewBuilder
    private func loanInstallmentBody(loan: Loan, item: PlanResult.Instalment, scheduledBill: PlanResult.Bill?) -> some View {
        let accName = state.document.account(by: loan.account)?.name ?? "扣款账户"
        let linkedTx = linkedTransaction(for: item.id)
        let isPaid = item.paid || linkedTx != nil
        let notYetDue = item.date > state.today
        let accountArchived = state.document.account(by: loan.account)?.isArchived != false
        let candidates = isPaid ? [] : LedgerCalculator.candidateLoanTransactions(for: loan, installment: item, in: state.document, today: state.today)
        let probableDups = isPaid ? [] : LedgerCalculator.probableDuplicateLoanExpenses(for: loan, installment: item, in: state.document, today: state.today)
        let blocked = isPaid ? [] : LedgerCalculator.blockedLoanCandidates(for: loan, installment: item, in: state.document, today: state.today)
        let reminderDesc = ReminderCenter.nextReminderDescription(
            for: item.id,
            dueDate: item.date,
            inScheduledWindow: scheduledBill != nil,
            status: state.notificationStatus,
            remindEnabled: state.document.plan.remind,
            now: state.notificationNowProvider()
        )

        Section("账单明细") {
            LabeledContent("来源", value: "来自贷款与分期")
            LabeledContent("项目", value: loan.name)
            LabeledContent("本期应还", value: state.cash(item.cents))
                .monospacedDigit()
            LabeledContent("本金 / 利息", value: "\(state.cash(item.principal)) / \(state.cash(item.interest))")
                .monospacedDigit()
            LabeledContent("计划还款日", value: item.date)
            LabeledContent("扣款账户", value: accName)
            LabeledContent("当前状态") {
                if isPaid {
                    Label("已入账", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.incomeColor)
                } else if let sb = scheduledBill {
                    Text(sb.dashboardStatus)
                        .fontWeight(.semibold)
                        .foregroundStyle(sb.isOverdue ? AppTheme.warningColor : accent)
                } else {
                    Text(notYetDue ? "尚未进入 62 天日程窗口" : "待核对 · 未扣预留")
                        .foregroundStyle(.secondary)
                }
            }
            if !isPaid {
                LabeledContent("系统通知") {
                    Text(reminderDesc)
                        .font(.caption)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                }
            }
        }

        if let tx = linkedTx {
            Section("已关联还款流水") {
                LabeledContent("实际扣款日", value: tx.date)
                LabeledContent("与计划日差异", value: LedgerCalculator.dateDifferenceLabel(actualDate: tx.date, plannedDate: item.date))
                LabeledContent("分类", value: tx.category)
                LabeledContent("金额", value: state.money(tx.amount)).monospacedDigit()
                if !state.hideAmounts && !tx.note.isEmpty {
                    LabeledContent("备注", value: tx.note)
                }
            }
            Section("解除与更正") {
                Button {
                    if state.unlinkLoanInstallment(loanId: loan.id, installmentId: item.id, txId: tx.id) {
                        dismiss()
                    }
                } label: {
                    Label("仅解除关联（保留原流水与余额）", systemImage: "link.badge.minus")
                }
                Button("删除还款流水并恢复待还", role: .destructive) {
                    let before = state.revision
                    state.deleteTransaction(id: tx.id)
                    if before != state.revision { dismiss() }
                }
                Text("仅解除关联不会改变账户余额，原流水将恢复原有统计口径；本期恢复待还后，若满足发薪周期条件将自动恢复预留。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                Text(scheduledBill?.affectsReserve == true
                     ? "本期已从参与账户的可用资金中预留。若你之前已经手动记过这笔还款，请使用下方「关联已有支出」，避免重复扣减余额。"
                     : "此期当前未扣除本阶段预留（可能扣款卡未参与计算或未进入本发薪周期）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !probableDups.isEmpty {
                Section("检测到可能已记过的还款支出") {
                    ForEach(probableDups.prefix(3)) { tx in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(candidateOptionLabel(tx, plannedDate: item.date))
                                .font(.subheadline.weight(.medium))
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 12) {
                                    Button {
                                        if state.linkLoanInstallment(loanId: loan.id, installmentId: item.id, existingTx: tx) {
                                            dismiss()
                                        }
                                    } label: {
                                        Text("关联此支出（不重复扣款）")
                                            .font(.caption.weight(.semibold))
                                            .fixedSize(horizontal: true, vertical: false)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    Button {
                                        state.jumpToLedgerDate(tx.date, accountId: tx.accountId)
                                        dismiss()
                                    } label: {
                                        Text("查看明细")
                                            .font(.caption)
                                            .foregroundStyle(Color.secondary)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    Button {
                                        if state.linkLoanInstallment(loanId: loan.id, installmentId: item.id, existingTx: tx) {
                                            dismiss()
                                        }
                                    } label: {
                                        Text("关联此支出（不重复扣款）")
                                            .font(.caption.weight(.semibold))
                                            .frame(minHeight: 44, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    Button {
                                        state.jumpToLedgerDate(tx.date, accountId: tx.accountId)
                                        dismiss()
                                    } label: {
                                        Text("查看明细")
                                            .font(.caption)
                                            .foregroundStyle(Color.secondary)
                                            .frame(minHeight: 44, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section("贷款期次操作") {
                Button {
                    if !probableDups.isEmpty {
                        duplicateWarningPending = true
                    } else if state.confirmLoanInstallment(loanId: loan.id, installmentId: item.id) {
                        dismiss()
                    }
                } label: {
                    Label("确认新记一笔（\(state.cash(item.cents))）", systemImage: "checkmark.circle.fill")
                        .fontWeight(.semibold)
                }
                .disabled(notYetDue || accountArchived)
                .confirmationDialog("可能已记过这笔还款", isPresented: $duplicateWarningPending, titleVisibility: .visible) {
                    if let first = probableDups.first {
                        Button("关联已有支出（\(first.date) · 不重复扣款）") {
                            if state.linkLoanInstallment(loanId: loan.id, installmentId: item.id, existingTx: first) {
                                dismiss()
                            }
                        }
                        Button("查看明细核对") {
                            state.jumpToLedgerDate(first.date, accountId: first.accountId)
                            dismiss()
                        }
                    }
                    Button("确为两笔，仍新记一笔", role: .destructive) {
                        if state.confirmLoanInstallment(loanId: loan.id, installmentId: item.id) {
                            dismiss()
                        }
                    }
                    Button("返回", role: .cancel) {}
                } message: {
                    Text("在「\(accName)」发现 \(probableDups.count) 笔同金额（\(state.cash(item.cents))）的近期普通支出。直接新记一笔会导致账户余额重复扣减。")
                }

                if !candidates.isEmpty {
                    Menu {
                        ForEach(candidates.prefix(8)) { tx in
                            Button(candidateOptionLabel(tx, plannedDate: item.date)) {
                                if state.linkLoanInstallment(loanId: loan.id, installmentId: item.id, existingTx: tx) {
                                    dismiss()
                                }
                            }
                        }
                    } label: {
                        Label("关联已有支出（保留原流水，不重复扣款）", systemImage: "link")
                    }
                } else {
                    Text("当前无符合条件（同账户、同金额、已入账、未绑定且无报销/退款冲突）的可关联支出。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !blocked.isEmpty {
                    DisclosureGroup("有 \(blocked.count) 笔同额支出因规则限制不可直接关联", isExpanded: $showBlockedLoanDetails) {
                        ForEach(blocked.prefix(5), id: \.tx.id) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(entry.tx.date) · \(entry.tx.category) · \(state.money(entry.tx.amount))")
                                    .font(.caption.weight(.medium))
                                Text(entry.reason)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .font(.caption)
                }

                if notYetDue {
                    Text("尚未到还款日（\(item.date)），到期当天起可新记一笔；若已提前实际扣款并手记支出，可在上方直接关联该笔已入账支出。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if accountArchived {
                    Text("扣款账户已归档，请先恢复账户或编辑贷款更换扣款账户。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.expenseColor)
                }
            }
        }
    }

    @ViewBuilder
    private func recurringBillBody(b: PlanResult.Bill) -> some View {
        let accName: String = {
            if let rule = matchingRule {
                let from = state.document.account(by: rule.accountId)?.name ?? "扣款账户"
                if rule.type == .transfer {
                    let to = rule.toAccountId.flatMap { state.document.account(by: $0)?.name } ?? "转入账户"
                    return "\(from) → \(to)"
                }
                return from
            }
            return "参与账户"
        }()
        let statusText = b.dashboardStatus
        let reminderDesc = ReminderCenter.nextReminderDescription(
            for: b.id,
            dueDate: b.date,
            inScheduledWindow: true,
            status: state.notificationStatus,
            remindEnabled: state.document.plan.remind,
            now: state.notificationNowProvider()
        )

        Section("账单明细") {
            LabeledContent("来源", value: b.sourceLabel)
            LabeledContent("项目", value: b.title)
            LabeledContent("本期金额", value: state.cash(b.cents))
                .monospacedDigit()
            LabeledContent("计划日期", value: b.date)
            LabeledContent("关联账户", value: accName)
            LabeledContent("当前状态") {
                Text(statusText)
                    .fontWeight(.semibold)
                    .foregroundStyle(b.isOverdue ? AppTheme.warningColor : accent)
            }
            LabeledContent("系统通知") {
                Text(reminderDesc)
                    .font(.caption)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            Text(b.affectsReserve
                 ? "本期已从参与账户的可用资金中预留。核对前请先查看是否存在相同流水。"
                 : "此项未从当前阶段的可用资金扣除。请核对类型、账户和日期后再确认。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let rule = matchingRule {
            let targetYM = b.effectiveMonth
            let candidates = candidateExistingTransactions(for: rule, month: targetYM)
            let ruleAccountsValid = state.document.validAccounts(rule.accountId, rule.toAccountId, rule.type)
            Section("核对操作") {
                Button {
                    if !candidates.isEmpty {
                        duplicateWarningPending = true
                    } else {
                        let nowDate = LedgerDate.date(from: state.today) ?? Date()
                        let before = state.revision
                        state.confirmRecurringRule(rule, forMonth: targetYM, now: nowDate)
                        if before != state.revision { dismiss() }
                    }
                } label: {
                    Label("确认发生并记账（\(state.cash(b.cents))）", systemImage: "checkmark.circle.fill")
                        .fontWeight(.semibold)
                        .foregroundStyle(ruleAccountsValid ? accent : .secondary)
                }
                .disabled(!ruleAccountsValid)
                .confirmationDialog("可能已记过这笔账单", isPresented: $duplicateWarningPending, titleVisibility: .visible) {
                    if let first = candidates.first {
                        Button("关联已有流水（\(first.date) · 避免重复记账）") {
                            let nowDate = LedgerDate.date(from: state.today) ?? Date()
                            let before = state.revision
                            state.confirmRecurringRule(rule, forMonth: targetYM, existingTx: first, now: nowDate)
                            if before != state.revision { dismiss() }
                        }
                        Button("查看明细核对") {
                            state.jumpToLedgerDate(first.date, accountId: first.accountId)
                            dismiss()
                        }
                    }
                    Button("确为两笔，仍新记一笔", role: .destructive) {
                        let nowDate = LedgerDate.date(from: state.today) ?? Date()
                        let before = state.revision
                        state.confirmRecurringRule(rule, forMonth: targetYM, now: nowDate)
                        if before != state.revision { dismiss() }
                    }
                    Button("返回", role: .cancel) {}
                } message: {
                    Text("在同账户发现 \(candidates.count) 笔同金额（\(state.cash(b.cents))）的当月已入账流水，请确认是否直接关联。")
                }

                if !ruleAccountsValid {
                    Text("关联账户已归档或无效，请先在「模板与周期账单」修改账户后再确认。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.expenseColor)
                }

                if !candidates.isEmpty {
                    Menu {
                        ForEach(candidates) { tx in
                            Button(candidateOptionLabel(tx, plannedDate: b.date)) {
                                let nowDate = LedgerDate.date(from: state.today) ?? Date()
                                let before = state.revision
                                state.confirmRecurringRule(rule, forMonth: targetYM, existingTx: tx, now: nowDate)
                                if before != state.revision { dismiss() }
                            }
                        }
                    } label: {
                        Label("关联已有流水（避免重复记账）", systemImage: "link")
                    }
                }

                Button("跳过本期", role: .destructive) {
                    let before = state.revision
                    state.skipRecurringRule(rule, forMonth: targetYM)
                    if before != state.revision { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func handledRecurringBody(done: (rule: RecurringRule, month: String, tx: Transaction?)) -> some View {
        let liveRule = state.document.recurringRules.first(where: { $0.id == done.rule.id }) ?? done.rule
        let liveTxId = liveRule.periodStates?[done.month]?.txId ?? done.tx?.id
        let liveTx = liveTxId.flatMap { id in state.document.transactions.first(where: { $0.id == id }) }
        let isSkipped = liveRule.periodStatus(for: done.month) == .skipped
        Section("本期处理记录") {
            LabeledContent("来源", value: "来自固定账单")
            LabeledContent("项目", value: liveRule.title)
            LabeledContent("月份", value: done.month)
            LabeledContent("金额", value: state.money(liveTx?.amount ?? liveRule.amount))
            LabeledContent("状态") {
                if isSkipped {
                    Label("已跳过", systemImage: "forward.circle.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Label("已确认", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.incomeColor)
                }
            }
        }
        Section("撤销与重开") {
            if let tx = liveTx {
                if !tx.id.hasPrefix("recurring-") {
                    Button("仅解除账单关联（保留原流水）") {
                        state.unlinkRecurringRule(ruleId: liveRule.id, forMonth: done.month, txId: tx.id)
                        dismiss()
                    }
                }
                Button("删除实记并恢复预留", role: .destructive) {
                    let before = state.revision
                    state.deleteTransaction(id: tx.id)
                    if before != state.revision { dismiss() }
                }
            } else {
                Button("重新打开本期为待核对") {
                    state.reopenRecurringRule(ruleId: liveRule.id, forMonth: done.month)
                    dismiss()
                }
            }
        }
    }
}

/// Native Sheet 3: 「流水影响详情」— shows account delta, living expense usage, and stats inclusion.
struct TransactionImpactSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let transaction: Transaction
    let onEdit: () -> Void

    private var accountName: String {
        state.document.account(by: transaction.accountId)?.name ?? "未知账户"
    }

    private var toAccountName: String? {
        transaction.toAccountId.flatMap { state.document.account(by: $0)?.name }
    }

    private var isFixedOrLoanRefund: Bool {
        LedgerCalculator.isFixedOrLoanOffset(transaction, in: state.document)
    }

    private var livingUsage: Double {
        guard LedgerCalculator.countsInStats(transaction, hidePing: state.document.settings.hidePing, asOf: state.today),
              transaction.type != .transfer,
              transaction.fixedRule == nil,
              transaction.paymentKey == nil,
              !isFixedOrLoanRefund else {
            return 0
        }
        if transaction.isExpenseOffset { return -transaction.amount }
        return transaction.type == .expense ? transaction.amount : 0
    }

    private var statsExplanation: String {
        if transaction.isPendingPlanned == true { return "计划中（尚未计入实际余额）" }
        if transaction.date > state.today { return "未来日期（尚未到达，不计入当前余额与统计）" }
        if !transaction.include { return "仅备忘（不计入余额与统计）" }
        if transaction.type == .transfer { return "内部转账（不计入收支）" }
        if transaction.balanceOnly == true { return "仅影响余额（不计入统计）" }
        if transaction.isExpenseOffset, let cat = transaction.offsetExpenseCategory {
            if isFixedOrLoanRefund {
                return "冲抵固定支出/还款「\(cat)」，回补余额但不增加日常生活费额度"
            }
            return "冲抵「\(cat)」支出（不虚增收入）"
        }
        if transaction.fixedRule != nil { return transaction.type == .income ? "固定收入" : "固定支出，不占日常生活费" }
        if transaction.paymentKey != nil { return "贷款还款（计入总支出，不占日常生活费）" }
        if state.document.settings.hidePing && transaction.isPing { return "平账（已从统计隐藏）" }
        return "计入自然月收支与预算"
    }

    var body: some View {
        let countsActual = LedgerCalculator.countsInActualBalance(transaction, asOf: state.today)
        let signedDelta: Double = {
            guard countsActual else { return 0 }
            switch transaction.type {
            case .income: return transaction.amount
            case .expense: return -transaction.amount
            case .transfer: return -transaction.amount
            }
        }()

        NavigationStack {
            List {
                Section("单笔影响明细") {
                    LabeledContent("分类 / 项目", value: transaction.type == .transfer ? "\(accountName) → \(toAccountName ?? "账户")" : transaction.category)
                    LabeledContent("日期", value: transaction.date)
                    if !state.hideAmounts && !transaction.note.isEmpty {
                        LabeledContent("备注", value: transaction.note)
                    }
                    LabeledContent("\(accountName)变动") {
                        Text(MoneyMath.format(signedDelta, signed: true, hidden: state.hideAmounts))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                            .foregroundStyle(signedDelta > 0 ? AppTheme.incomeColor : (signedDelta < 0 ? .primary : .secondary))
                    }
                    if let toName = toAccountName, transaction.type == .transfer, transaction.include {
                        let toDelta = countsActual ? transaction.amount : 0
                        LabeledContent("\(toName)变动") {
                            Text(MoneyMath.format(toDelta, signed: true, hidden: state.hideAmounts))
                                .monospacedDigit()
                                .fontWeight(.semibold)
                                .foregroundStyle(toDelta > 0 ? AppTheme.incomeColor : .secondary)
                        }
                    }
                    LabeledContent("生活费使用", value: MoneyMath.format(livingUsage, hidden: state.hideAmounts))
                        .monospacedDigit()
                    LabeledContent("统计口径") {
                        Text(statsExplanation)
                            .font(.caption)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("操作") {
                    if transaction.isPendingPlanned == true {
                        let confirmTitle: String = {
                            switch transaction.type {
                            case .income: return transaction.include ? "确认已到账并计入实际余额" : "转为计入并确认到账"
                            case .expense: return transaction.include ? "确认已扣款并计入实际余额" : "转为计入并确认扣款"
                            case .transfer: return transaction.include ? "确认已划转并计入实际余额" : "转为计入并确认划转"
                            }
                        }()
                        Button {
                            state.confirmPlannedTransaction(id: transaction.id, enableInclude: !transaction.include)
                            dismiss()
                        } label: {
                            Label(confirmTitle, systemImage: "checkmark.seal.fill")
                                .foregroundStyle(state.accentColor(for: colorScheme))
                        }
                    }
                    Button {
                        onEdit()
                        dismiss()
                    } label: {
                        Label("编辑这笔流水", systemImage: "pencil")
                    }
                    Button {
                        state.duplicateTransaction(transaction)
                        dismiss()
                    } label: {
                        Label("今天再记一笔", systemImage: "doc.on.doc")
                    }
                    Button(role: .destructive) {
                        state.deleteTransaction(id: transaction.id)
                        dismiss()
                    } label: {
                        Label("删除这笔记录", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(state.hideAmounts || transaction.note.isEmpty ? transaction.category : transaction.note)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
