import SwiftUI

public struct MacLedgerView: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isSearchFocused: Bool
    @State private var isBatchMode = false
    @State private var selectedIds: Set<String> = []
    @State private var reimburseMode: ReimburseRefundActionMode?
    @State private var advanced = false
    @State private var calendar = false
    @State private var showBatchDeleteAlert = false

    private var accent: Color { appState.accentColor(for: colorScheme) }
    private var onAccent: Color { appState.onAccentForeground(for: colorScheme) }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let result = state.desktopLedger
        let pendingReimb = state.desktopSettlement.pending
        let credits = state.desktopSettlement.credits

        VStack(spacing: 0) {
            MacCard(padding:14) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("搜索类别、备注、账户、金额 (⌘F)", text: $state.ledgerFilter.query)
                            .textFieldStyle(.plain)
                            .focusEffectDisabled()
                            .focused($isSearchFocused)
                        if !state.ledgerFilter.query.isEmpty {
                            Button { state.ledgerFilter.query = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSearchFocused ? accent.opacity(0.65) : Color.primary.opacity(0.10),
                                lineWidth: isSearchFocused ? 1.25 : 0.75
                            )
                    )

                    Button { calendar = true } label: {
                        Image(systemName: "calendar")
                    }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.small)
                    .help("记账日历")

                    Button { advanced = true } label: {
                        Label(state.ledgerFilter.activeCount == 0 ? "筛选" : "筛选 · \(state.ledgerFilter.activeCount)", systemImage: "slider.horizontal.3")
                    }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.small)
                    .help("按日期、分类和金额筛选")

                    Picker("账户", selection: Binding(
                        get: { state.ledgerFilter.accountId ?? "" },
                        set: { state.ledgerFilter.accountId = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("全部账户").tag("")
                        ForEach(state.document.accounts) { acc in
                            Text(acc.name).tag(acc.id)
                        }
                    }
                    .labelsHidden().help("筛选账户")
                    .frame(width: 124)

                    Picker("排序", selection: $state.ledgerFilter.sortOrder) {
                        ForEach(LedgerSortOrder.allCases) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                    .labelsHidden().help("流水排序")
                    .frame(width: 118)

                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            if isBatchMode {
                                exitBatchMode()
                            } else {
                                isBatchMode = true
                            }
                        }
                    } label: {
                        Label(isBatchMode ? "完成" : "批量管理", systemImage: isBatchMode ? "checkmark" : "checklist")
                    }
                    .adaptiveSecondaryButtonStyle()
                    .controlSize(.small)
                }

                HStack {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(LedgerTypeFilter.allCases) { kind in
                                let selected = state.ledgerFilter.type == kind
                                let pillColor = kind == .reimbursePending ? AppTheme.warningColor : accent
                                let pillFg: Color = selected
                                    ? (kind == .reimbursePending ? AppTheme.onSemanticFillForeground(for: colorScheme) : onAccent)
                                    : .primary
                                Button {
                                    state.ledgerFilter.selectType(kind)
                                } label: {
                                    Text(kind.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(pillFg)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(selected ? pillColor : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Spacer()

                    // Live Filtered Totals Strip
                    HStack(spacing: 14) {
                        Text("\(result.count) 笔").foregroundStyle(.secondary)
                        Text("收 \(MoneyMath.format(result.totalIncome, hidden: state.hideAmounts))").foregroundStyle(AppTheme.incomeColor)
                        Text("支 \(MoneyMath.format(result.totalExpense, hidden: state.hideAmounts))").foregroundStyle(AppTheme.expenseColor)
                        if result.totalTransfer > 0 {
                            Text("转 \(MoneyMath.format(result.totalTransfer, hidden: state.hideAmounts))").foregroundStyle(AppTheme.transferColor)
                        }
                        Text("净 \(MoneyMath.format(result.net, signed: true, hidden: state.hideAmounts))")
                            .foregroundStyle(result.net >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor)
                    }
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                }

                if state.ledgerFilter.activeCount > 0 { FilterSummary { advanced=true } }
                if pendingReimb.count > 0 && (state.ledgerFilter.type == .all || state.ledgerFilter.type == .reimbursePending) {
                    pendingReimburseBanner(count: pendingReimb.count, total: pendingReimb.total)
                }

                if isBatchMode {
                    batchActionBar(visibleRows: result.transactions)
                }
            }
            }
            .frame(maxWidth: 1240)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)

            Divider()

            if result.transactions.isEmpty {
                ContentUnavailableView {
                    Label("没有符合条件的流水", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text("按 ⌘N 记一笔新流水，或调整上方年份、月份与筛选条件。")
                } actions: {
                    Button("重置筛选") {
                        state.ledgerFilter = LedgerFilter(year:state.selectedYear,month:state.selectedMonth)
                    }
                    .adaptiveSecondaryButtonStyle()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 16) {
                        if state.ledgerFilter.sortOrder.isGroupedByDay {
                            ForEach(result.groups) { group in
                                MacCard(padding: 14) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(LedgerDate.niceDayTitle(group.date,now:LedgerDate.date(from:state.today) ?? Date()))
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            HStack(spacing: 12) {
                                                if group.dayIncome > 0 {
                                                    Text("收 \(MoneyMath.format(group.dayIncome, hidden: state.hideAmounts))").foregroundStyle(AppTheme.incomeColor)
                                                }
                                                if group.dayExpense > 0 {
                                                    Text("支 \(MoneyMath.format(group.dayExpense, hidden: state.hideAmounts))").foregroundStyle(AppTheme.expenseColor)
                                                }
                                            }
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.bottom, 4)

                                        ForEach(group.items) { tx in
                                            ledgerRowItem(tx: tx, display: credits.display(tx), showDateBadge: false)
                                            if tx.id != group.items.last?.id {
                                                Divider().padding(.leading, isBatchMode ? 80 : 54)
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            MacCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Label("按\(state.ledgerFilter.sortOrder.rawValue)排列", systemImage: state.ledgerFilter.sortOrder.systemImage)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("共 \(result.count) 笔")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.bottom, 4)

                                    ForEach(result.transactions) { tx in
                                        ledgerRowItem(tx: tx, display: credits.display(tx), showDateBadge: true)
                                        if tx.id != result.transactions.last?.id {
                                            Divider().padding(.leading, isBatchMode ? 80 : 54)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 1240)
                    .padding(24)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onChange(of: appState.focusSearchTrigger) { _, _ in
            isSearchFocused = true
        }
        .sheet(isPresented:$advanced) { AdvancedFilter().macPanel() }
        .sheet(isPresented:$calendar,onDismiss:{
            if appState.calendarDate != nil && appState.isUnlocked { appState.activeSheet = .quickEntry(editing:nil,initialType:nil) }
        }) { LedgerCalendar().macPanel() }
        .onChange(of:result.transactions.map(\.id)) { _, visible in selectedIds.formIntersection(visible) }
        .sheet(item: $reimburseMode) { mode in
            ReimburseRefundSheet(mode: mode).macPanel()
        }
        .alert("确定批量删除所选的 \(selectedIds.count) 笔流水？", isPresented: $showBatchDeleteAlert) {
            Button("取消", role: .cancel) {}
            Button("确认删除", role: .destructive) {
                appState.batchDeleteTransactions(ids: selectedIds)
                exitBatchMode()
            }
        } message: {
            Text("删除后可在窗口底部提示条点击「撤销」立即恢复。")
        }
    }

    @ViewBuilder
    private func ledgerRowItem(tx: Transaction, display: Transaction, showDateBadge: Bool) -> some View {
        let acc = appState.document.account(by: tx.accountId)
        let toAcc = tx.toAccountId.flatMap { appState.document.account(by: $0) }
        let isPicked = selectedIds.contains(tx.id)

        Button {
            if isBatchMode {
                if isPicked { selectedIds.remove(tx.id) }
                else { selectedIds.insert(tx.id) }
            } else {
                appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
            }
        } label: {
            HStack(spacing: 8) {
                if isBatchMode {
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isPicked ? accent : Color.secondary.opacity(0.45))
                        .padding(.leading, 6)
                }
                MacTransactionRowView(
                    transaction: display,
                    accountName: acc?.name ?? "未知账户",
                    toAccountName: toAcc?.name,
                    accountTint: acc?.tint ?? "#8e8e93",
                    hideAmounts: appState.hideAmounts,
                    customStyles: appState.document.categoryStyles,
                    showDateBadge: showDateBadge
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isBatchMode && isPicked ? accent.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
            } label: {
                Label("编辑流水", systemImage: "pencil")
            }
            if tx.isReimbursePending {
                Button {
                    reimburseMode = .reimburse(tx)
                } label: {
                    Label("一键报销入账…", systemImage: "checkmark.seal.fill")
                }
            }
            if tx.type == .expense {
                Button {
                    reimburseMode = .refund(tx)
                } label: {
                    Label("记一笔关联退款…", systemImage: "arrow.uturn.backward.circle")
                }
                Button {
                    appState.togglePendingReimburse(id: tx.id)
                } label: {
                    Label(tx.isReimbursePending ? "取消待报销标记" : "标记为待报销", systemImage: "clock.badge.exclamationmark")
                }
            }
            Button {
                appState.toggleTransactionInclude(id: tx.id)
            } label: {
                Label(tx.include ? "设为不计入汇总" : "设为计入汇总", systemImage: tx.include ? "eye.slash" : "checkmark.circle")
            }
            Button {
                appState.duplicateTransaction(tx)
            } label: {
                Label("今天再记一笔", systemImage: "doc.on.doc")
            }
            Divider()
            Button(role: .destructive) {
                appState.deleteTransaction(id: tx.id)
            } label: {
                Label("删除流水", systemImage: "trash")
            }
        }
    }

    private func pendingReimburseBanner(count: Int, total: Double) -> some View {
        let viewingReimburse = appState.ledgerFilter.type == .reimbursePending
        return HStack(spacing: 10) {
            Image(systemName: "clock.badge.exclamationmark.fill")
                .foregroundStyle(AppTheme.warningColor)
            Text("全账本待报销：\(count) 笔 · 共 \(MoneyMath.format(total, hidden: appState.hideAmounts))")
                .font(.caption.weight(.bold))
                .monospacedDigit()
            Text(viewingReimburse ? "（右键任意记录可一键「报销入账」并冲抵原消费）" : "（不限月份，防遗漏往月垫付）")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if viewingReimburse {
                Button(appState.ledgerFilter.ignorePeriod ? "当前：全账本（切回仅当期）" : "当前：仅当期（看全账本）") {
                    appState.ledgerFilter.ignorePeriod.toggle()
                }
                .adaptiveSecondaryButtonStyle()
                .controlSize(.small)
            } else {
                Button("集中处理") {
                    appState.ledgerFilter = LedgerFilter(year:appState.selectedYear,month:appState.selectedMonth,type:.reimbursePending,ignorePeriod:true)
                }
                .adaptivePrimaryButtonStyle()
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(AppTheme.warningColor.opacity(colorScheme == .dark ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.warningColor.opacity(0.28), lineWidth: 0.75)
        )
    }

    private func batchActionBar(visibleRows: [Transaction]) -> some View {
        let visibleIds = Set(visibleRows.map(\.id))
        let allSelected = !visibleIds.isEmpty && visibleIds.isSubset(of: selectedIds)
        let pickedCents = visibleRows.filter { selectedIds.contains($0.id) }.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        let pickedTotal = MoneyMath.fromCents(pickedCents)
        let disabled = selectedIds.isEmpty

        return HStack(spacing: 10) {
            Button(allSelected ? "取消全选" : "全选 (\(visibleRows.count))") {
                if allSelected { selectedIds.removeAll() }
                else { selectedIds = visibleIds }
            }
            .adaptiveSecondaryButtonStyle()
            .controlSize(.small)

            Text("已选 \(selectedIds.count) 笔 · \(MoneyMath.format(pickedTotal, hidden: appState.hideAmounts))")
                .font(.caption.weight(.bold))
                .monospacedDigit()

            Spacer()

            Menu("改分类") {
                Section("改为支出分类") {
                    ForEach(appState.document.expenseCategories) { cat in
                        Button(cat.name) {
                            appState.batchUpdateCategory(ids: selectedIds, category: cat.name, forType: .expense)
                            exitBatchMode()
                        }
                    }
                }
                Section("改为收入分类") {
                    ForEach(appState.document.incomeCategories, id: \.self) { name in
                        Button(name) {
                            appState.batchUpdateCategory(ids: selectedIds, category: name, forType: .income)
                            exitBatchMode()
                        }
                    }
                }
            }
            .controlSize(.small)
            .disabled(disabled)

            Menu("改账户") {
                ForEach(appState.document.activeAccounts) { acc in
                    Button(acc.name) {
                        appState.batchUpdateAccount(ids: selectedIds, accountId: acc.id)
                        exitBatchMode()
                    }
                }
            }
            .controlSize(.small)
            .disabled(disabled)

            Menu("汇总状态") {
                Button("设为计入汇总") {
                    appState.batchUpdateInclude(ids: selectedIds, include: true)
                    exitBatchMode()
                }
                Button("设为不计入汇总") {
                    appState.batchUpdateInclude(ids: selectedIds, include: false)
                    exitBatchMode()
                }
            }
            .controlSize(.small)
            .disabled(disabled)

            Menu("报销标记") {
                Button("标为待报销") {
                    appState.batchSetReimburseStatus(ids: selectedIds, status: .pending)
                    exitBatchMode()
                }
                Button("取消报销标记") {
                    appState.batchSetReimburseStatus(ids: selectedIds, status: nil)
                    exitBatchMode()
                }
            }
            .controlSize(.small)
            .disabled(disabled)

            Button(role: .destructive) {
                showBatchDeleteAlert = true
            } label: {
                Label("删除", systemImage: "trash")
            }
            .macTintedButtonStyle(AppTheme.expenseColor)
            .controlSize(.small)
            .disabled(disabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(0.24), lineWidth: 0.75)
        )
    }

    private func exitBatchMode() {
        selectedIds.removeAll()
        isBatchMode = false
    }
}
