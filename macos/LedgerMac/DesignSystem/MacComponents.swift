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

// Native, non-overlapping targets. The title bar must not start a window drag on arrow presses.
struct MacPeriodPickerBar: NSViewRepresentable {
    let state: AppState
    let year: Int
    let month: Int
    let today: String
    let years: [Int]

    func makeNSView(context: Context) -> PeriodControl { PeriodControl(frame: .zero) }
    func updateNSView(_ view: PeriodControl, context: Context) { view.update(self) }
}

private final class PeriodButton: NSButton {
    private var isHovered = false
    private var tracking: NSTrackingArea?
    private let hoverLayer = CALayer()
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func layout() {
        super.layout()
        hoverLayer.frame = bounds.insetBy(dx: 2, dy: 3)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateBacking()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateBacking()
    }

    override var isEnabled: Bool {
        didSet { updateBacking() }
    }

    func updateBacking() {
        wantsLayer = true
        if hoverLayer.superlayer == nil {
            hoverLayer.cornerRadius = 6
            layer?.insertSublayer(hoverLayer, at: 0)
        }
        hoverLayer.frame = bounds.insetBy(dx: 2, dy: 3)
        if isHovered && isEnabled {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            hoverLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(dark ? 0.14 : 0.08).cgColor
        } else {
            hoverLayer.backgroundColor = NSColor.clear.cgColor
        }
    }
}

final class PeriodControl: NSView {
    private let center = PeriodButton()
    private let current = PeriodButton()
    private let divider = NSView()
    private weak var ledger: AppState?
    private var years: [Int] = []
    override var intrinsicContentSize: NSSize { NSSize(width: 236, height: 32) }
    override var mouseDownCanMoveWindow: Bool { false }
    required init?(coder: NSCoder) { nil }
    override init(frame: NSRect) {
        super.init(frame: frame)
        let arrowConfig = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        let chevronDownConfig = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
        func add(_ b: PeriodButton, _ id: String, _ label: String, x: CGFloat, w: CGFloat, action: Selector) {
            b.frame = NSRect(x: x, y: 0, width: w, height: 32)
            b.isBordered = false
            b.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
            b.identifier = .init("period." + id)
            b.toolTip = label
            b.setAccessibilityLabel(label)
            b.target = self
            b.action = action
            b.updateBacking()
            addSubview(b)
        }
        for direction in [-1, 1] {
            let button = PeriodButton()
            let back = direction < 0
            button.tag = direction
            button.image = NSImage(systemSymbolName: back ? "chevron.left" : "chevron.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(arrowConfig)
            button.imagePosition = .imageOnly
            add(button, back ? "previous" : "next", back ? "上一周期 (⌘[)" : "下一周期 (⌘])",
                x: back ? 0 : 148, w: 36, action: #selector(step(_:)))
        }
        add(center, "menu", "选择年份或月份", x: 36, w: 112, action: #selector(openMenu))
        center.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(chevronDownConfig)
        center.imagePosition = .imageTrailing

        divider.frame = NSRect(x: 187, y: 9, width: 1, height: 14)
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.separatorColor.cgColor
        addSubview(divider)

        current.title = "本月"
        add(current, "today", "回到本月", x: 192, w: 44, action: #selector(jump))
    }

    func update(_ value: MacPeriodPickerBar) {
        ledger = value.state
        years = value.years
        let text = "\(value.year)年" + (value.month == 0 ? "全年" : "\(value.month)月")
        if center.title != text {
            center.title = text
            center.setAccessibilityLabel(text + "，选择周期")
        }
        let notToday = value.year != LedgerDate.year(of: value.today) || value.month != LedgerDate.month(of: value.today)
        current.isEnabled = notToday
        current.alphaValue = notToday ? 1.0 : 0.42
        divider.layer?.backgroundColor = NSColor.separatorColor.cgColor
    }

    @objc private func step(_ button: NSButton) { ledger?.stepPeriod(by: button.tag) }
    @objc private func jump() {
        guard let ledger else { return }
        ledger.selectedYear = LedgerDate.year(of: ledger.today)
        ledger.selectedMonth = LedgerDate.month(of: ledger.today)
        ledger.syncPeriodToFilter()
    }
    @objc private func choose(_ item: NSMenuItem) {
        guard let ledger else { return }
        if item.tag > 12 { ledger.selectedYear = item.tag }
        else { ledger.selectedMonth = item.tag }
        ledger.syncPeriodToFilter()
    }
    @objc private func openMenu() {
        guard let ledger else { return }
        let menu = NSMenu()
        func option(_ title: String, value: Int, selected: Bool) {
            let item = menu.addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = selected ? .on : .off
        }
        for y in years { option("\(y)年", value: y, selected: y == ledger.selectedYear) }
        menu.addItem(.separator())
        for m in 0...12 { option(m == 0 ? "全年汇总" : "\(m)月", value: m, selected: m == ledger.selectedMonth) }
        menu.popUp(positioning: nil, at: NSPoint(x: center.frame.minX, y: -4), in: self)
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
                            .foregroundStyle(AppTheme.warningColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.warningColor.opacity(0.15), in: Capsule())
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
                            .foregroundStyle(AppTheme.refundColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.refundColor.opacity(0.14), in: Capsule())
                    }
                    if let offsetCat = transaction.offsetExpenseCategory, transaction.isExpenseOffset {
                        Text("冲抵·\(offsetCat)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.refundColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.refundColor.opacity(0.14), in: Capsule())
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
                .foregroundStyle(transaction.include ? (transaction.isExpenseOffset ? AppTheme.refundColor : AppTheme.color(for: transaction.type)) : .secondary)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .macHoverHighlight(cornerRadius: 10)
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
    @Environment(MacAppState.self) private var appState: MacAppState?
    @Environment(\.colorScheme) private var colorScheme
    public let toast: ToastMessage
    public let onUndo: () -> Void
    public let onJump: (Int, Int) -> Void

    private var accent: Color {
        appState?.accentColor(for: colorScheme) ?? Color(nsColor: .controlAccentColor)
    }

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
                    .foregroundStyle(accent)
            } else if let y = toast.jumpToYear, let m = toast.jumpToMonth {
                Button("查看") { onJump(y, m) }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .adaptiveGlassCapsule()
    }
}

public struct EmptyMacOnboardingCard: View {
    @Environment(MacAppState.self) private var appState: MacAppState?
    @Environment(\.colorScheme) private var colorScheme
    public let onImportFile: () -> Void
    public let onSyncIPhone: () -> Void
    public let onAddAccount: () -> Void
    public let onQuickRecord: () -> Void

    private var accent: Color {
        appState?.accentColor(for: colorScheme) ?? Color(nsColor: .controlAccentColor)
    }

    public var body: some View {
        MacCard(padding: 24) {
            HStack(alignment: .top, spacing: 20) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(accent.opacity(0.14))
                        .frame(width: 58, height: 58)
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("空白账本已就绪")
                        .font(.title3.weight(.bold))
                    Text("直接把 ledger.json 或 .xlsx 文件拖进窗口即可导入，也可以从文件选择，或通过 Wi-Fi 直接从你的 iPhone 拉取同步。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            onboardingButtons
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
                            onboardingButtons
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    @ViewBuilder
    private var onboardingButtons: some View {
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
}
