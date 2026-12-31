import SwiftUI

// MARK: - Animated Rounded Monospaced Money Text

public struct MoneyText: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var scaledSize: CGFloat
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
        self._scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    public var body: some View {
        let formatted = MoneyMath.format(amount, signed: signed, hidden: hidden)
        let effectiveSize = min(scaledSize, size * 1.45)
        Group {
            if reduceMotion {
                Text(formatted)
            } else {
                Text(formatted)
                    .contentTransition(.numericText(value: hidden ? 0 : amount))
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: amount)
                    .animation(.easeInOut(duration: 0.2), value: hidden)
            }
        }
        .font(.system(size: effectiveSize, weight: weight, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.52)
        .foregroundStyle(color)
        .accessibilityLabel(hidden ? "金额已隐藏" : formatted)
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
            if !prefix.isEmpty {
                Text(prefix)
            }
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

// MARK: - Unified Card Header Action Label

public struct CardHeaderActionLabel: View {
    public let title: String
    public let color: Color

    public init(_ title: String, color: Color) {
        self.title = title
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 3) {
            Text(title)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
        .lineLimit(1)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

// MARK: - Compact Period Selector Bar (Liquid Glass)

public struct PeriodPickerBar: View {
    @Environment(AppState.self) private var state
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
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    Haptics.selection()
                    stepPeriod(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .frame(width: 44, height: 44)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("上一周期")

                Menu {
                    Section("年份") {
                        ForEach(availableYears, id: \.self) { y in
                            Button {
                                Haptics.selection()
                                year = y
                            } label: {
                                if y == year {
                                    Label("\(String(y))年", systemImage: "checkmark")
                                } else {
                                    Text("\(String(y))年")
                                }
                            }
                        }
                    }
                    Section("月份") {
                        Button {
                            Haptics.selection()
                            month = 0
                        } label: {
                            if month == 0 {
                                Label("全年汇总", systemImage: "checkmark")
                            } else {
                                Text("全年汇总")
                            }
                        }
                        ForEach(1...12, id: \.self) { m in
                            Button {
                                Haptics.selection()
                                month = m
                            } label: {
                                if month == m {
                                    Label("\(m)月", systemImage: "checkmark")
                                } else {
                                    Text("\(m)月")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(periodTitle)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .glassEffect(.regular.interactive(), in: .capsule)

                Button {
                    Haptics.selection()
                    stepPeriod(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .frame(width: 44, height: 44)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("下一周期")

                Spacer(minLength: 0)

                if !isCurrentMonth {
                    Button {
                        Haptics.selection()
                        year = LedgerDate.year(of: state.today)
                        month = LedgerDate.month(of: state.today)
                    } label: {
                        Text("本月")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 12)
                            .frame(minWidth: 44, minHeight: 44)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
        }
    }

    private var isCurrentMonth: Bool {
        year == LedgerDate.year(of: state.today) && month == LedgerDate.month(of: state.today)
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

public struct TransactionRowView: View {
    @ScaledMetric(relativeTo: .body) private var amountFontSize: CGFloat = 16
    public let transaction: Transaction
    public let accountName: String
    public let toAccountName: String?
    public let accountTint: String
    public let hideAmounts: Bool
    public let customStyles: [String: CategoryStyle]
    public let showDateBadge: Bool
    private let future: Bool
    @Environment(\.dynamicTypeSize) private var rowSize
    @Environment(\.colorScheme) private var colorScheme

    public init(
        transaction: Transaction,
        accountName: String,
        toAccountName: String? = nil,
        accountTint: String = "#007aff",
        hideAmounts: Bool = false,
        customStyles: [String: CategoryStyle] = [:],
        showDateBadge: Bool = false,
        future: Bool = false
    ) {
        self.transaction = transaction
        self.accountName = accountName
        self.toAccountName = toAccountName
        self.accountTint = accountTint
        self.hideAmounts = hideAmounts
        self.customStyles = customStyles
        self.showDateBadge = showDateBadge
        self.future = future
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
        let stacked = rowSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if !stacked {
            let iconColor = visual.displayColor(for: colorScheme)
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: visual.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            }

            VStack(alignment: .leading, spacing: 3) {
                let titleLayout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3)) : AnyLayout(HStackLayout(spacing: 6))
                titleLayout {
                    Text(transaction.type == .transfer ? "\(accountName) → \(toAccountName ?? "账户")" : transaction.category)
                        .font(.body.weight(.semibold))
                        .lineLimit(stacked ? 3 : 1)
                        .minimumScaleFactor(0.85)

                    if let primaryBadge = primaryStatusBadge {
                        badgeCapsule(primaryBadge.text, fg: primaryBadge.fg, bg: primaryBadge.bg)
                    }
                }

                if !secondaryStatusBadges.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(secondaryStatusBadges, id: \.text) { badge in
                                badgeCapsule(badge.text, fg: badge.fg, bg: badge.bg)
                            }
                        }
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
                        .lineLimit(stacked ? 3 : 1)
                }
            }

            if !stacked { Spacer(minLength: 8) }

            Text(hideAmounts ? "¥••••" : "\(amountPrefix)\(MoneyMath.format(transaction.amount))")
                .font(.system(size: min(amountFontSize, 22), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
                .foregroundStyle(transaction.include ? (transaction.isExpenseOffset ? AppTheme.refundColor : AppTheme.color(for: transaction.type)) : .secondary)
                .accessibilityLabel(hideAmounts ? "金额已隐藏" : "\(amountPrefix)\(MoneyMath.format(transaction.amount))")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .opacity(transaction.include ? 1.0 : 0.82)
    }

    private struct RowBadge {
        let text: String
        let fg: Color
        let bg: Color
    }

    private var allStatusBadges: [RowBadge] {
        var badges: [RowBadge] = []
        if transaction.isPing {
            badges.append(RowBadge(text: "平账", fg: .secondary, bg: Color.secondary.opacity(0.14)))
        }
        if transaction.isPendingPlanned == true || future {
            badges.append(RowBadge(text: future ? "未到期" : "待确认", fg: AppTheme.transferColor, bg: AppTheme.transferColor.opacity(0.14)))
        }
        if !transaction.include {
            badges.append(RowBadge(text: "不计入", fg: AppTheme.warningColor, bg: AppTheme.warningColor.opacity(0.14)))
        } else if transaction.balanceOnly == true && !transaction.isPing {
            badges.append(RowBadge(text: "仅余额", fg: .secondary, bg: Color.secondary.opacity(0.14)))
        }
        if transaction.isReimbursePending {
            badges.append(RowBadge(text: "待报销", fg: AppTheme.warningColor, bg: AppTheme.warningColor.opacity(0.16)))
            if let refAmt = transaction.reimbursedAmount, refAmt > 0, transaction.type == .expense {
                badges.append(RowBadge(text: "已退 \(MoneyMath.format(refAmt, hidden: hideAmounts))", fg: AppTheme.refundColor, bg: AppTheme.refundColor.opacity(0.14)))
            }
        } else if transaction.isReimbursed {
            badges.append(RowBadge(text: "已报销", fg: AppTheme.incomeColor, bg: AppTheme.incomeColor.opacity(0.14)))
        } else if let refAmt = transaction.reimbursedAmount, refAmt > 0, transaction.type == .expense {
            badges.append(RowBadge(text: "已退 \(MoneyMath.format(refAmt, hidden: hideAmounts))", fg: AppTheme.refundColor, bg: AppTheme.refundColor.opacity(0.14)))
        }
        if let offsetCat = transaction.offsetExpenseCategory, transaction.isExpenseOffset {
            badges.append(RowBadge(text: "冲抵·\(offsetCat)", fg: AppTheme.refundColor, bg: AppTheme.refundColor.opacity(0.14)))
        }
        return badges
    }

    private var primaryStatusBadge: RowBadge? {
        allStatusBadges.count == 1 ? allStatusBadges.first : nil
    }

    private var secondaryStatusBadges: [RowBadge] {
        allStatusBadges.count > 1 ? allStatusBadges : []
    }

    private func badgeCapsule(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
    }

    private var shortDateLabel: String {
        if let (_, m, d) = LedgerDate.components(of: transaction.date) {
            return String(format: "%02d-%02d", m, d)
        }
        return transaction.date
    }

    private var subtitleText: String {
        let base = transaction.type == .transfer ? transaction.category : accountName
        if hideAmounts || transaction.note.isEmpty {
            return base
        }
        return "\(base) · \(transaction.note)"
    }
}

// MARK: - Empty Onboarding Card

public struct EmptyLedgerOnboardingCard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    public let onImportFile: () -> Void
    public let onAddAccount: () -> Void
    public let onQuickRecord: () -> Void

    public init(onImportFile: @escaping () -> Void, onAddAccount: @escaping () -> Void, onQuickRecord: @escaping () -> Void) {
        self.onImportFile = onImportFile
        self.onAddAccount = onAddAccount
        self.onQuickRecord = onQuickRecord
    }

    public var body: some View {
        let accent = appState.accentColor(for: colorScheme)
        LedgerCard(padding: 24) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(accent.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.title2)
                        .foregroundStyle(accent)
                }

                Text("空白账本已就绪")
                    .font(.title2.weight(.bold))

                Text("你可以直接导入已有的 ledger.json 或 Excel 账本文件，也可以先建一张银行卡开始全新记录。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                let secondaryRow = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 10))
                VStack(spacing: 10) {
                    Button {
                        Haptics.light()
                        onImportFile()
                    } label: {
                        Label("从文件导入 JSON / Excel", systemImage: "doc.badge.plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(appState.onAccentForeground(for: colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.glassProminent)

                    secondaryRow {
                        Button {
                            Haptics.light()
                            onAddAccount()
                        } label: {
                            Label("添加账户", systemImage: "creditcard.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.glass)

                        Button {
                            Haptics.light()
                            onQuickRecord()
                        } label: {
                            Label("记第一笔", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

// MARK: - Floating Toast / Undo Banner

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

public struct FloatingToastBanner: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    public let toast: ToastMessage
    public let onUndo: () -> Void
    public let onJump: (Int, Int) -> Void

    public var body: some View {
        let accent = appState.accentColor(for: colorScheme)
        HStack(spacing: 12) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? AppTheme.expenseColor : AppTheme.incomeColor)

            Text(toast.text)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)

            if toast.canUndo {
                Button {
                    Haptics.medium()
                    onUndo()
                } label: {
                    Text("撤销")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if let y = toast.jumpToYear, let m = toast.jumpToMonth {
                Button {
                    Haptics.selection()
                    onJump(y, m)
                } label: {
                    Text("查看")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, (toast.canUndo || toast.jumpToYear != nil) ? 4 : 12)
        .frame(minHeight: 44)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

public struct LedgerToastOverlayModifier: ViewModifier {
    @Environment(AppState.self) private var appState

    public func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = appState.toast {
                FloatingToastBanner(
                    toast: toast,
                    onUndo: { appState.performUndo() },
                    onJump: { y, m in
                        appState.selectedYear = y
                        appState.selectedMonth = m
                        appState.syncPeriodToFilter()
                        appState.toast = nil
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.toast)
    }
}

public extension View {
    func ledgerToastOverlay() -> some View {
        modifier(LedgerToastOverlayModifier())
    }
}
