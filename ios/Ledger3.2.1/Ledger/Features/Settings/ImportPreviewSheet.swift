import SwiftUI

public struct ImportPreviewSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize
    public let pending: PendingImport

    @State private var mode: ImportMode = .merge
    @State private var isApplying = false

    public init(pending: PendingImport) {
        self.pending = pending
    }

    public var body: some View {
        let activePending = appState.pendingImport ?? pending
        let diff = activePending.diff
        let isCurrentEmpty = diff.currentTransactionCount == 0 && appState.document.accounts.isEmpty
        let activeConflicts = mode == .merge ? diff.refundConflicts : diff.overwriteRefundConflicts
        let hasUnresolvedConflict = !activeConflicts.isEmpty

        NavigationStack {
            List {
                if let notice = activePending.refreshedNotice {
                    Section {
                        Label(notice, systemImage: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.warningColor)
                    }
                }

                if let oldWarning = diff.oldBackupWarning {
                    Section("历史备份提醒") {
                        Label(oldWarning, systemImage: "clock.badge.exclamationmark")
                            .font(.caption)
                            .foregroundStyle(AppTheme.warningColor)
                    }
                }

                Section("文件信息") {
                    LabeledContent("文件名", value: diff.sourceName)
                    LabeledContent("日期范围", value: diff.dateRangeText)
                    LabeledContent("文件内流水", value: "\(diff.incomingTransactionCount) 笔")
                    if diff.incomingAllocationsCount > 0 {
                        LabeledContent("资金分配", value: "\(diff.incomingAllocationsCount) 笔")
                    }
                    if diff.incomingGoalsCount > 0 {
                        LabeledContent("储蓄目标", value: "\(diff.incomingGoalsCount) 个")
                    }
                }

                if let error = appState.importFailure {
                    Section {
                        Text(error).foregroundStyle(AppTheme.expenseColor)
                    }
                }

                if mode == .overwrite {
                    Section("整本替换预览") {
                        LabeledContent("流水笔数", value: "\(diff.currentTransactionCount) → \(diff.incomingTransactionCount)")
                            .monospacedDigit()
                        let todayDelta = MoneyMath.round2(
                            LedgerCalculator.netWorth(in: activePending.incoming, asOf: appState.today)
                            - LedgerCalculator.netWorth(in: appState.document, asOf: appState.today)
                        )
                        let allDelta = MoneyMath.round2(
                            LedgerCalculator.netWorth(in: activePending.incoming)
                            - LedgerCalculator.netWorth(in: appState.document)
                        )
                        LabeledContent("今日净资产变化", value: MoneyMath.format(todayDelta, signed: true, hidden: appState.hideAmounts))
                            .monospacedDigit()
                        if allDelta != todayDelta {
                            LabeledContent("含未来自动生效变化", value: MoneyMath.format(allDelta, signed: true, hidden: appState.hideAmounts))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Text("替换会移除文件中没有的账户、记录、规划和凭证。请先核对来源。").foregroundStyle(AppTheme.warningColor)
                        if diff.sourceName.lowercased().hasSuffix(".xlsx") {
                            Text("Excel 不保留照片凭证、外币备注、固定账单规则和完整规划设置。完整恢复请使用 JSON 或加密备份。").foregroundStyle(AppTheme.expenseColor)
                        }
                    }
                } else {
                    Section("与当前账本差异预览") {
                        LabeledContent("当前已有流水", value: "\(diff.currentTransactionCount) 笔")
                        LabeledContent("预计新增流水") {
                            Text("+\(diff.newTransactionsCount) 笔")
                                .fontWeight(.semibold)
                                .foregroundStyle(AppTheme.incomeColor)
                        }
                        if diff.updatedTransactionsCount > 0 {
                            LabeledContent("将更新已有流水") {
                                Text("\(diff.updatedTransactionsCount) 笔")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(AppTheme.warningColor)
                            }
                        }
                        LabeledContent("重复自动跳过", value: "\(diff.unchangedTransactionsCount) 笔")
                        if diff.blockedByDeletionCount > 0 {
                            LabeledContent("本地已删（不复活）", value: "\(diff.blockedByDeletionCount) 笔")
                        }
                        LabeledContent("今日净资产变化", value: MoneyMath.format(diff.balanceChange, signed: true, hidden: appState.hideAmounts))
                            .monospacedDigit()
                        if diff.futureBalanceChange != diff.balanceChange {
                            LabeledContent("含未来自动生效变化", value: MoneyMath.format(diff.futureBalanceChange, signed: true, hidden: appState.hideAmounts))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        if !diff.deletions.isEmpty {
                            DisclosureGroup {
                                ForEach(diff.deletions) { row in
                                    Text(row.date + " · " + row.category + " · " + MoneyMath.format(row.amount, hidden: appState.hideAmounts))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                }
                            } label: {
                                Text("将删除 \(diff.deletions.count) 笔")
                                    .foregroundStyle(AppTheme.expenseColor)
                            }
                        }
                        if !diff.planChanges.isEmpty {
                            DisclosureGroup {
                                if appState.hideAmounts {
                                    Text("隐私模式下已隐藏具体规划项名称")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    ForEach(diff.planChanges, id: \.self) { change in
                                        Text(change)
                                            .font(.caption)
                                            .foregroundStyle(.primary)
                                    }
                                }
                            } label: {
                                Text("将变更 \(diff.planChanges.count) 项规划配置")
                                    .foregroundStyle(AppTheme.warningColor)
                            }
                        }
                        if diff.sourceName.lowercased().hasSuffix(".xlsx") {
                            Text("旧 Excel 会缺少退款关联、信用卡、周期、规划等信息。完整恢复请优先使用 JSON。").foregroundStyle(AppTheme.warningColor)
                        }
                        if diff.newAccountsCount > 0 {
                            LabeledContent("新增账户", value: "+\(diff.newAccountsCount) 个")
                        }
                    }
                }

                if !activeConflicts.isEmpty {
                    Section {
                        ForEach(activeConflicts) { conflict in
                            VStack(alignment: .leading, spacing: 8) {
                                Label(conflict.reason, systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(AppTheme.expenseColor)
                                Text("原支出：\(conflict.expenseDate) · \(conflict.expenseCategory) · \(appState.cash(conflict.expenseAmountCents))")
                                    .font(.caption)
                                    .monospacedDigit()
                                Text("有效回款合计 \(appState.cash(conflict.totalRefundCents))（超出 \(appState.cash(conflict.excessCents))）。系统不会自动截断金额，请逐笔选择处理方式：")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(conflict.linkedRefunds) { r in
                                    VStack(alignment: .leading, spacing: 6) {
                                        let noteSuffix = (appState.hideAmounts || r.note.isEmpty) ? "" : " (\(r.note))"
                                        Text("• \(r.date) · \(r.category) · \(appState.money(r.amount))\(noteSuffix)")
                                            .font(.caption.weight(.medium))
                                            .monospacedDigit()
                                        if typeSize >= .xLarge {
                                            VStack(alignment: .leading, spacing: 8) {
                                                conflictActionButtons(conflict: conflict, refund: r, stacked: true)
                                            }
                                        } else {
                                            ViewThatFits(in: .horizontal) {
                                                HStack(spacing: 8) {
                                                    conflictActionButtons(conflict: conflict, refund: r, stacked: false)
                                                }
                                                VStack(alignment: .leading, spacing: 8) {
                                                    conflictActionButtons(conflict: conflict, refund: r, stacked: true)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text("超额或孤立退款冲突（需处理后方可导入）")
                    }
                }

                Section {
                    Picker("导入方式", selection: $mode) {
                        ForEach(ImportMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("导入策略")
                } footer: {
                    Text(mode == .merge
                         ? "贷款、储蓄目标、分配规则、预算覆写和通知开关按各自编号独立合并；合并前自动备份当前账本。"
                         : "全量覆盖会用该文件完整替换当前账本；替换前系统会强制在「本地备份」里保留一份当前账本快照，随时可回滚。")
                }
            }
            .interactiveDismissDisabled(isApplying)
            .navigationTitle("确认导入账本")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if isCurrentEmpty {
                    mode = .overwrite
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        appState.pendingImport = nil
                    }.disabled(isApplying)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isApplying ? "导入中…" : "确认导入") {
                        isApplying = true
                        Task {
                            await appState.applyPendingImport(mode: mode)
                            isApplying = false
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(isApplying || hasUnresolvedConflict)
                }
            }
        }
        .ledgerToastOverlay()
    }

    @ViewBuilder
    private func conflictActionButtons(conflict: RefundConflict, refund: Transaction, stacked: Bool) -> some View {
        Button {
            appState.resolvePendingImportRefundConflict(expenseId: conflict.expenseId, resolution: .keepSelectedRefunds([refund.id]), mode: mode)
        } label: {
            Text("仅保留此笔")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)

        Button {
            appState.resolvePendingImportRefundConflict(expenseId: conflict.expenseId, resolution: .convertRefundToOrdinaryIncome(refund.id), mode: mode)
        } label: {
            Text("转为普通收入")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)

        Button(role: .destructive) {
            appState.resolvePendingImportRefundConflict(expenseId: conflict.expenseId, resolution: .excludeRefund(refund.id), mode: mode)
        } label: {
            Text("标为不计入")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)
    }
}
