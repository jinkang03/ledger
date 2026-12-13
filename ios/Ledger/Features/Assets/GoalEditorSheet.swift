import SwiftUI

public struct GoalEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existing: SavingsGoal?
    @State private var name: String
    @State private var targetText: String
    @State private var dueDate: Date
    @State private var boundAccountId: String

    public init(existing: SavingsGoal?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _targetText = State(initialValue: existing.map { String(format: "%.0f", $0.target) } ?? "")
        _dueDate = State(initialValue: existing.flatMap { LedgerDate.date(from: $0.due) } ?? Calendar.current.date(byAdding: .month, value: 6, to: Date()) ?? Date())
        _boundAccountId = State(initialValue: existing?.accountId ?? "")
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("目标详情") {
                    TextField("目标名称（例如 2027 年底存款）", text: $name)
                    TextField("目标金额（元）", text: $targetText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    DatePicker("截止日期", selection: $dueDate, displayedComponents: .date)
                }

                Section {
                    Picker("追踪口径", selection: $boundAccountId) {
                        Text("全部总净值").tag("")
                        ForEach(appState.document.activeAccounts) { acc in
                            Text("仅追踪「\(acc.name)」余额").tag(acc.id)
                        }
                    }
                } footer: {
                    Text("默认按全部账户总净值衡量，也可以专门绑定到你的储蓄卡。")
                }

                if let existing {
                    Section {
                        Button("删除目标", role: .destructive) {
                            appState.deleteGoal(id: existing.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "新增储蓄目标" : "编辑储蓄目标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || MoneyMath.parseAmount(targetText) == nil)
                }
            }
        }
    }

    private func save() {
        guard let target = MoneyMath.parseAmount(targetText) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let goal = SavingsGoal(
            id: existing?.id ?? ("g-" + UUID().uuidString.prefix(8).lowercased()),
            name: trimmed,
            target: target,
            due: LedgerDate.isoString(from: dueDate),
            accountId: boundAccountId.isEmpty ? nil : boundAccountId
        )
        appState.upsertGoal(goal)
        dismiss()
    }
}
