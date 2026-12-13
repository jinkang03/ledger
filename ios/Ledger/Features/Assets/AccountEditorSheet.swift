import SwiftUI

public struct AccountEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existing: Account?
    @State private var name: String
    @State private var bank: String
    @State private var tail: String
    @State private var tint: String
    @State private var kind: AccountKind
    @State private var initialBalanceText: String
    @State private var creditLimitText: String
    @State private var statementDay: Int
    @State private var dueDay: Int
    @State private var showDeleteConfirm = false

    public init(existing: Account?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _bank = State(initialValue: existing?.bank ?? "")
        _tail = State(initialValue: existing?.tail ?? "")
        _tint = State(initialValue: existing?.tint ?? "#007aff")
        _kind = State(initialValue: existing?.effectiveKind ?? .debit)
        if let initBal = existing?.initialBalance, initBal != 0 {
            _initialBalanceText = State(initialValue: String(format: "%.2f", initBal))
        } else {
            _initialBalanceText = State(initialValue: "")
        }
        if let lim = existing?.creditLimit, lim > 0 {
            _creditLimitText = State(initialValue: String(format: "%.0f", lim))
        } else {
            _creditLimitText = State(initialValue: "")
        }
        _statementDay = State(initialValue: existing?.statementDay ?? 0)
        _dueDay = State(initialValue: existing?.dueDay ?? 0)
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("账户名称（例如 工资卡、支付宝）", text: $name)
                    TextField("银行或平台（可选）", text: $bank)
                    TextField("卡号尾号 4 位（可选）", text: $tail)
                        .keyboardType(.numberPad)
                    Picker("账户类型", selection: $kind) {
                        ForEach(AccountKind.allCases, id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                }

                Section {
                    TextField("期初余额（默认 0，负债可填负数）", text: $initialBalanceText)
                        .keyboardType(.numbersAndPunctuation)
                } header: {
                    Text("期初余额")
                } footer: {
                    Text("账户当前余额 = 期初余额 + 历史所有计入流水的净变动，无需再靠手记平账来凑余额。")
                }

                if kind == .credit {
                    Section {
                        TextField("信用额度（元，可选）", text: $creditLimitText)
                            .keyboardType(.decimalPad)
                        Picker("每月账单日", selection: $statementDay) {
                            Text("不设置").tag(0)
                            ForEach(1...31, id: \.self) { day in
                                Text("每月 \(day) 日").tag(day)
                            }
                        }
                        Picker("每月还款日", selection: $dueDay) {
                            Text("不设置").tag(0)
                            ForEach(1...31, id: \.self) { day in
                                Text("每月 \(day) 日").tag(day)
                            }
                        }
                    } header: {
                        Text("信用卡额度与账单提醒（可选）")
                    } footer: {
                        Text("设置后会在资产卡片上实时显示已用额度条、可用额度与距还款日倒计时。")
                    }
                }

                Section("识别色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                        ForEach(AppTheme.accountSwatches, id: \.hex) { swatch in
                            Button {
                                Haptics.selection()
                                tint = swatch.hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: swatch.hex))
                                        .frame(width: 34, height: 34)
                                    if tint.lowercased() == swatch.hex.lowercased() {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(swatch.name)
                        }
                    }
                    .padding(.vertical, 6)
                }

                if let existing {
                    Section {
                        if existing.isArchived {
                            Button("恢复使用此账户") {
                                appState.archiveAccount(id: existing.id, archived: false)
                                dismiss()
                            }
                        } else {
                            Button("归档账户（隐藏但保留历史流水）") {
                                appState.archiveAccount(id: existing.id, archived: true)
                                dismiss()
                            }
                        }

                        Button("删除账户", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "新账户" : "编辑账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("确定删除「\(name)」？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("确认删除", role: .destructive) {
                    if let existing {
                        appState.deleteAccount(id: existing.id)
                    }
                    dismiss()
                }
            } message: {
                Text("如果该账户已有关联流水，系统会自动转为归档以保护历史账目不丢失。")
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let initBal = Double(initialBalanceText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
        let parsedLimit = Double(creditLimitText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
        let model = Account(
            id: existing?.id ?? ("ac-" + UUID().uuidString.prefix(8).lowercased()),
            name: trimmedName,
            bank: bank.trimmingCharacters(in: .whitespacesAndNewlines),
            tail: String(tail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8)),
            tint: tint,
            initialBalance: initBal.map(MoneyMath.round2),
            kind: kind,
            archived: existing?.archived,
            creditLimit: kind == .credit ? parsedLimit : nil,
            statementDay: (kind == .credit && statementDay > 0) ? statementDay : nil,
            dueDay: (kind == .credit && dueDay > 0) ? dueDay : nil
        )
        appState.upsertAccount(model)
        dismiss()
    }
}
