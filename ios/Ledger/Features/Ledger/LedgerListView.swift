import SwiftUI

public struct LedgerListView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedIds: Set<String> = []
    @State private var reimburseActionMode: ReimburseRefundActionMode?
    @State private var showBatchDeleteAlert = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState
        let years = LedgerCalculator.availableYears(in: state.document)
        let result = LedgerCalculator.filteredLedger(doc: state.document, filter: state.ledgerFilter)
        let pendingReimb = LedgerCalculator.pendingReimbursements(in: state.document)

        NavigationStack {
            ZStack {
                AmbientBackground()

                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        if !state.ledgerFilter.ignorePeriod {
                            PeriodPickerBar(
                                year: $state.selectedYear,
                                month: $state.selectedMonth,
                                availableYears: years
                            )
                            .onChange(of: state.selectedYear) { _, _ in state.syncPeriodToFilter() }
                            .onChange(of: state.selectedMonth) { _, _ in state.syncPeriodToFilter() }
                        }

                        filterPillsBar

                        if pendingReimb.count > 0 && (state.ledgerFilter.type == .all || state.ledgerFilter.type == .reimbursePending) {
                            pendingReimburseBanner(count: pendingReimb.count, total: pendingReimb.total)
                        }

                        filteredTotalsStrip(result: result)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 8)

                    if result.transactions.isEmpty {
                        ContentUnavailableView {
                            Label("没有符合条件的流水", systemImage: "doc.text.magnifyingglass")
                        } description: {
                            Text(state.ledgerFilter.query.isEmpty ? "点击右下角「+」记一笔，或切换上方筛选条件。" : "尝试更换搜索关键词或清除筛选条件。")
                        } actions: {
                            if hasActiveSubFilters {
                                Button("清除筛选") {
                                    Haptics.selection()
                                    state.ledgerFilter.query = ""
                                    state.ledgerFilter.type = .all
                                    state.ledgerFilter.accountId = nil
                                    state.ledgerFilter.category = nil
                                    state.ledgerFilter.ignorePeriod = false
                                }
                                .buttonStyle(.glass)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        List {
                            if state.ledgerFilter.sortOrder.isGroupedByDay {
                                ForEach(result.groups) { group in
                                    Section {
                                        ForEach(group.items) { tx in
                                            transactionRow(tx: tx, showDateBadge: false)
                                        }
                                    } header: {
                                        HStack {
                                            Text(LedgerDate.niceDayTitle(group.date))
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            HStack(spacing: 10) {
                                                if group.dayIncome > 0 {
                                                    Text("收 \(MoneyMath.format(group.dayIncome, hidden: state.hideAmounts))")
                                                        .foregroundStyle(AppTheme.incomeColor)
                                                }
                                                if group.dayExpense > 0 {
                                                    Text("支 \(MoneyMath.format(group.dayExpense, hidden: state.hideAmounts))")
                                                        .foregroundStyle(AppTheme.expenseColor)
                                                }
                                            }
                                            .font(.caption2.weight(.medium))
                                            .monospacedDigit()
                                        }
                                        .textCase(nil)
                                    }
                                }
                            } else {
                                Section {
                                    ForEach(result.transactions) { tx in
                                        transactionRow(tx: tx, showDateBadge: true)
                                    }
                                } header: {
                                    HStack {
                                        Label("按\(state.ledgerFilter.sortOrder.rawValue)排列", systemImage: state.ledgerFilter.sortOrder.systemImage)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("共 \(result.count) 笔")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .textCase(nil)
                                }
                            }

                            Color.clear
                                .frame(height: state.isLedgerSelecting ? 130 : 84)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }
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
                    ToolbarItemGroup(placement: .topBarTrailing) {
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
                            Image(systemName: state.ledgerFilter.sortOrder == .dateDesc ? "arrow.up.arrow.down.circle" : "arrow.up.arrow.down.circle.fill")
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
                            Image(systemName: state.ledgerFilter.accountId == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        }
                        .accessibilityLabel("按账户筛选")

                        if !result.transactions.isEmpty {
                            Button {
                                Haptics.light()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    state.isLedgerSelecting = true
                                }
                            } label: {
                                Image(systemName: "checklist")
                            }
                            .accessibilityLabel("批量管理")
                        }
                    }
                }
            }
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
                    appState.batchDeleteTransactions(ids: selectedIds)
                    exitSelectionMode()
                }
            } message: {
                Text("删除后可在底部提示栏点击「撤销」立即恢复。")
            }
        }
    }

    @ViewBuilder
    private func transactionRow(tx: Transaction, showDateBadge: Bool) -> some View {
        let acc = appState.document.account(by: tx.accountId)
        let toAcc = tx.toAccountId.flatMap { appState.document.account(by: $0) }
        let isPicked = selectedIds.contains(tx.id)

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
                        .foregroundStyle(isPicked ? Color.accentColor : Color.secondary.opacity(0.5))
                }
                TransactionRowView(
                    transaction: tx,
                    accountName: acc?.name ?? "未知账户",
                    toAccountName: toAcc?.name,
                    accountTint: acc?.tint ?? "#8e8e93",
                    hideAmounts: appState.hideAmounts,
                    customStyles: appState.document.categoryStyles,
                    showDateBadge: showDateBadge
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

                if tx.isReimbursePending {
                    Button {
                        reimburseActionMode = .reimburse(tx)
                    } label: {
                        Label("报销入账", systemImage: "checkmark.seal.fill")
                    }
                    .tint(AppTheme.incomeColor)
                } else if tx.type == .expense {
                    Button {
                        reimburseActionMode = .refund(tx)
                    } label: {
                        Label("退款", systemImage: "arrow.uturn.backward.circle")
                    }
                    .tint(.teal)
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if !appState.isLedgerSelecting {
                Button {
                    appState.toggleTransactionInclude(id: tx.id)
                } label: {
                    Label(tx.include ? "不计入" : "计入", systemImage: tx.include ? "eye.slash" : "checkmark.circle")
                }
                .tint(.orange)

                Button {
                    appState.duplicateTransaction(tx)
                } label: {
                    Label("再记一笔", systemImage: "doc.on.doc")
                }
                .tint(.blue)
            }
        }
        .contextMenu {
            if !appState.isLedgerSelecting {
                Button {
                    appState.activeSheet = .quickEntry(editing: tx, initialType: nil)
                } label: {
                    Label("编辑流水", systemImage: "pencil")
                }
                if tx.isReimbursePending {
                    Button {
                        reimburseActionMode = .reimburse(tx)
                    } label: {
                        Label("一键报销入账", systemImage: "checkmark.seal.fill")
                    }
                }
                if tx.type == .expense {
                    Button {
                        reimburseActionMode = .refund(tx)
                    } label: {
                        Label("记一笔关联退款", systemImage: "arrow.uturn.backward.circle")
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
    }

    private func pendingReimburseBanner(count: Int, total: Double) -> some View {
        let viewingReimburse = appState.ledgerFilter.type == .reimbursePending
        return HStack(spacing: 10) {
            Image(systemName: "clock.badge.exclamationmark.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("全账本待报销：\(count) 笔 · 共 \(MoneyMath.format(total, hidden: appState.hideAmounts))")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                Text(viewingReimburse ? "左滑任意条目可一键「报销入账」并冲抵原消费" : "点击右侧可集中查看全部历史未报销款项")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if viewingReimburse {
                Button(appState.ledgerFilter.ignorePeriod ? "全账本" : "仅当期") {
                    Haptics.selection()
                    appState.ledgerFilter.ignorePeriod.toggle()
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.16), in: Capsule())
            } else {
                Button("去处理") {
                    Haptics.selection()
                    appState.ledgerFilter.type = .reimbursePending
                    appState.ledgerFilter.ignorePeriod = true
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange, in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.75)
        )
    }

    private func batchActionDock(allVisible: [Transaction]) -> some View {
        let pickedRows = allVisible.filter { selectedIds.contains($0.id) }
        let pickedCents = pickedRows.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.amount) }
        let pickedTotal = MoneyMath.fromCents(pickedCents)
        let disabled = selectedIds.isEmpty

        return VStack(spacing: 10) {
            HStack {
                Text("已选 \(selectedIds.count) 笔 · 合计 \(MoneyMath.format(pickedTotal, hidden: appState.hideAmounts))")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                Spacer()
                if !selectedIds.isEmpty {
                    Button("清空") {
                        Haptics.selection()
                        selectedIds.removeAll()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Section("改为支出分类") {
                            ForEach(appState.document.expenseCategories) { cat in
                                Button(cat.name) {
                                    appState.batchUpdateCategory(ids: selectedIds, category: cat.name, forType: .expense)
                                    exitSelectionMode()
                                }
                            }
                        }
                        Section("改为收入分类") {
                            ForEach(appState.document.incomeCategories, id: \.self) { name in
                                Button(name) {
                                    appState.batchUpdateCategory(ids: selectedIds, category: name, forType: .income)
                                    exitSelectionMode()
                                }
                            }
                        }
                    } label: {
                        Label("改分类", systemImage: "tag.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.accentColor.opacity(disabled ? 0.08 : 0.16), in: Capsule())
                    }
                    .disabled(disabled)

                    Menu {
                        ForEach(appState.document.activeAccounts) { acc in
                            Button(acc.name) {
                                appState.batchUpdateAccount(ids: selectedIds, accountId: acc.id)
                                exitSelectionMode()
                            }
                        }
                    } label: {
                        Label("改账户", systemImage: "creditcard.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.accentColor.opacity(disabled ? 0.08 : 0.16), in: Capsule())
                    }
                    .disabled(disabled)

                    Menu {
                        Button("设为计入汇总") {
                            appState.batchUpdateInclude(ids: selectedIds, include: true)
                            exitSelectionMode()
                        }
                        Button("设为不计入汇总") {
                            appState.batchUpdateInclude(ids: selectedIds, include: false)
                            exitSelectionMode()
                        }
                    } label: {
                        Label("计入状态", systemImage: "eye")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(disabled ? 0.04 : 0.09), in: Capsule())
                    }
                    .disabled(disabled)

                    Menu {
                        Button("标为待报销") {
                            appState.batchSetReimburseStatus(ids: selectedIds, status: .pending)
                            exitSelectionMode()
                        }
                        Button("取消报销标记") {
                            appState.batchSetReimburseStatus(ids: selectedIds, status: nil)
                            exitSelectionMode()
                        }
                    } label: {
                        Label("报销标记", systemImage: "clock.badge.exclamationmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(disabled ? Color.secondary : Color.orange)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.orange.opacity(disabled ? 0.06 : 0.14), in: Capsule())
                    }
                    .disabled(disabled)

                    Button(role: .destructive) {
                        Haptics.warning()
                        showBatchDeleteAlert = true
                    } label: {
                        Label("删除", systemImage: "trash.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background((disabled ? Color.secondary : AppTheme.expenseColor), in: Capsule())
                    }
                    .disabled(disabled)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 14, x: 0, y: 4)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func exitSelectionMode() {
        selectedIds.removeAll()
        appState.isLedgerSelecting = false
    }

    private var hasActiveSubFilters: Bool {
        !appState.ledgerFilter.query.isEmpty
            || appState.ledgerFilter.type != .all
            || appState.ledgerFilter.accountId != nil
            || appState.ledgerFilter.category != nil
            || appState.ledgerFilter.ignorePeriod
    }

    private var filterPillsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LedgerTypeFilter.allCases) { kind in
                    let isSelected = appState.ledgerFilter.type == kind
                    Button {
                        Haptics.selection()
                        appState.ledgerFilter.type = kind
                        appState.ledgerFilter.ignorePeriod = (kind == .reimbursePending)
                    } label: {
                        Text(kind.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(isSelected ? (kind == .reimbursePending ? Color.orange : Color.accentColor) : Color(.secondarySystemGroupedBackground).opacity(0.85))
                            )
                    }
                    .buttonStyle(.plain)
                }

                if let cat = appState.ledgerFilter.category {
                    Button {
                        Haptics.selection()
                        appState.ledgerFilter.category = nil
                    } label: {
                        HStack(spacing: 4) {
                            Text("分类：\(cat)")
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.indigo))
                    }
                    .buttonStyle(.plain)
                }

                if let accId = appState.ledgerFilter.accountId, let acc = appState.document.account(by: accId) {
                    Button {
                        Haptics.selection()
                        appState.ledgerFilter.accountId = nil
                    } label: {
                        HStack(spacing: 4) {
                            Text(acc.name)
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color(hex: acc.tint)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func filteredTotalsStrip(result: FilteredLedgerResult) -> some View {
        HStack(spacing: 12) {
            Text("\(result.count) 笔")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 12) {
                if result.totalIncome > 0 || result.count == 0 {
                    HStack(spacing: 3) {
                        Text("收")
                            .foregroundStyle(.secondary)
                        Text(MoneyMath.format(result.totalIncome, hidden: appState.hideAmounts))
                            .foregroundStyle(AppTheme.incomeColor)
                    }
                }
                if result.totalExpense > 0 || result.count == 0 {
                    HStack(spacing: 3) {
                        Text("支")
                            .foregroundStyle(.secondary)
                        Text(MoneyMath.format(result.totalExpense, hidden: appState.hideAmounts))
                            .foregroundStyle(AppTheme.expenseColor)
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
                        .foregroundStyle(result.net >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor)
                }
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground).opacity(0.85))
        )
    }
}
