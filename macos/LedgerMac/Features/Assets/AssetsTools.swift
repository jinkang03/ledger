import SwiftUI

func strictNonNegativeCents(_ raw: String, allowEmptyAsZero: Bool = true) -> Int64? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return allowEmptyAsZero ? 0 : nil }
    guard trimmed.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
          let val = Double(trimmed), val.isFinite, val <= 999_999_999.99 else { return nil }
    return MoneyMath.toCents(val)
}

struct LoanList: View {
    @Environment(AppState.self) var state
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var adding = false
    @State private var editingLoan: Loan?
    @State private var payoffLoan: Loan?
    @State private var undoPayoffTarget: Loan?
    @State private var removal: Loan?
    @State private var activeCheck: LoanCheckTarget?
    @State private var recentlySavedLoanId: String?

    private struct LoanCheckTarget: Identifiable {
        let loanId: String
        let installmentId: String
        var id: String { loanId + ":" + installmentId }
    }

    private func linkedTx(for installmentId: String) -> Transaction? {
        state.document.transactions.first {
            $0.paymentKey == installmentId && state.document.isEffectiveLoanPayment($0, asOf: state.today)
        }
    }

    var body: some View {
        let overlaps = ScheduleOverlapDetector.existingLoanRecurringOverlaps(in: state.document, asOf: state.today)
        let activeLoans = state.document.plan.loans.filter { loan in
            let debt = state.planResult?.loans.first(where: { $0.id == loan.id })
            return !(debt?.isSettled ?? false)
        }
        let settledLoans = state.document.plan.loans.filter { loan in
            let debt = state.planResult?.loans.first(where: { $0.id == loan.id })
            return debt?.isSettled ?? false
        }

        List {
            Section {
                Button("添加贷款或分期", systemImage: "plus.circle") { adding = true }
                    .adaptivePrimaryButtonStyle()
                    .controlSize(.small)
                let total = state.planResult?.loans.reduce(Int64(0)) { $0 + $1.remaining } ?? 0
                LabeledContent("剩余计划本金", value: state.cash(total))
                Text("按剩余本金、年利率和输入的固定月供估算，最后一期清偿剩余本金。建好后自动进入总览「账单日程」，无需再去固定账单重复添加。").font(.caption)
            }

            if let savedId = recentlySavedLoanId,
               let loan = state.document.plan.loans.first(where: { $0.id == savedId }),
               let debt = state.planResult?.loans.first(where: { $0.id == savedId }) {
                let firstUnpaid = debt.items.first(where: { !$0.paid })
                let scheduledBill = firstUnpaid.flatMap { inst in
                    state.planResult?.scheduled.first(where: { $0.id == inst.id && $0.kind == "loan" })
                }
                Section {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("已建「\(loan.name)」并加入账单日程", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.incomeColor)
                        if let inst = firstUnpaid {
                            if let sb = scheduledBill {
                                Text(sb.affectsReserve
                                     ? "本期（\(inst.date)）已计入发薪预留（\(state.cash(inst.cents))）。"
                                     : "本期（\(inst.date)）已进入账单日程，当前暂未扣预留（扣款卡未参与或不在本发薪周期）。")
                                    .font(.caption)
                            } else {
                                Text("首次还款日为 \(inst.date)，超出当前 62 天日程窗口，临近后会自动出现在账单日程。")
                                    .font(.caption)
                            }
                            Text("通知状态：" + ReminderCenter.nextReminderDescription(
                                for: inst.id,
                                dueDate: inst.date,
                                inScheduledWindow: scheduledBill != nil,
                                status: state.notificationStatus,
                                remindEnabled: state.document.plan.remind,
                                now: state.notificationNowProvider()
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    NavigationLink("查看通知与预留设置") { PlanSettings() }
                        .font(.caption.weight(.semibold))
                    Button("收起提示") { recentlySavedLoanId = nil }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !overlaps.isEmpty {
                Section {
                    ForEach(overlaps.indices, id: \.self) { idx in
                        let hit = overlaps[idx]
                        VStack(alignment: .leading, spacing: 4) {
                            Label("检测到与固定账单疑似重叠（请人工核对）", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.warningColor)
                            Text(state.hideAmounts
                                 ? "贷款计划与固定账单在 \(hit.date) 存在同账户同金额重叠，建议核对以免重复预留。"
                                 : "贷款「\(hit.loan.name)」与固定账单「\(hit.rule.title)」在 \(hit.date) 同账户同金额（\(state.cash(hit.cents))）重叠，建议暂停固定账单以免重复预留。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            ForEach(activeLoans) { loan in
                if let debt = state.planResult?.loans.first(where: { $0.id == loan.id }) {
                    Section(loan.name) {
                        LabeledContent("原始本金", value: state.cash(loan.principal))
                        LabeledContent("剩余本金", value: state.cash(debt.remaining))
                        LabeledContent("已付利息", value: state.cash(debt.paidInterest))
                        LabeledContent("剩余预计利息", value: state.cash(max(0, debt.interest - debt.paidInterest)))
                        LabeledContent("扣款账户", value: state.document.account(by: loan.account)?.name ?? "未指定")
                        LabeledContent("还款进度", value: "\(debt.done) / \(debt.items.count) 期")
                        ProgressView(value: Double(debt.done), total: Double(max(1, debt.items.count)))
                        if let last = debt.items.last { LabeledContent("计划结清日", value: last.date) }
                        if let next = debt.items.first(where: { !$0.paid }) {
                            let dups = LedgerCalculator.probableDuplicateLoanExpenses(for: loan, installment: next, in: state.document, today: state.today)
                            let isOverdue = next.date < state.today
                            let tint = !dups.isEmpty ? AppTheme.warningColor : (isOverdue ? AppTheme.expenseColor : state.accentColor(for: colorScheme))
                            Button {
                                activeCheck = LoanCheckTarget(loanId: loan.id, installmentId: next.id)
                            } label: {
                                Label(
                                    dups.isEmpty
                                        ? "核对 / 确认本期 " + state.cash(next.cents) + " · " + next.date
                                        : "核对本期（发现 \(dups.count) 笔可能已记支出）· " + next.date,
                                    systemImage: dups.isEmpty ? "checkmark.circle" : "link.circle.fill"
                                )
                            }
                            .macTintedButtonStyle(tint)
                            .controlSize(.small)
                        }
                        if loan.payoff != nil && !debt.isSettled {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("检测到未生效或已失效的结清标记（对应结清流水已停用或日期在未来）", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.warningColor)
                                Button("撤销异常结清记录") {
                                    undoPayoffTarget = loan
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 2)
                        }
                        let loanActionLayout = typeSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                            : AnyLayout(HStackLayout(spacing: 14))
                        loanActionLayout {
                            Button {
                                editingLoan = loan
                            } label: {
                                Label("编辑计划", systemImage: "pencil")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.borderless)
                            if typeSize < .xxLarge { Spacer() }
                            Button {
                                payoffLoan = loan
                            } label: {
                                Label("全额提前结清", systemImage: "checkmark.seal")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.borderless)
                        }
                        DisclosureGroup("还款明细（点期次可查关联或解除）") {
                            ForEach(debt.items) { item in
                                let tx = linkedTx(for: item.id)
                                Button {
                                    activeCheck = LoanCheckTarget(loanId: loan.id, installmentId: item.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        let lockTag = item.isLocked ? (item.isEstimated ? " · 已锁定(估算)" : " · 已锁定") : ""
                                        if let tx {
                                            Text(item.date + " · 已入账（实扣 " + tx.date + "，" + LedgerCalculator.dateDifferenceLabel(actualDate: tx.date, plannedDate: item.date) + "）" + lockTag)
                                                .foregroundStyle(.primary)
                                        } else {
                                            Text(item.date + (item.paid ? " · 已入账" : " · 待还") + lockTag)
                                                .foregroundStyle(.primary)
                                        }
                                        Text("本金 " + state.cash(item.principal) + "  利息 " + state.cash(item.interest))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Button("移除计划，保留历史扣款", role: .destructive) { removal = loan }
                            .macTintedButtonStyle(AppTheme.expenseColor)
                            .controlSize(.small)
                    }
                }
            }

            if !settledLoans.isEmpty {
                Section("已结清归档（后续预留与通知已停止）") {
                    ForEach(settledLoans) { loan in
                        if let debt = state.planResult?.loans.first(where: { $0.id == loan.id }) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(loan.name).font(.headline)
                                    Spacer()
                                    Label("已结清", systemImage: "checkmark.seal.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.incomeColor)
                                }
                                LabeledContent("剩余本金", value: state.cash(0)).font(.subheadline)
                                LabeledContent("累计已付利息", value: state.cash(debt.paidInterest)).font(.subheadline)
                                if let po = loan.payoff {
                                    LabeledContent("提前结清日", value: po.date).font(.caption)
                                    LabeledContent("结清总额", value: state.cash(po.totalCents)).font(.caption)
                                    LabeledContent("结清本金 / 当期利息", value: "\(state.cash(po.principalCents)) / \(state.cash(po.interestCents))").font(.caption)
                                    if po.feeCents != 0 {
                                        LabeledContent(po.feeCents > 0 ? "手续费" : "结清减免", value: state.cash(abs(po.feeCents))).font(.caption)
                                    }
                                    LabeledContent("结清方式", value: po.linkedExisting ? "关联已有支出（保留原流水）" : "新记结清支出").font(.caption)
                                }
                                DisclosureGroup("历史还款明细（\(debt.done) 期）") {
                                    ForEach(debt.items) { item in
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.date + (item.paid ? " · 已还" : " · 提前结清前") + (item.isLocked ? "（已锁定）" : ""))
                                                .font(.caption.weight(.medium))
                                            Text("本金 " + state.cash(item.principal) + "  利息 " + state.cash(item.interest))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .font(.caption)
                                HStack {
                                    if loan.payoff != nil {
                                        Button("撤销提前结清") {
                                            undoPayoffTarget = loan
                                        }
                                        .font(.caption.weight(.semibold))
                                        .buttonStyle(.borderless)
                                    }
                                    Spacer()
                                    Button("移除归档记录", role: .destructive) { removal = loan }
                                        .font(.caption)
                                        .buttonStyle(.borderless)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .navigationTitle("贷款与分期")
        .sheet(isPresented: $adding) { Group { 
            NewLoan { newId in
                recentlySavedLoanId = newId
            } }.macPanel()
        }
        .sheet(item: $editingLoan) { loan in Group { 
            EditLoanSheet(loan: loan) }.macPanel()
        }
        .sheet(item: $payoffLoan) { loan in Group { 
            EarlyPayoffSheet(loan: loan) }.macPanel()
        }
        .sheet(item: $activeCheck) { target in Group { 
            BillCheckSheet(bill: nil, confirmedRule: nil, loanTarget: (target.loanId, target.installmentId)) }.macPanel()
        }
        .confirmationDialog(
            "撤销提前结清",
            isPresented: Binding(get: { undoPayoffTarget != nil }, set: { if !$0 { undoPayoffTarget = nil } }),
            titleVisibility: .visible
        ) {
            if let loan = undoPayoffTarget {
                Button("撤销结清并保留实际流水") {
                    Task { _ = await state.undoLoanPayoff(loanId: loan.id, deleteTransaction: false) }
                    undoPayoffTarget = nil
                }
                Button("撤销结清并删除结清流水", role: .destructive) {
                    Task { _ = await state.undoLoanPayoff(loanId: loan.id, deleteTransaction: true) }
                    undoPayoffTarget = nil
                }
            }
            Button("取消", role: .cancel) { undoPayoffTarget = nil }
        } message: {
            Text("请选择撤销结清时如何处理对应的结清支出流水：保留原流水（仅解除绑定，账户余额不变）或将结清支出移入回收站（同步恢复账户余额）。贷款将恢复为待还并重新计算后续预留与通知。")
        }
        .alert("确定移除贷款计划？", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } })) {
            Button("移除", role: .destructive) {
                if let id = removal?.id { state.deleteLoan(id: id) }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

private struct EditLoanSheet: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    let loan: Loan

    @State private var name: String
    @State private var account: String
    @State private var principalText: String
    @State private var installmentText: String
    @State private var aprText: String
    @State private var term: Int
    @State private var day: Int
    @State private var startDate: Date
    @State private var adjustFutureParams = false
    @State private var effectiveIndex: Int = 0
    @State private var adjustRemainingPrincipal = false
    @State private var remainingPrincipalText = ""
    @State private var principalReason = ""
    @State private var errorMessage = ""
    @State private var saving = false
    @State private var revealedSensitive = false
    @State private var pendingOverlapLoan: Loan? = nil
    @State private var overlapMatches: [ScheduleOverlapMatch] = []

    init(loan: Loan) {
        self.loan = loan
        _name = State(initialValue: loan.name)
        _account = State(initialValue: loan.account)
        _principalText = State(initialValue: "")
        _installmentText = State(initialValue: "")
        _aprText = State(initialValue: "")
        _term = State(initialValue: loan.term)
        _day = State(initialValue: loan.day)
        _startDate = State(initialValue: LedgerDate.date(from: loan.start) ?? Date())
    }

    private var currentDebt: PlanResult.Debt? {
        state.planResult?.loans.first(where: { $0.id == loan.id })
    }

    private var hasPaidHistory: Bool { (currentDebt?.done ?? 0) > 0 }

    private var isPrivacyRedacted: Bool { state.hideAmounts && !revealedSensitive }

    private var pickerAccounts: [Account] {
        var list = state.document.activeAccounts
        if !account.isEmpty && !list.contains(where: { $0.id == account }),
           let archived = state.document.account(by: account) {
            list.append(archived)
        }
        return list
    }

    private var isSelectedAccountArchived: Bool {
        !state.document.activeAccounts.contains(where: { $0.id == account })
    }

    private var blockers: [String] {
        guard hasPaidHistory else { return [] }
        return state.loanEditBlockers(for: loan.id, effectiveIndex: effectiveIndex)
    }

    private func populateOriginalInputs() {
        principalText = showInput(loan.principal)
        installmentText = showInput(loan.installment)
        aprText = showInput(loan.apr)
        if let rem = state.remainingPrincipalBefore(effectiveIndex: effectiveIndex, for: loan.id) ?? currentDebt?.remaining {
            remainingPrincipalText = showInput(rem)
        }
    }

    private var parsedParams: (principal: Int64?, installment: Int64, apr: Int64, adjustedRemaining: Int64?)? {
        if hasPaidHistory && !adjustFutureParams {
            return (nil, loan.installment, loan.apr, nil)
        }
        guard let parsedInst = strictNonNegativeCents(installmentText, allowEmptyAsZero: false),
              let parsedApr = strictNonNegativeCents(aprText, allowEmptyAsZero: true) else {
            return nil
        }
        let parsedPrincipal: Int64?
        if hasPaidHistory {
            parsedPrincipal = nil
        } else {
            guard let p = strictNonNegativeCents(principalText, allowEmptyAsZero: false) else { return nil }
            parsedPrincipal = p
        }
        let parsedAdj: Int64?
        if hasPaidHistory && adjustFutureParams && adjustRemainingPrincipal {
            guard let rem = strictNonNegativeCents(remainingPrincipalText, allowEmptyAsZero: false) else { return nil }
            parsedAdj = rem
        } else {
            parsedAdj = nil
        }
        return (parsedPrincipal, parsedInst, parsedApr, parsedAdj)
    }

    private var candidateResult: Result<Loan, LedgerStoreError> {
        guard let params = parsedParams else {
            return .failure(.invalidDocument(isPrivacyRedacted
                                             ? "隐私模式已隐藏原金额，请点击上方「显示当前参数」或输入有效数字（最多两位小数）"
                                             : "请输入有效的非负数字（最多两位小数），不要包含非法字符"))
        }
        let targetTerm = (!hasPaidHistory || adjustFutureParams) ? term : loan.term
        let targetDay = (!hasPaidHistory || adjustFutureParams) ? day : loan.day
        return state.buildEditedLoan(
            loanId: loan.id,
            newName: name,
            newAccount: account,
            newPrincipal: params.principal,
            newStart: hasPaidHistory ? nil : LedgerDate.isoString(from: startDate),
            newApr: params.apr,
            newInstallment: params.installment,
            newTerm: targetTerm,
            newDay: targetDay,
            effectiveIndex: hasPaidHistory ? effectiveIndex : 0,
            adjustedRemainingPrincipal: params.adjustedRemaining,
            principalAdjustReason: principalReason
        )
    }

    private var previewAfterDebt: PlanResult.Debt? {
        guard case .success(let edited) = candidateResult else { return nil }
        var previewDoc = state.document
        if let idx = previewDoc.plan.loans.firstIndex(where: { $0.id == loan.id }) {
            previewDoc.plan.loans[idx] = edited
        }
        return (try? PlanEngine.run(previewDoc, today: state.today))?.loans.first(where: { $0.id == loan.id })
    }

    var body: some View {
        let debt = currentDebt
        NavigationStack {
            Form {
                if isPrivacyRedacted {
                    Section {
                        Button("隐私模式已隐藏原金额，点击显示当前参数") {
                            revealedSensitive = true
                            populateOriginalInputs()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                Section("基础信息") {
                    TextField("贷款名称", text: $name)
                    Picker(hasPaidHistory ? "未来扣款账户" : "扣款账户", selection: $account) {
                        ForEach(pickerAccounts) { a in
                            Text(a.isArchived ? "\(a.name)(已归档)" : a.name).tag(a.id)
                        }
                    }
                    if isSelectedAccountArchived {
                        Text("当前扣款账户已归档，请先切换为活跃账户后再保存。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    if hasPaidHistory {
                        Text("修改名称和未来扣款账户不会改变已还期次的历史账户与实记流水。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !hasPaidHistory {
                    Section("计划参数（当前无已还历史，可完整调整）") {
                        TextField("本金（元）", text: $principalText)
                        TextField("每期月供（元）", text: $installmentText)
                        LabeledContent("年利率 %") { TextField("0", text: $aprText).multilineTextAlignment(.trailing) }
                        Stepper("共 \(term) 期", value: $term, in: 1...600)
                        DatePicker("首个还款日", selection: $startDate, displayedComponents: .date)
                            .onChange(of: startDate) { _, d in day = LedgerDate.day(of: LedgerDate.isoString(from: d)) }
                    }
                } else {
                    Section("未来期参数变更（锁定已还历史）") {
                        Toggle("调整未来利率、月供或期数", isOn: $adjustFutureParams)
                        if adjustFutureParams {
                            if !blockers.isEmpty {
                                ForEach(blockers, id: \.self) { msg in
                                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.warningColor)
                                }
                                Text("存在以上未核对情况时，禁止覆盖历史；你仍可先保存名称与未来扣款账户变更。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                let minIdx = debt?.done ?? 0
                                let maxIdx = max(minIdx, (debt?.items.count ?? (minIdx + 1)) - 1)
                                Stepper("生效期：第 \(effectiveIndex + 1) 期起", value: $effectiveIndex, in: minIdx...maxIdx)
                                    .onChange(of: effectiveIndex) { _, newIdx in
                                        if !isPrivacyRedacted,
                                           let rem = state.remainingPrincipalBefore(effectiveIndex: newIdx, for: loan.id) {
                                            remainingPrincipalText = showInput(rem)
                                        }
                                    }
                                TextField("新每期月供（元）", text: $installmentText)
                                LabeledContent("新年利率 %") { TextField("0", text: $aprText).multilineTextAlignment(.trailing) }
                                Stepper("调整后总期数 \(term) 期（含已还 \(minIdx) 期）", value: $term, in: (effectiveIndex + 1)...600)
                                Stepper("未来每月 \(day) 日扣款", value: $day, in: 1...31)

                                Toggle("校准生效前剩余本金（选填）", isOn: $adjustRemainingPrincipal)
                                if adjustRemainingPrincipal {
                                    TextField("银行对账单剩余本金（元）", text: $remainingPrincipalText)
                                    TextField("差额原因（必填，如银行账单小数尾差）", text: $principalReason)
                                    Text("注意：此处仅用于校准估算尾差；实际提前还清请使用「全额提前结清」，不要把实际还款当成改数。")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.warningColor)
                                }
                            }
                        }
                    }
                }

                if let before = debt, let after = previewAfterDebt {
                    Section("修改前后对比预览") {
                        if hasPaidHistory, let firstAfter = after.items.first {
                            LabeledContent("第 1 期（已锁定）", value: "本 \(state.cash(firstAfter.principal)) · 息 \(state.cash(firstAfter.interest))")
                                .font(.caption)
                        }
                        if effectiveIndex < before.items.count && effectiveIndex < after.items.count {
                            let bEff = before.items[effectiveIndex]
                            let aEff = after.items[effectiveIndex]
                            LabeledContent("第 \(effectiveIndex + 1) 期估算利息", value: "\(state.cash(bEff.interest)) → \(state.cash(aEff.interest))")
                                .font(.caption)
                        }
                        LabeledContent("剩余预计利息", value: "\(state.cash(max(0, before.interest - before.paidInterest))) → \(state.cash(max(0, after.interest - after.paidInterest)))")
                            .font(.caption)
                        if let bEnd = before.items.last?.date, let aEnd = after.items.last?.date {
                            LabeledContent("预计结清日", value: "\(bEnd) → \(aEnd)")
                                .font(.caption)
                        }
                    }
                } else if case .failure(let err) = candidateResult {
                    Section {
                        Text(err.localizedDescription)
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage).font(.caption).foregroundStyle(AppTheme.expenseColor)
                    }
                }
            }
            .navigationTitle("编辑贷款计划")
            
            .onAppear {
                if let d = currentDebt {
                    effectiveIndex = d.done
                }
                if !state.hideAmounts {
                    populateOriginalInputs()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard case .success(let edited) = candidateResult else { return }
                        let hits = ScheduleOverlapDetector.overlapsForLoan(edited, in: state.document, asOf: state.today)
                        if !hits.isEmpty {
                            pendingOverlapLoan = edited
                            overlapMatches = hits
                        } else {
                            commitSave()
                        }
                    }
                    .disabled(saving || { if case .success = candidateResult { return false }; return true }())
                }
            }
            .alert("检测到疑似重复安排", isPresented: Binding(get: { pendingOverlapLoan != nil }, set: { if !$0 { pendingOverlapLoan = nil; overlapMatches = [] } })) {
                if overlapMatches.contains(where: { $0.source == .recurring }) {
                    Button("查看已有固定账单") {
                        pendingOverlapLoan = nil
                        overlapMatches = []
                        dismiss()
                        state.activeSheet = .templatesAndRecurring
                    }
                }
                Button("返回修改", role: .cancel) {
                    pendingOverlapLoan = nil
                    overlapMatches = []
                }
                Button("确为两笔，继续保存") {
                    pendingOverlapLoan = nil
                    overlapMatches = []
                    commitSave()
                }
            } message: {
                if let hit = overlapMatches.first {
                    Text(state.hideAmounts
                         ? "\(hit.source.rawValue)在 \(hit.overlapDate) 与调整后的贷款同账户同金额重叠。"
                         : "\(hit.source.rawValue)「\(hit.title)」在 \(hit.overlapDate)（\(state.cash(hit.cents))）与调整后的贷款重叠。")
                }
            }
        }
    }

    private func commitSave() {
        guard let params = parsedParams else { return }
        saving = true
        let targetTerm = (!hasPaidHistory || adjustFutureParams) ? term : loan.term
        let targetDay = (!hasPaidHistory || adjustFutureParams) ? day : loan.day
        Task {
            let ok = await state.updateLoanPlan(
                loanId: loan.id,
                newName: name,
                newAccount: account,
                newPrincipal: params.principal,
                newStart: hasPaidHistory ? nil : LedgerDate.isoString(from: startDate),
                newApr: params.apr,
                newInstallment: params.installment,
                newTerm: targetTerm,
                newDay: targetDay,
                effectiveIndex: hasPaidHistory ? effectiveIndex : 0,
                adjustedRemainingPrincipal: params.adjustedRemaining,
                principalAdjustReason: principalReason
            )
            saving = false
            if ok { dismiss() }
            else { errorMessage = state.toast?.text ?? "保存失败" }
        }
    }
}

private struct EarlyPayoffSheet: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    let loan: Loan

    @State private var payoffDate = Date()
    @State private var accountId: String
    @State private var principalText = ""
    @State private var interestText = "0"
    @State private var feeText = "0"
    @State private var isFeeWaiver = false
    @State private var note = ""
    @State private var linkExisting = false
    @State private var selectedTxId = ""
    @State private var saving = false
    @State private var revealedSensitive = false
    @State private var duplicateAlert = false

    init(loan: Loan) {
        self.loan = loan
        _accountId = State(initialValue: loan.account)
    }

    private var currentDebt: PlanResult.Debt? {
        state.planResult?.loans.first(where: { $0.id == loan.id })
    }

    private var isPrivacyRedacted: Bool { state.hideAmounts && !revealedSensitive }

    private var pickerAccounts: [Account] {
        var list = state.document.activeAccounts
        if !accountId.isEmpty && !list.contains(where: { $0.id == accountId }),
           let archived = state.document.account(by: accountId) {
            list.append(archived)
        }
        return list
    }

    private var isSelectedAccountArchived: Bool {
        !state.document.activeAccounts.contains(where: { $0.id == accountId })
    }

    private var parsedPrincipalCents: Int64? { strictNonNegativeCents(principalText, allowEmptyAsZero: false) }
    private var parsedInterestCents: Int64? { strictNonNegativeCents(interestText, allowEmptyAsZero: true) }
    private var parsedFeeMagnitudeCents: Int64? { strictNonNegativeCents(feeText, allowEmptyAsZero: true) }

    private var numericInputsValid: Bool {
        parsedPrincipalCents != nil && parsedInterestCents != nil && parsedFeeMagnitudeCents != nil
    }

    private var principalCents: Int64 { parsedPrincipalCents ?? 0 }
    private var interestCents: Int64 { parsedInterestCents ?? 0 }
    private var feeCents: Int64 {
        let raw = parsedFeeMagnitudeCents ?? 0
        return isFeeWaiver ? -raw : raw
    }
    private var totalCents: Int64 { principalCents + interestCents + feeCents }
    private var payoffISO: String { LedgerDate.isoString(from: payoffDate) }
    private var isFutureDate: Bool { payoffISO > state.today }

    private var eligibleExistingTxs: [Transaction] {
        guard numericInputsValid, totalCents > 0 else { return [] }
        var scopedLoan = loan
        scopedLoan.account = accountId
        return state.document.transactions.filter { tx in
            LedgerCalculator.loanLinkRejection(
                for: tx,
                loan: scopedLoan,
                installmentCents: totalCents,
                in: state.document,
                today: state.today
            ) == nil
        }.sorted { $0.date > $1.date }
    }

    private var canSubmit: Bool {
        guard !saving, !isFutureDate, numericInputsValid, totalCents > 0, totalCents <= 999_999_999_999, !isSelectedAccountArchived else { return false }
        if linkExisting {
            return eligibleExistingTxs.contains(where: { $0.id == selectedTxId })
        }
        return true
    }

    var body: some View {
        let debt = currentDebt
        let candidates = eligibleExistingTxs
        NavigationStack {
            Form {
                if isPrivacyRedacted, let d = debt {
                    Section {
                        Button("隐私模式已隐藏原金额，点击填入原计划剩余本金") {
                            revealedSensitive = true
                            principalText = showInput(d.remaining)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                Section("实际结清信息") {
                    DatePicker("实际结清日期", selection: $payoffDate, displayedComponents: .date)
                    if isFutureDate {
                        Text("未来计划日期（晚于今日 \(state.today)）不能立即标记为已结清。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    Picker("实际扣款账户", selection: $accountId) {
                        ForEach(pickerAccounts) { a in
                            Text(a.isArchived ? "\(a.name)(已归档)" : a.name).tag(a.id)
                        }
                    }
                    if isSelectedAccountArchived {
                        Text("当前扣款账户已归档，请先切换为活跃账户后再结清。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    LabeledContent("结清剩余本金（元）") {
                        TextField("0", text: $principalText).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("当期实际利息（元）") {
                        TextField("0", text: $interestText).multilineTextAlignment(.trailing)
                    }
                    Toggle("以下金额为费用减免（扣减总额）", isOn: $isFeeWaiver)
                    LabeledContent(isFeeWaiver ? "减免金额（元）" : "手续费 / 违约金（元）") {
                        TextField("0", text: $feeText).multilineTextAlignment(.trailing)
                    }
                    if !numericInputsValid && (!principalText.isEmpty || parsedInterestCents == nil || parsedFeeMagnitudeCents == nil) {
                        Text("请输入有效的非负数字（最多两位小数），不要输入负号或非法字符。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                    LabeledContent("实际结清总额") {
                        Text(state.cash(totalCents))
                            .font(.headline.monospacedDigit())
                    }
                    TextField("备注（选填）", text: $note)
                }

                if let d = debt {
                    let estRemainingInterest = max(0, d.interest - d.paidInterest)
                    let savedInterest = estRemainingInterest - interestCents
                    Section("与原计划估算对比") {
                        LabeledContent("原计划剩余本金", value: state.cash(d.remaining))
                        LabeledContent("本金差额", value: state.cash(principalCents - d.remaining))
                        LabeledContent("原计划剩余预计总利息", value: state.cash(estRemainingInterest))
                        LabeledContent("本次实际当期利息", value: state.cash(interestCents))
                        LabeledContent("预计节省未来利息", value: state.cash(max(0, savedInterest)))
                        Text("提前结清后仅计入实际已付利息（已还期利息 + 本次当期利息），不会把未来未发生的利息计为已付；手续费单独记录。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("入账方式") {
                    Picker("入账方式", selection: $linkExisting) {
                        Text("新记一笔结清支出").tag(false)
                        Text("关联已记的一笔支出").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    if linkExisting {
                        if candidates.isEmpty {
                            Text("当前在所选账户中未找到金额为 \(state.cash(totalCents))、已入账且未绑定的普通支出。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("选择已有支出", selection: $selectedTxId) {
                                Text("请选择").tag("")
                                ForEach(candidates) { tx in
                                    Text("\(tx.date) · \(tx.category) · \(state.money(tx.amount))\(state.hideAmounts || tx.note.isEmpty ? "" : " " + tx.note)")
                                        .tag(tx.id)
                                }
                            }
                            Text("关联已有支出会保留原流水 ID、日期、备注与凭证，不会重复扣减账户余额。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if !candidates.isEmpty {
                        Text("提示：在所选账户发现 \(candidates.count) 笔同额（\(state.cash(totalCents))）已记支出；如已手动记过，请切换为「关联已记的一笔支出」避免重复扣款。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.warningColor)
                    }
                }
            }
            .navigationTitle("全额提前结清 · \(loan.name)")
            
            .onAppear {
                if let todayDate = LedgerDate.date(from: state.today) { payoffDate = todayDate }
                if !state.hideAmounts, let d = currentDebt {
                    principalText = showInput(d.remaining)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认结清") {
                        if !linkExisting && !candidates.isEmpty {
                            duplicateAlert = true
                        } else {
                            executePayoff(linkedTx: linkExisting ? candidates.first(where: { $0.id == selectedTxId }) : nil)
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
            .confirmationDialog("检测到同额已记支出", isPresented: $duplicateAlert, titleVisibility: .visible) {
                if let first = candidates.first {
                    Button("直接关联已有支出（\(first.date) · 不重复扣款）") {
                        executePayoff(linkedTx: first)
                    }
                }
                Button("确为新支出，继续新记并结清", role: .destructive) {
                    executePayoff(linkedTx: nil)
                }
                Button("返回", role: .cancel) {}
            } message: {
                Text("在当前账户中发现金额同为 \(state.cash(totalCents)) 的普通支出。直接新记会导致账户余额重复扣减。")
            }
        }
    }

    private func executePayoff(linkedTx: Transaction?) {
        saving = true
        Task {
            let ok = await state.settleLoanEarly(
                loanId: loan.id,
                date: linkedTx?.date ?? payoffISO,
                accountId: accountId,
                principalCents: principalCents,
                interestCents: interestCents,
                feeCents: feeCents,
                totalCents: totalCents,
                note: note,
                existingTx: linkedTx
            )
            saving = false
            if ok { dismiss() }
        }
    }
}

private struct NewLoan: View {
    @Environment(AppState.self) var state
    @Environment(\.dismiss) var dismiss
    var onSaved: ((String) -> Void)? = nil
    @State private var name=""
    @State private var amount=""
    @State private var instalment=""
    @State private var rate="0"
    @State private var term=36
    @State private var first=Date()
    @State private var account=""
    @State private var pendingCandidate: Loan?
    @State private var overlapMatches: [ScheduleOverlapMatch] = []
    private var valid: Bool {
        guard let apr=Double(rate), (0...100).contains(apr), !name.isEmpty, !account.isEmpty, centsInput(amount)>0 else { return false }
        return Double(centsInput(instalment)) > Double(centsInput(amount))*apr/1200
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("从第一笔未还的月供开始") {
                    TextField("名称，例如车贷",text:$name)
                    TextField("剩余本金（元）",text:$amount)
                    TextField("每期月供（元）",text:$instalment)
                    LabeledContent("年利率 %") { TextField("0",text:$rate).multilineTextAlignment(.trailing) }
                    Stepper("剩余 \(term) 期",value:$term,in:1...600)
                    DatePicker("首个还款日",selection:$first,displayedComponents:.date)
                    Picker("扣款账户",selection:$account) {
                        Text("请选择").tag("")
                        ForEach(state.document.activeAccounts) { a in Text(a.name).tag(a.id) }
                    }
                    Text("按月利率和还款前余额估算利息，月供应超过首月利息，最后一期清偿剩余本金。保存后自动加入总览「账单日程」，无需重复添加固定账单。").font(.caption)
                }
            }.navigationTitle("新建还款计划")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let date=LedgerDate.isoString(from:first)
                        let loan=Loan(name:name.trimmingCharacters(in: .whitespacesAndNewlines),principal:centsInput(amount),installment:centsInput(instalment),
                                      apr:centsInput(rate),term:term,start:date,day:LedgerDate.day(of:date),account:account)
                        let hits = ScheduleOverlapDetector.overlapsForLoan(loan, in: state.document, asOf: state.today)
                        if !hits.isEmpty {
                            pendingCandidate = loan
                            overlapMatches = hits
                        } else {
                            state.upsertLoan(loan)
                            onSaved?(loan.id)
                            dismiss()
                        }
                    }.disabled(!valid)
                }
            }
            .alert("检测到疑似重复安排", isPresented: Binding(get: { pendingCandidate != nil }, set: { if !$0 { pendingCandidate = nil; overlapMatches = [] } })) {
                if overlapMatches.first?.source == .recurring {
                    Button("查看已有固定账单") {
                        pendingCandidate = nil
                        overlapMatches = []
                        dismiss()
                        state.activeSheet = .templatesAndRecurring
                    }
                }
                Button("返回修改", role: .cancel) {
                    pendingCandidate = nil
                    overlapMatches = []
                }
                Button("确为两笔，继续保存") {
                    if let loan = pendingCandidate {
                        state.upsertLoan(loan)
                        onSaved?(loan.id)
                        pendingCandidate = nil
                        overlapMatches = []
                        dismiss()
                    }
                }
            } message: {
                if let hit = overlapMatches.first {
                    let accName = state.document.account(by: hit.accountId)?.name ?? "同一账户"
                    let info = state.hideAmounts
                        ? "\(hit.source.rawValue)在 \(hit.overlapDate) 与本贷款存在同账户同金额重叠。"
                        : "\(hit.source.rawValue)「\(hit.title)」在 \(hit.overlapDate)（账户：\(accName)，金额：\(state.cash(hit.cents))）与本贷款重叠。"
                    Text("\(info)贷款保存后会自动进入账单日程；同时保留两笔会产生两份预留与提醒。")
                }
            }
        }
    }
}

struct ReconcileAccounts: View {
    @Environment(AppState.self) var state
    @State private var id=""
    @State private var bank=""
    @State private var confirm=false
    private var amount:Double? {
        guard let value=Double(bank.replacingOccurrences(of:",",with:"")),value.isFinite,abs(value)<1_000_000_000 else {return nil}
        return MoneyMath.round2(value)
    }
    private var difference:Double {
        MoneyMath.round2((amount ?? 0)-LedgerCalculator.accountBalance(for:id,in:state.document,asOf:state.today))
    }
    var body: some View {
        Form {
            Section("余额核对") {
                Picker("选择账户",selection:$id) {
                    Text("请选择").tag("")
                    ForEach(state.document.activeAccounts) { a in Text(a.name).tag(a.id) }
                }
                if !id.isEmpty {
                    LabeledContent("账本余额",value:state.money(LedgerCalculator.accountBalance(for:id,in:state.document,asOf:state.today)))
                    TextField("实际余额，欠款填负数",text:$bank)
                    if amount != nil {
                        LabeledContent("差额",value:state.money(difference))
                        if difference != 0 {
                            Button("确认补一笔平账") { confirm=true }
                                .adaptivePrimaryButtonStyle()
                                .controlSize(.small)
                        } else { Label("余额一致",systemImage:"checkmark.circle").foregroundStyle(AppTheme.incomeColor) }
                    }
                }
            }
            if !id.isEmpty {
                let rows = LedgerCalculator.sortNewestFirst(state.document.transactions.filter { $0.accountId==id || $0.toAccountId==id })
                let groups = Dictionary(grouping:rows) { t in t.date+t.category+t.note+t.type.rawValue+String(t.amount) }
                Section("疑似重复 · 仅供核对") {
                    ForEach(groups.values.filter { $0.count>1 }.flatMap { $0 }.sorted { $0.date>$1.date }.prefix(25)) { tx in line(tx) }
                }
                Section("最近流水 · 点击更正") { ForEach(rows.prefix(30)) { tx in line(tx) } }
            }
        }.navigationTitle("账户对账")
        .confirmationDialog("平账仅调整账户余额，收支统计和预算保持不变",isPresented:$confirm,titleVisibility:.visible) {
            Button("调整 " + state.money(difference)) {
                var t=Transaction(date:state.today,type:difference>0 ? .income : .expense,category:"平账",accountId:id,amount:abs(difference),note:"手工核对")
                t.balanceOnly=true
                state.upsertTransaction(t)
                bank=""
            }
        }.onChange(of:id) { _,_ in bank="" }
    }
    private func line(_ t:Transaction)->some View {
        Button { state.activeSheet = .quickEntry(editing:t,initialType:nil) } label: {
            LabeledContent(t.date+" "+t.category, value:state.money(t.amount))
                .padding(.vertical, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .macHoverHighlight(cornerRadius: 6)
    }
}
