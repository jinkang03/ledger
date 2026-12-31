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
    @State private var daily = true
    @State private var showDeleteConfirm = false
    @State private var revealedSensitive = false
    @State private var populatedSensitive = false

    private var isPrivacyRedacted: Bool {
        existing != nil && appState.hideAmounts && !revealedSensitive
    }

    public init(existing: Account?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _bank = State(initialValue: existing?.bank ?? "")
        _tail = State(initialValue: existing?.tail ?? "")
        _tint = State(initialValue: existing?.tint ?? "#007aff")
        _kind = State(initialValue: existing?.effectiveKind ?? .debit)
        _initialBalanceText = State(initialValue: "")
        _creditLimitText = State(initialValue: "")
        _statementDay = State(initialValue: existing?.statementDay ?? 0)
        _dueDay = State(initialValue: existing?.dueDay ?? 0)
    }

    private func populateSensitiveFields() {
        guard !populatedSensitive, let existing else { return }
        populatedSensitive = true
        if let initBal = existing.initialBalance, initBal != 0 {
            initialBalanceText = String(format: "%.2f", initBal)
        } else {
            initialBalanceText = ""
        }
        if let lim = existing.creditLimit, lim > 0 {
            creditLimitText = String(format: "%.2f", lim)
        } else {
            creditLimitText = ""
        }
    }

    private var initialBalanceInvalid: Bool {
        if isPrivacyRedacted { return false }
        let cleaned = initialBalanceText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        guard let v = Double(cleaned), v.isFinite, abs(v) <= 999_999_999.99 else { return true }
        return false
    }

    private var creditLimitInvalid: Bool {
        guard kind == .credit, !isPrivacyRedacted else { return false }
        let cleaned = creditLimitText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        return MoneyMath.parseAmount(cleaned) == nil
    }

    public var body: some View {
        NavigationStack {
            Form {
                if isPrivacyRedacted {
                    Section {
                        Button {
                            Haptics.selection()
                            revealedSensitive = true
                            populateSensitiveFields()
                        } label: {
                            Label("隐私模式已隐藏原金额，点击显示", systemImage: "eye.slash.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.warningColor)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section("基本信息") {
                    TextField("账户名称（例如 工资卡、支付宝）", text: $name)
                    TextField("银行或平台（可选）", text: $bank)
                    LabeledContent("卡号尾号") {
                        TextField("4 位（可选）", text: $tail)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("账户类型", selection: $kind) {
                        ForEach(AccountKind.allCases, id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                }

                if kind != .credit {
                    Section {
                        Toggle("这张卡里的钱用于日常消费", isOn: $daily)
                    } footer: {
                        Text(daily ? "自动模式下计入可花金额。手动选择日常账户时，以发薪设置为准。" : "标为专用储蓄卡。自动排除在日常可花之外，仍计入总资产和专用储蓄目标。")
                    }
                }
                Section {
                    LabeledContent("期初余额（元）") {
                        TextField(isPrivacyRedacted ? "已隐藏" : "0，负债填负数", text: $initialBalanceText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .disabled(isPrivacyRedacted)
                    }
                    if initialBalanceInvalid {
                        Text("期初余额格式无效，请输入数字（可带负号）或留空")
                            .font(.caption)
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                } header: {
                    Text("期初余额")
                } footer: {
                    Text("账户当前余额 = 期初余额 + 历史所有计入流水的净变动，无需再靠手记平账来凑余额。")
                }

                if kind == .credit {
                    Section {
                        LabeledContent("信用额度（元）") {
                            TextField(isPrivacyRedacted ? "已隐藏" : "可选", text: $creditLimitText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .disabled(isPrivacyRedacted)
                        }
                        if creditLimitInvalid {
                            Text("信用额度格式无效，请输入大于 0 的数字或留空")
                                .font(.caption)
                                .foregroundStyle(AppTheme.expenseColor)
                        }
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
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 10) {
                        ForEach(AppTheme.accountSwatches, id: \.hex) { swatch in
                            let isSelected = tint.lowercased() == swatch.hex.lowercased()
                            Button {
                                Haptics.selection()
                                tint = swatch.hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: swatch.hex))
                                        .frame(width: 34, height: 34)
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.onHexForeground(swatch.hex))
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(swatch.name)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "新账户" : "编辑账户")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let existing { daily = existing.savingsOnly != true }
                if !isPrivacyRedacted {
                    populateSensitiveFields()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || initialBalanceInvalid || creditLimitInvalid)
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
        let initBal: Double?
        let parsedLimit: Double?
        if isPrivacyRedacted {
            initBal = existing?.initialBalance
            parsedLimit = kind == .credit ? existing?.creditLimit : nil
        } else {
            let rawInitBal = Double(initialBalanceText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
            initBal = rawInitBal.flatMap { $0.isFinite ? MoneyMath.round2($0) : nil }
            let rawLimit = Double(creditLimitText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
            parsedLimit = kind == .credit ? rawLimit.flatMap { $0.isFinite ? $0 : nil } : nil
        }
        var model = Account(
            id: existing?.id ?? ("ac-" + UUID().uuidString.prefix(8).lowercased()),
            name: trimmedName,
            bank: bank.trimmingCharacters(in: .whitespacesAndNewlines),
            tail: String(tail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8)),
            tint: tint,
            initialBalance: initBal,
            kind: kind,
            archived: existing?.archived,
            creditLimit: parsedLimit,
            statementDay: (kind == .credit && statementDay > 0) ? statementDay : nil,
            dueDay: (kind == .credit && dueDay > 0) ? dueDay : nil
        )
        model.savingsOnly = kind == .credit ? nil : !daily
        appState.upsertAccount(model)
        let purposeChanged = existing == nil || existing?.effectiveKind != kind || (existing?.savingsOnly == true) != !daily
        if purposeChanged && (appState.document.plan.useCustomAccounts || !appState.document.plan.accounts.isEmpty) {
            appState.changePlan { p in
                if kind != .credit && daily {
                    if !p.accounts.contains(model.id) { p.accounts.append(model.id) }
                } else if kind != .credit || existing?.effectiveKind != .credit {
                    p.accounts.removeAll { $0 == model.id }
                }
                p.useCustomAccounts = true
            }
        }
        dismiss()
    }
}
