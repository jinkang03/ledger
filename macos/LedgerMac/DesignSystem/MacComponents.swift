import SwiftUI

// MARK: - Animated Money Text

public struct MoneyText: View {
    public let amount: Double
    public var signed: Bool = false
    public var hidden: Bool = false
    public var size: CGFloat = 24
    public var weight: Font.Weight = .semibold
    public var color: Color = .primary

    public init(
        _ amount: Double,
        signed: Bool = false,
        hidden: Bool = false,
        size: CGFloat = 24,
        weight: Font.Weight = .semibold,
        color: Color = .primary
    ) {
        self.amount = amount
        self.signed = signed
        self.hidden = hidden
        self.size = size
        self.weight = weight
        self.color = color
    }

    public var body: some View {
        Text(MoneyMath.format(amount, signed: signed, hidden: hidden))
            .font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .contentTransition(.numericText(value: hidden ? 0 : amount))
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: amount)
            .animation(.easeInOut(duration: 0.18), value: hidden)
    }
}

// MARK: - Delta Pill Badge

public struct DeltaBadge: View {
    public let delta: PeriodDelta
    public var prefix: String = ""

    public init(_ delta: PeriodDelta, prefix: String = "") {
        self.delta = delta
        self.prefix = prefix
    }

    public var body: some View {
        let fg: Color = delta.direction == .flat
            ? .secondary
            : (delta.isFavorable ? AppTheme.incomeColor : AppTheme.expenseColor)
        let bg: Color = delta.direction == .flat
            ? Color.secondary.opacity(0.12)
            : fg.opacity(0.14)
        let symbol: String = switch delta.direction {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .flat: "minus"
        }

        HStack(spacing: 3) {
            if !prefix.isEmpty { Text(prefix) }
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
            Text(delta.text)
                .monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(fg)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(bg, in: Capsule())
    }
}

// MARK: - Desktop Period Picker Bar

public struct MacPeriodPickerBar: View {
    @Binding public var year: Int
    @Binding public var month: Int
    public let availableYears: [Int]

    public init(year: Binding<Int>, month: Binding<Int>, availableYears: [Int]) {
        self._year = year
        self._month = month
        self.availableYears = availableYears
    }

    private var periodTitle: String {
        month == 0 ? "\(String(year))年 · 全年" : "\(String(year))年\(month)月"
    }

