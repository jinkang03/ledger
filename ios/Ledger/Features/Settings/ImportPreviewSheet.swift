import SwiftUI

public struct ImportPreviewSheet: View {
    @Environment(AppState.self) private var appState
    public let pending: PendingImport

    @State private var mode: ImportMode = .merge
    @State private var isApplying = false

    public init(pending: PendingImport) {
        self.pending = pending
    }

    public var body: some View {
        let diff = pending.diff
        let isCurrentEmpty = diff.currentTransactionCount == 0 && appState.document.accounts.isEmpty

        NavigationStack {
            List {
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
                    if diff.newAccountsCount > 0 {
                        LabeledContent("新增账户", value: "+\(diff.newAccountsCount) 个")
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
                         ? "智能合并会保留你手机里现有的流水，仅补充新记录并自动去重，导入前仍会自动留存一份本地快照。"
                         : "全量覆盖会用该文件完整替换当前账本；替换前系统会强制在「时光机备份」里保留一份当前账本快照，随时可回滚。")
                }
            }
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
                    }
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
                    .disabled(isApplying)
                }
            }
        }
    }
}
