import SwiftUI

public struct LedgerListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var selectedIds: Set<String> = []
    @State private var reimburseActionMode: ReimburseRefundActionMode?
    @State private var showCalendar=false
    @State private var advanced=false
    @State private var showBatchDeleteAlert = false
    @State private var pendingMemoConfirmTx: Transaction? = nil

    private var accent: Color { appState.accentColor(for: colorScheme) }

    @State private var arrival: Transaction?
    private func confirmPlan(_ tx: Transaction, enableInclude: Bool = false) {
        appState.confirmPlannedTransaction(id: tx.id, enableInclude: enableInclude)
        arrival = appState.recordedIncome(id: tx.id)
    }

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let years = Array(Set(state.cachedSummary.years + [state.selectedYear])).sorted(by: >)
        let result = state.cachedLedger
        let settlement = state.cachedSettlement
        let credits = settlement.credits
        let pendingReimb = settlement.pending

        NavigationStack {
            ZStack {
                AmbientBackground()

                VStack(spacing: 0) {
                    let inlineControls = size >= .xxLarge || heightClass == .compact
                    if !inlineControls {
                        controls(result, years: years, pendingCount: pendingReimb.count, total: pendingReimb.total, credits: credits)
                            .padding(.horizontal, 16)
                            .padding(.top, 6)
                    }
                    List {
                        if inlineControls {
                            controls(result, years: years, pendingCount: pendingReimb.count, total: pendingReimb.total, credits: credits)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets())
                                .buttonStyle(.plain)
                        }
                        if result.transactions.isEmpty {
                            Section {
                                ContentUnavailableView {
                                    Label("没有符合条件的流水", systemImage: "doc.text.magnifyingglass")
                                } description: {
                                    Text(hasActiveSubFilters ? "试试修改条件，或清除筛选查看本期全部流水。" : "记一笔流水，或切换上方的月份。")
                                } actions: {
                                    if hasActiveSubFilters {
                                        Button("清除筛选") {
                                            state.ledgerFilter = LedgerFilter(year:state.selectedYear,month:state.selectedMonth)
                                        }.buttonStyle(.glass)
                                    }
                                }
                                .listRowBackground(rowFill)
                            }
                        } else if state.ledgerFilter.sortOrder.isGroupedByDay {
                            ForEach(result.groups) { group in
                                Section {
                                    dayHeading(group)
                                        .listRowBackground(rowFill)
                                    ForEach(group.items) { tx in
                                        transactionRow(tx: tx, credits: credits, showDateBadge: false)
                                            .listRowBackground(rowFill)
                                    }
                                }
                            }
                        } else {
                            Section {
                                Label("按\(state.ledgerFilter.sortOrder.rawValue)排列", systemImage: state.ledgerFilter.sortOrder.systemImage)
                                    .font(.caption.weight(.semibold))
                                    .listRowBackground(rowFill)
                                ForEach(result.transactions) { tx in
                                    transactionRow(tx: tx, credits: credits, showDateBadge: true)
                                        .listRowBackground(rowFill)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(14)
                    .contentMargins(.top, 12, for: .scrollContent)
                    .contentMargins(.bottom, state.isLedgerSelecting ? 60 : 12, for: .scrollContent)
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if state.isLedgerSelecting {
                    batchActionDock(allVisible: result.transactions)
                }
            }
            .navigationTitle(state.isLedgerSelecting ? "已选 \(selectedIds.count) 笔" : "明细")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $state.ledgerFilter.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索类别、备注、账户、金额")
            .toolbar {
                if state.isLedgerSelecting {
                    ToolbarItem(placement: .topBarLeading) {
                        let visibleIds = Set(result.transactions.map(\.id))
                        let allSelected = !visibleIds.isEmpty && visibleIds.isSubset(of: selectedIds)
                        Button(allSelected ? "取消全选" : "全选") {
                            Haptics.selection()
                            if allSelected {
                                selectedIds.removeAll()
                            } else {
                                selectedIds = visibleIds
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") {
                            Haptics.selection()
                            exitSelectionMode()
                        }
                        .fontWeight(.semibold)
                    }
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        QuickEntryButton(inToolbar: true, iconOnly: size.isAccessibilitySize)
                            .fixedSize()
                    }
                    .sharedBackgroundVisibility(.hidden)

                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            Haptics.light()
                            advanced = true
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "slider.horizontal.3")
                                if state.ledgerFilter.activeCount > 0 {
                                    Text(String(state.ledgerFilter.activeCount)).font(.caption.bold())
                                }
                            }
                            .foregroundStyle(accent)
                        }
                        .accessibilityLabel("筛选，已选 \(state.ledgerFilter.activeCount) 项")

                        Menu {
                            Button("记账日历", systemImage: "calendar") { showCalendar = true }
                            ledgerActions(hasRows: !result.transactions.isEmpty)
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .accessibilityLabel("日历、排序、账户与批量管理")
                    }
                }
            }
            .onChange(of: state.selectedTab) { _, tab in
                if tab != .ledger && state.isLedgerSelecting { exitSelectionMode() }
            }
            .onChange(of: state.ledgerFilter) { _, _ in
                if state.isLedgerSelecting {
                    selectedIds.formIntersection(Set(state.cachedLedger.transactions.map(\.id)))
                }
            }
            .onChange(of: state.document.transactions) { _, _ in
                if state.isLedgerSelecting {
                    let valid = Set(state.cachedLedger.transactions.map(\.id))
                    selectedIds.formIntersection(valid)
                }
            }
            .sheet(item: $arrival) { IncomeArrival(tx: $0) }
            .sheet(isPresented: $advanced) { AdvancedFilter() }
            .sheet(isPresented: $showCalendar, onDismiss: {
                if state.isUnlocked && state.calendarDate != nil {
                    state.activeSheet = .quickEntry(editing: nil, initialType: nil)
                }
            }) { LedgerCalendar() }
            .onDisappear {
                if appState.isLedgerSelecting {
                    exitSelectionMode()
                }
            }
            .sheet(item: $reimburseActionMode) { mode in
                ReimburseRefundSheet(mode: mode)
            }
            .alert("确定批量删除这 \(selectedIds.count) 笔流水？", isPresented: $showBatchDeleteAlert) {
                Button("取消", role: .cancel) {}
                Button("确认删除", role: .destructive) {
                    if appState.batchDeleteTransactions(ids: selectedIds) {
                        exitSelectionMode()
                    }
                }
            } message: {
                Text("删除后可在底部提示栏点击「撤销」立即恢复。")
            }
            .alert(
                "该计划流水当前为「仅备忘」",
                isPresented: Binding(
                    get: { pendingMemoConfirmTx != nil },
                    set: { if !$0 { pendingMemoConfirmTx = nil } }
                ),
                presenting: pendingMemoConfirmTx
            ) { tx in
                Button("取消", role: .cancel) { pendingMemoConfirmTx = nil }
                Button("转为计入并确认生效") {
                    confirmPlan(tx, enableInclude: true)
                    pendingMemoConfirmTx = nil
                }
            } message: { tx in
                Text("「\(tx.category)」目前未计入余额与统计。是否将其改为「计入汇总」并确认生效？")
            }
        }
    }

    @ViewBuilder
    private func ledgerActions(hasRows: Bool) -> some View {
        let state = appState
        Menu {
            ForEach(LedgerSortOrder.allCases) { order in
                Button {
                    Haptics.selection()
                    state.ledgerFilter.sortOrder = order
                } label: {
                    if state.ledgerFilter.sortOrder == order {
                        Label(order.rawValue, systemImage: "checkmark")
                    } else {
                        Label(order.rawValue, systemImage: order.systemImage)
                    }
                }
            }
        } label: {
            Label("排序方式", systemImage: state.ledgerFilter.sortOrder == .dateDesc ? "arrow.up.arrow.down.circle" : "arrow.up.arrow.down.circle.fill")
        }
        .accessibilityLabel("排序方式")

        Menu {
            Button {
                Haptics.selection()
                state.ledgerFilter.accountId = nil
            } label: {
                if state.ledgerFilter.accountId == nil {
                    Label("全部账户", systemImage: "checkmark")
                } else {
                    Text("全部账户")
                }
            }
            ForEach(state.document.accounts) { acc in
                Button {
                    Haptics.selection()
                    state.ledgerFilter.accountId = acc.id
                } label: {
                    if state.ledgerFilter.accountId == acc.id {
                        Label(acc.name, systemImage: "checkmark")
                    } else {
                        Text(acc.name)
                    }
                }
            }
        } label: {
            Label("按账户筛选", systemImage: state.ledgerFilter.accountId == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityLabel("按账户筛选")

        if hasRows {
            Button {
                Haptics.light()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    state.isLedgerSelecting = true
                }
            } label: {
                Label("批量管理", systemImage: "checklist")
            }
            .accessibilityLabel("批量管理")
        }
    }

    private var rowFill: some View {
        ThemeBackdrop(config: appState.themeConfig, colorScheme: colorScheme, isListRow: true)
    }

    private func dayHeading(_ group: DayTransactionGroup) -> some View {
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                                    : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(LedgerDate.niceDayTitle(group.date, now: LedgerDate.date(from: appState.today) ?? Date()))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            if size < .xxLarge { Spacer(minLength: 0) }
            if group.dayIncome > 0 {
                Text("收 " + appState.money(group.dayIncome)).foregroundStyle(AppTheme.incomeColor)
            }
            if group.dayExpense != 0 {
                Text((group.dayExpense < 0 ? "净退 " : "支 ") + appState.money(abs(group.dayExpense)))
                    .foregroundStyle(group.dayExpense < 0 ? AppTheme.refundColor : AppTheme.expenseColor)
            }
        }
        .monospacedDigit()
        .font(.caption.weight(.semibold))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func controls(_ result: FilteredLedgerResult, years: [Int], pendingCount: Int, total: Double, credits: SettlementIndex) -> some View {
        @Bindable var state = appState
        return VStack(spacing: 10) {
            if !state.ledgerFilter.ignorePeriod {
                PeriodPickerBar(year: $state.selectedYear, month: $state.selectedMonth, availableYears: years)
                    .onChange(of: state.selectedYear) { _, _ in state.syncPeriodToFilter() }
                    .onChange(of: state.selectedMonth) { _, _ in state.syncPeriodToFilter() }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                HStack(spacing: 8) {
                    Label("跨月明细", systemImage: "calendar").font(.subheadline.bold())
                    Spacer()
                }
            }
            LedgerCard(padding: 12) {
                VStack(spacing: 10) {
                    filterPillsBar
                    if hasActiveSubFilters { FilterSummary { advanced = true } }
                    if pendingCount > 0 && (state.ledgerFilter.type == .all || state.ledgerFilter.type == .reimbursePending) {
                        pendingReimburseBanner(count: pendingCount, total: total)
                    }
                    Divider()
                    filteredTotalsStrip(result: result, credits: credits)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
    }

    @ViewBuilder
    private func transactionRow(tx: Transaction, credits: SettlementIndex, showDateBadge: Bool) -> some View {
        let acc = appState.document.account(by: tx.accountId)
        let toAcc = tx.toAccountId.flatMap { appState.document.account(by: $0) }
        let isPicked = selectedIds.contains(tx.id)
        let displayTx = credits.display(tx)
        let canSettle = tx.type == .expense
            && tx.include
            && tx.balanceOnly != true
            && tx.isPendingPlanned != true
            && appState.settledCents(for: tx.id) < MoneyMath.toCents(tx.amount)

        Button {
            if appState.isLedgerSelecting {
                Haptics.selection()
                if isPicked {
                    selectedIds.remove(tx.id)
                } else {
                    selectedIds.insert(tx.id)
                }
            } else {
                Haptics.light()
                appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
            }
        } label: {
            HStack(spacing: 10) {
                if appState.isLedgerSelecting {
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isPicked ? accent : Color.secondary.opacity(0.5))
                }
                TransactionRowView(
                    transaction: displayTx,
                    accountName: acc?.name ?? "未知账户",
                    toAccountName: toAcc?.name,
                    accountTint: acc?.tint ?? "#8e8e93",
                    hideAmounts: appState.hideAmounts,
                    customStyles: appState.document.categoryStyles,
                    showDateBadge: showDateBadge,
                    future: tx.date > appState.today
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: !appState.isLedgerSelecting) {
            if !appState.isLedgerSelecting {
                Button(role: .destructive) {
                    appState.deleteTransaction(id: tx.id)
                } label: {
                    Label("删除", systemImage: "trash")
                }

                if canSettle && displayTx.isReimbursePending {
                    Button {
                        reimburseActionMode = .reimburse(displayTx)
                    } label: {
                        Label("报销入账", systemImage: "checkmark.seal.fill")
                    }
                    .tint(AppTheme.incomeColor)
                } else if canSettle {
                    Button {
                        reimburseActionMode = .refund(displayTx)
                    } label: {
                        Label("退款", systemImage: "arrow.uturn.backward.circle")
                    }
                    .tint(AppTheme.refundColor)
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if !appState.isLedgerSelecting {
                if tx.isPendingPlanned == true {
                    let confirmLabel: String = {
                        switch tx.type {
                        case .income: return "确认到账"
                        case .expense: return "确认扣款"
                        case .transfer: return "确认划转"
                        }
                    }()
                    Button {
                        if tx.include {
                            confirmPlan(tx)
                        } else {
                            pendingMemoConfirmTx = tx
                        }
                    } label: {
                        Label(confirmLabel, systemImage: "checkmark.circle.fill")
                    }
                    .tint(AppTheme.incomeColor)
                }

                Button {
                    appState.toggleTransactionInclude(id: tx.id)
                } label: {
                    Label(tx.include ? "不计入" : "计入", systemImage: tx.include ? "eye.slash" : "checkmark.circle")
                }
                .tint(AppTheme.warningColor)

                Button {
                    appState.duplicateTransaction(tx)
                } label: {
                    Label("再记一笔", systemImage: "doc.on.doc")
                }
                .tint(accent)
            }
        }
        .contextMenu {
            if !appState.isLedgerSelecting {
                Button {
                    appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
                } label: {
                    Label("编辑流水", systemImage: "pencil")
                }
                if tx.isPendingPlanned == true {
                    let confirmMenuLabel: String = {
                        switch tx.type {
                        case .income: return "确认已到账（计入今日余额）"
                        case .expense: return "确认已扣款（计入今日余额）"
                        case .transfer: return "确认已划转（计入今日余额）"
                        }
                    }()
                    Button {
                        if tx.include {
                            confirmPlan(tx)
                        } else {
                            pendingMemoConfirmTx = tx
                        }
                    } label: {
                        Label(confirmMenuLabel, systemImage: "checkmark.circle.fill")
                    }
                }
                if canSettle && displayTx.isReimbursePending {
                    Button {
                        reimburseActionMode = .reimburse(displayTx)
                    } label: {
                        Label("一键报销入账", systemImage: "checkmark.seal.fill")
                    }
                }
                if canSettle {
                    Button {
                        reimburseActionMode = .refund(displayTx)
                    } label: {
                        Label("记一笔关联退款", systemImage: "arrow.uturn.backward.circle")
                    }
                }
                if tx.type == .expense && (displayTx.isReimbursePending || canSettle) {
                    Button {
                        appState.togglePendingReimburse(id: tx.id)
                    } label: {
                        Label(displayTx.isReimbursePending ? "取消待报销标记" : "标记为待报销", systemImage: "clock.badge.exclamationmark")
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
    }

    private func pendingReimburseBanner(count: Int, total: Double) -> some View {
        let viewingReimburse = appState.ledgerFilter.type == .reimbursePending
        let layout = size >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 10) {
                Image(systemName: "clock.badge.exclamationmark.fill")
                    .foregroundStyle(AppTheme.warningColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("全账本待报销 · \(count) 笔 · 共 \(MoneyMath.format(total, hidden: appState.hideAmounts))")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                    Text(viewingReimburse ? "左滑支出可登记报销回款" : "查看所有月份的待收款项")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if size < .xxLarge { Spacer(minLength: 4) }
            if viewingReimburse {
                Button {
                    Haptics.selection()
                    appState.ledgerFilter.ignorePeriod.toggle()
                } label: {
                    Text(appState.ledgerFilter.ignorePeriod ? "全账本" : "仅当期")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.warningColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppTheme.warningColor.opacity(0.16), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Haptics.selection()
                    appState.ledgerFilter = LedgerFilter(
                        year: appState.selectedYear,
                        month: appState.selectedMonth,
                        type: .reimbursePending,
                        sortOrder: appState.ledgerFilter.sortOrder,
                        ignorePeriod: true
                    )
                } label: {
                    Text("去处理")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.onSemanticFillForeground(for: colorScheme))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppTheme.warningColor, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(AppTheme.warningColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.warningColor.opacity(0.28), lineWidth: 0.75)
        )
    }

    private func batchActionDock(allVisible: [Transaction]) -> some View {
        let pickedRows = allVisible.filter { selectedIds.contains($0.id) }
        let pickedCents = pickedRows.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        let pickedTotal = MoneyMath.fromCents(pickedCents)
        let disabled = selectedIds.isEmpty

        return VStack(spacing: 4) {
            HStack {
                Text("已选 \(selectedIds.count) 笔 · 合计 \(MoneyMath.format(pickedTotal, hidden: appState.hideAmounts))")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                Spacer()
                if !selectedIds.isEmpty {
                    Button {
                        Haptics.selection()
                        selectedIds.removeAll()
                    } label: {
                        Text("清空")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(minHeight: 36)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Section("改为支出分类") {
                            ForEach(appState.document.expenseCategories) { cat in
                                Button(cat.name) {
                                    if appState.batchUpdateCategory(ids: selectedIds, category: cat.name, forType: .expense) {
                                        exitSelectionMode()
                                    }
                                }
                            }
                        }
                        Section("改为收入分类") {
                            ForEach(appState.document.incomeCategories, id: \.self) { name in
                                Button(name) {
                                    if appState.batchUpdateCategory(ids: selectedIds, category: name, forType: .income) {
                                        exitSelectionMode()
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("改分类", systemImage: "tag.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(disabled ? Color.secondary : accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                disabled
                                    ? Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                    : accent.opacity(0.16),
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(disabled)

                    Menu {
                        ForEach(appState.document.activeAccounts) { acc in
                            Button(acc.name) {
                                if appState.batchUpdateAccount(ids: selectedIds, accountId: acc.id) {
                                    exitSelectionMode()
                                }
                            }
                        }
                    } label: {
                        Label("改账户", systemImage: "creditcard.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(disabled ? Color.secondary : accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                disabled
                                    ? Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                    : accent.opacity(0.16),
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(disabled)

                    Menu {
                        Button("设为计入汇总") {
                            if appState.batchUpdateInclude(ids: selectedIds, include: true) {
                                exitSelectionMode()
                            }
                        }
                        Button("设为不计入汇总") {
                            if appState.batchUpdateInclude(ids: selectedIds, include: false) {
                                exitSelectionMode()
                            }
                        }
                    } label: {
                        Label("计入状态", systemImage: "eye")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(disabled ? Color.secondary : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(disabled ? (colorScheme == .dark ? 0.08 : 0.05) : 0.09), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(disabled)

                    Menu {
                        Button("标为待报销") {
                            if appState.batchSetReimburseStatus(ids: selectedIds, status: .pending) {
                                exitSelectionMode()
                            }
                        }
                        Button("取消报销标记") {
                            if appState.batchSetReimburseStatus(ids: selectedIds, status: nil) {
                                exitSelectionMode()
                            }
                        }
                    } label: {
                        Label("报销标记", systemImage: "clock.badge.exclamationmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(disabled ? Color.secondary : AppTheme.warningColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                disabled
                                    ? Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                    : AppTheme.warningColor.opacity(0.14),
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(disabled)

                    Button(role: .destructive) {
                        Haptics.warning()
                        showBatchDeleteAlert = true
                    } label: {
                        Label("删除", systemImage: "trash.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(disabled ? Color.secondary : AppTheme.onSemanticFillForeground(for: colorScheme))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                disabled
                                    ? Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                    : AppTheme.expenseColor,
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(disabled)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground).opacity(colorScheme == .dark ? 0.90 : 0.94))
        )
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.09), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10), radius: 14, y: 4)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func exitSelectionMode() {
        selectedIds.removeAll()
        appState.isLedgerSelecting = false
    }

    private var hasActiveSubFilters: Bool {
        appState.ledgerFilter.activeCount > 0
    }

    private var filterPillsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LedgerTypeFilter.allCases) { kind in
                    let isSelected = appState.ledgerFilter.type == kind
                    Button {
                        Haptics.selection()
                        appState.ledgerFilter.selectType(kind)
                    } label: {
                        Text(kind.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? (kind == .reimbursePending ? AppTheme.onSemanticFillForeground(for: colorScheme) : appState.onAccentForeground(for: colorScheme)) : Color.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(isSelected ? (kind == .reimbursePending ? AppTheme.warningColor : accent) : Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.055))
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func filteredTotalsStrip(result: FilteredLedgerResult, credits: SettlementIndex) -> some View {
        let isExcludedFilter = appState.ledgerFilter.type == .excluded || (appState.ledgerFilter.type == .ping && appState.document.settings.hidePing)
        let isReimburseFilter = appState.ledgerFilter.type == .reimbursePending
        let pendingRemainingTotal: Double = {
            guard isReimburseFilter else { return 0 }
            let cents = result.transactions.reduce(Int64(0)) { $0 + credits.unsettledCents($1) }
            return MoneyMath.fromCents(cents)
        }()

        return HStack(spacing: 10) {
            Text("\(result.count) 笔")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize()

            Spacer(minLength: 4)

            if isExcludedFilter && result.count > 0 {
                Text("不计入统计")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        if isReimburseFilter {
                            HStack(spacing: 3) {
                                Text("待回款")
                                    .foregroundStyle(.secondary)
                                Text(MoneyMath.format(pendingRemainingTotal, hidden: appState.hideAmounts))
                                    .foregroundStyle(AppTheme.warningColor)
                            }
                            HStack(spacing: 3) {
                                Text("原支出")
                                    .foregroundStyle(.secondary)
                                Text(MoneyMath.format(result.totalExpense, hidden: appState.hideAmounts))
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            if result.totalIncome > 0 || result.count == 0 {
                                HStack(spacing: 3) {
                                    Text("收")
                                        .foregroundStyle(.secondary)
                                    Text(MoneyMath.format(result.totalIncome, hidden: appState.hideAmounts))
                                        .foregroundStyle(AppTheme.incomeColor)
                                }
                            }
                            if result.totalExpense != 0 || result.count == 0 {
                                HStack(spacing: 3) {
                                    Text(result.totalExpense < 0 ? "净退" : "支")
                                        .foregroundStyle(.secondary)
                                    Text(MoneyMath.format(abs(result.totalExpense), hidden: appState.hideAmounts))
                                        .foregroundStyle(result.totalExpense < 0 ? AppTheme.refundColor : AppTheme.expenseColor)
                                }
                            }
                            if result.totalTransfer > 0 {
                                HStack(spacing: 3) {
                                    Text("转")
                                        .foregroundStyle(.secondary)
                                    Text(MoneyMath.format(result.totalTransfer, hidden: appState.hideAmounts))
                                        .foregroundStyle(AppTheme.transferColor)
                                }
                            }
                            HStack(spacing: 3) {
                                Text("净")
                                    .foregroundStyle(.secondary)
                                Text(MoneyMath.format(result.net, signed: true, hidden: appState.hideAmounts))
                                    .foregroundStyle(appState.hideAmounts ? Color.secondary : (result.net >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor))
                                    .accessibilityLabel(appState.hideAmounts ? "金额已隐藏" : MoneyMath.format(result.net, signed: true))
                            }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 3)
        .padding(.bottom, 1)
    }
}