    public var body: some View {
        HStack(spacing: 8) {
            Button {
                stepPeriod(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .adaptiveGlassCircle()
            .help("上一周期 (⌘[)")

            Menu {
                Section("年份") {
                    ForEach(availableYears, id: \.self) { y in
                        Button {
                            year = y
                        } label: {
                            if y == year { Label("\(String(y))年", systemImage: "checkmark") }
                            else { Text("\(String(y))年") }
                        }
                    }
                }
                Section("月份") {
                    Button {
                        month = 0
                    } label: {
                        if month == 0 { Label("全年汇总", systemImage: "checkmark") }
                        else { Text("全年汇总") }
                    }
                    ForEach(1...12, id: \.self) { m in
                        Button {
                            month = m
                        } label: {
                            if month == m { Label("\(m)月", systemImage: "checkmark") }
                            else { Text("\(m)月") }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(periodTitle)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
            }
            .menuStyle(.borderlessButton)
            .adaptiveGlassCapsule()

            Button {
                stepPeriod(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .adaptiveGlassCircle()
            .help("下一周期 (⌘])")

            if !isCurrentMonth {
                Button("本月") {
                    let now = Date()
                    year = Calendar.current.component(.year, from: now)
                    month = Calendar.current.component(.month, from: now)
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .adaptiveGlassCapsule()
            }
        }
    }

    private var isCurrentMonth: Bool {
        let now = Date()
        return year == Calendar.current.component(.year, from: now)
            && month == Calendar.current.component(.month, from: now)
    }

    private func stepPeriod(by delta: Int) {
        if month == 0 {
            year += delta
        } else {
            let total = year * 12 + (month - 1) + delta
            year = total / 12
            month = (total % 12) + 1
            if month <= 0 {
                year -= 1
                month += 12
            }
        }
    }
}

// MARK: - Transaction Row

public struct MacTransactionRowView: View {
    public let transaction: Transaction
    public let accountName: String
    public let toAccountName: String?
    public let accountTint: String
    public let hideAmounts: Bool
    public let customStyles: [String: CategoryStyle]
    public let showDateBadge: Bool

    public init(
        transaction: Transaction,
        accountName: String,
        toAccountName: String? = nil,
        accountTint: String = "#007aff",
        hideAmounts: Bool = false,
        customStyles: [String: CategoryStyle] = [:],
        showDateBadge: Bool = false
    ) {
        self.transaction = transaction
        self.accountName = accountName
        self.toAccountName = toAccountName
        self.accountTint = accountTint
        self.hideAmounts = hideAmounts
        self.customStyles = customStyles
        self.showDateBadge = showDateBadge
    }

    private var visual: CategoryVisual {
        CategoryVisuals.resolve(category: transaction.category, type: transaction.type, customStyles: customStyles)
    }

    private var amountPrefix: String {
        switch transaction.type {
        case .income: return "+"
        case .expense: return "−"
        case .transfer: return ""
        }
    }

    public var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [visual.color.opacity(0.22), visual.color.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                    .overlay(Circle().strokeBorder(visual.color.opacity(0.22), lineWidth: 0.75))
                Image(systemName: visual.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(visual.color)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(transaction.type == .transfer ? "\(accountName) → \(toAccountName ?? "账户")" : transaction.category)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)

                    if transaction.isPing {
                        Text("平账")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                    if !transaction.include {
                        Text("不计入")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.warningColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.warningColor.opacity(0.14), in: Capsule())
                    }
                    if transaction.isReimbursePending {
                        Text("待报销")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    } else if transaction.isReimbursed {
                        Text("已报销")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.incomeColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.incomeColor.opacity(0.14), in: Capsule())
                    } else if let refAmt = transaction.reimbursedAmount, refAmt > 0, transaction.type == .expense {
                        Text("已退 \(MoneyMath.format(refAmt, hidden: hideAmounts))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.14), in: Capsule())
                    }
                    if let offsetCat = transaction.offsetExpenseCategory, transaction.isExpenseOffset {
                        Text("冲抵·\(offsetCat)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.14), in: Capsule())
                    }
                }

                HStack(spacing: 5) {
                    if showDateBadge {
                        Text(shortDateLabel)
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    Circle()
                        .fill(Color(hex: accountTint))
                        .frame(width: 6, height: 6)
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 12)

            Text(hideAmounts ? "¥••••" : "\(amountPrefix)\(MoneyMath.format(transaction.amount))")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(transaction.include ? (transaction.isExpenseOffset ? Color.teal : AppTheme.color(for: transaction.type)) : .secondary)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
        .opacity(transaction.include ? 1.0 : 0.72)
    }

    private var shortDateLabel: String {
        if let (_, m, d) = LedgerDate.components(of: transaction.date) {
            return String(format: "%02d-%02d", m, d)
        }
        return transaction.date
    }

    private var subtitleText: String {
        let base = transaction.type == .transfer ? transaction.category : accountName
        return transaction.note.isEmpty ? base : "\(base) · \(transaction.note)"
    }
}

// MARK: - Toast & Empty Onboarding

public struct ToastMessage: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public let text: String
    public let isError: Bool
    public let canUndo: Bool
    public let jumpToYear: Int?
    public let jumpToMonth: Int?

    public init(text: String, isError: Bool = false, canUndo: Bool = false, jumpToYear: Int? = nil, jumpToMonth: Int? = nil) {
        self.text = text
        self.isError = isError
        self.canUndo = canUndo
        self.jumpToYear = jumpToYear
        self.jumpToMonth = jumpToMonth
    }
}

public struct MacToastBanner: View {
    public let toast: ToastMessage
    public let onUndo: () -> Void
    public let onJump: (Int, Int) -> Void

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? AppTheme.expenseColor : AppTheme.incomeColor)

            Text(toast.text)
                .font(.subheadline.weight(.medium))

            if toast.canUndo {
                Button("撤销 (⌘Z)") { onUndo() }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.accentColor)
            } else if let y = toast.jumpToYear, let m = toast.jumpToMonth {
                Button("查看") { onJump(y, m) }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .adaptiveGlassCapsule()
        .shadow(color: .black.opacity(0.14), radius: 14, x: 0, y: 6)
    }
}

public struct EmptyMacOnboardingCard: View {
    public let onImportFile: () -> Void
    public let onSyncIPhone: () -> Void
    public let onAddAccount: () -> Void
    public let onQuickRecord: () -> Void

    public var body: some View {
        MacCard(padding: 26) {
            HStack(spacing: 24) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 64, height: 64)
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("空白账本已就绪")
                        .font(.title2.weight(.bold))
                    Text("直接把 ledger.json 或 .xlsx 文件拖进窗口即可导入，也可以点击右侧按钮从文件选择，或通过 Wi-Fi 直接从你的 iPhone 拉取同步。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Button { onImportFile() } label: {
                            Label("导入 JSON / Excel", systemImage: "doc.badge.plus")
                        }
                        .adaptivePrimaryButtonStyle()

                        Button { onSyncIPhone() } label: {
                            Label("连接 iPhone 同步", systemImage: "iphone.and.arrow.right.inward")
                        }
                        .adaptiveSecondaryButtonStyle()

                        Button { onAddAccount() } label: {
                            Label("新建账户", systemImage: "creditcard")
                        }
                        .adaptiveSecondaryButtonStyle()

                        Button { onQuickRecord() } label: {
                            Label("记一笔 (⌘N)", systemImage: "plus")
                        }
                        .adaptiveSecondaryButtonStyle()
                    }
                    .padding(.top, 4)
                }
            }
        }
    }
}
