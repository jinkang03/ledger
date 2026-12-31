import SwiftUI

public struct AllocationEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existing: Allocation?
    private let targetHint: String?
    @State private var amountText: String
    @State private var date: Date
    @State private var source: String
    @State private var fromAccountId: String
    @State private var toAccountId: String
    @State private var note: String
    @State private var deleting = false
    @State private var validation = ""
    @State private var revealedSensitive = false
    @State private var populatedSensitive = false

    private var isPrivacyRedacted: Bool {
        existing != nil && appState.hideAmounts && !revealedSensitive
    }

    private var resolvedAmount: Double? {
        isPrivacyRedacted ? existing?.amount : MoneyMath.parseAmount(amountText)
    }

    private var linked: Bool {
        guard let existing else { return false }
        return appState.document.transactions.contains { $0.sourceAllocation == existing.id }
    }

    public init(existing: Allocation?, defaultYear: Int? = nil, defaultMonth: Int? = nil) {
        self.existing = existing
        _amountText = State(initialValue: "")

        let initialDate: Date
        var hint: String? = nil
        let now = Date()
        let cal = Calendar.current
        let nowY = cal.component(.year, from: now)
        let nowM = cal.component(.month, from: now)
        if let existing, let parsed = LedgerDate.date(from: existing.date) {
            initialDate = parsed
        } else if let y = defaultYear, let m = defaultMonth, y > 0, m > 0 {
            if y == nowY && m == nowM {
                initialDate = now
            } else {
                let day = min(15, LedgerDate.daysInMonth(year: y, month: m, calendar: cal))
                let iso = String(format: "%04d-%02d-%02d", y, m, day)
                initialDate = LedgerDate.date(from: iso, calendar: cal) ?? now
                hint = "默认已定位到当前查看的 \(String(y))年\(m)月，可自由调整具体日期补记。"
            }
        } else if let y = defaultYear, y > 0, y != nowY {
            let iso = String(format: "%04d-12-15", y)
            initialDate = LedgerDate.date(from: iso, calendar: cal) ?? now
            hint = "默认已定位到 \(String(y))年，可自由调整具体月份与日期补记。"
        } else {
            initialDate = now
        }
        self.targetHint = hint
        _date = State(initialValue: initialDate)
        _source = State(initialValue: existing?.source ?? "工资")
        _fromAccountId = State(initialValue: existing?.fromAccountId ?? "")
        _toAccountId = State(initialValue: existing?.toAccountId ?? "")
        _note = State(initialValue: existing?.note ?? "")
    }

    private func populateSensitiveAmount() {
        guard !populatedSensitive, let existing else { return }
        populatedSensitive = true
        let cents = MoneyMath.toCents(existing.amount)
        amountText = cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", existing.amount)
    }

    public var body: some View {
        let rawSources = ["工资", "绩效", "奖金", "储蓄", "其他"] + appState.document.incomeCategories + (source.isEmpty ? [] : [source])
        var seenSources = Set<String>()
        let sources = rawSources.filter { !$0.isEmpty && seenSources.insert($0).inserted }
        let activeAccounts = appState.document.activeAccounts
        let pickerAccounts: [Account] = {
            var list = activeAccounts
            for id in [fromAccountId, toAccountId] where !id.isEmpty && !list.contains(where: { $0.id == id }) {
                if let archived = appState.document.account(by: id) { list.append(archived) }
            }
            return list
        }()

        NavigationStack {
            Form {
                if isPrivacyRedacted {
                    Section {
                        Button {
                            Haptics.selection()
                            revealedSensitive = true
                            populateSensitiveAmount()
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

                Section {
                    if isPrivacyRedacted {
                        Text("¥••••")
                            .font(.title.bold())
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("金额已隐藏")
                    } else {
                        TextField("分配金额", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title.bold())
                            .fontDesign(.rounded)
                            .monospacedDigit()
                    }
                    DatePicker("日期（支持补记往月）", selection: $date, displayedComponents: .date)
                } footer: {
                    Text(targetHint ?? "资金分配用于记录收入打算划往哪张卡，不直接修改账户余额，随时可回溯往月补记。")
                }

                Section("来源与去向") {
                    Picker("资金来源", selection: $source) {
                        ForEach(sources, id: \.self) { src in
                            Text(src).tag(src)
                        }
                    }

                    Picker("来源账户", selection: $fromAccountId) {
                        ForEach(pickerAccounts) { acc in
                            Text(acc.isArchived ? "\(acc.name)(已归档)" : acc.name).tag(acc.id)
                        }
                    }

                    Picker("去向账户", selection: $toAccountId) {
                        ForEach(pickerAccounts) { acc in
                            Text(acc.isArchived ? "\(acc.name)(已归档)" : acc.name).tag(acc.id)
                        }
                    }

                    TextField("备注（例如 车贷、储蓄、日常花销）", text: $note)
                }

                if linked {
                    Section {
                        Text("已有实际转账。修改金额或账户前，请到「分配收入 → 计划与实记」解除关联。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if existing != nil {
                    Section {
                        Button("删除此条分配", role: .destructive) { deleting = true }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .confirmationDialog("删除这条分配计划？已关联的转账会保留。", isPresented: $deleting, titleVisibility: .visible) {
                Button("删除计划", role: .destructive) {
                    if let existing, appState.deleteAllocation(id: existing.id) { dismiss() }
                    else { validation = appState.toast?.text ?? "计划已变动，请重新核对" }
                }
            }
            .alert("请核对分配", isPresented: Binding(get: { !validation.isEmpty }, set: { if !$0 { validation = "" } })) {
                Button("知道了") { validation = "" }
            } message: { Text(validation) }
            .navigationTitle(existing == nil ? "记一笔资金分配" : "编辑资金分配")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if fromAccountId.isEmpty { fromAccountId = activeAccounts.first?.id ?? "" }
                if toAccountId.isEmpty { toAccountId = activeAccounts.dropFirst().first?.id ?? activeAccounts.first?.id ?? "" }
                if !isPrivacyRedacted {
                    populateSensitiveAmount()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(resolvedAmount == nil || fromAccountId.isEmpty || toAccountId.isEmpty)
                }
            }
        }
    }

    private func save() {
        guard let amount = resolvedAmount, !fromAccountId.isEmpty, !toAccountId.isEmpty else { return }
        let al = Allocation(
            id: existing?.id ?? ("al-" + UUID().uuidString.lowercased()),
            date: LedgerDate.isoString(from: date),
            source: source,
            fromAccountId: fromAccountId,
            toAccountId: toAccountId,
            amount: amount,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: existing?.createdAt ?? Date().timeIntervalSince1970
        )
        if appState.upsertAllocation(al) { dismiss() }
        else { validation = appState.toast?.text ?? "请核对分配金额与账户" }
    }
}
