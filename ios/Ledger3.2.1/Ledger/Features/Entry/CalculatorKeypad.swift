import SwiftUI

public enum KeypadExpressionEngine {
    /// Evaluates simple addition/subtraction expressions like "48+15.5-3" accurately using cents.
    public static func evaluate(_ expr: String) -> Double? {
        guard expr.utf8.count <= 256 else { return nil }
        let cleaned = expr
            .replacingOccurrences(of: "＋", with: "+")
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty, cleaned.last != "+", cleaned.last != "-" else { return nil }

        var totalCents: Int64 = 0
        var sign: Int64 = 1
        var currentToken = ""
        var hasNumber = false

        func flushToken() -> Bool {
            guard !currentToken.isEmpty,
                  (currentToken.split(separator: ".", omittingEmptySubsequences: false).last?.count ?? 0) <= 2 || !currentToken.contains(".") else { return false }
            guard let val = Double(currentToken), val.isFinite, val <= 999_999_999.99 else { return false }
            totalCents += sign * MoneyMath.toCents(val)
            currentToken = ""
            hasNumber = true
            return true
        }

        for (offset, ch) in cleaned.enumerated() {
            if offset == 0, ch == "-" || ch == "+" {
                sign = ch == "-" ? -1 : 1
                continue
            }
            if ch == "+" {
                guard flushToken() else { return nil }
                sign = 1
            } else if ch == "-" {
                guard flushToken() else { return nil }
                sign = -1
            } else if ch.isNumber || ch == "." {
                currentToken.append(ch)
            } else {
                return nil
            }
        }
        guard flushToken(), hasNumber else { return nil }
        let result = MoneyMath.fromCents(totalCents)
        guard result > 0, result <= 999_999_999.99 else { return nil }
        return result
    }

    public static func hasOperator(_ expr: String) -> Bool {
        let trimmed = expr.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 1 else { return false }
        return trimmed.dropFirst().contains(where: { $0 == "+" || $0 == "-" || $0 == "−" || $0 == "＋" || $0 == "－" })
    }

    public static func append(_ key: String, to current: String) -> String {
        switch key {
        case "C":
            return ""
        case "⌫":
            return String(current.dropLast())
        case "+", "-":
            guard !current.isEmpty else { return current }
            if let last = current.last, last == "+" || last == "-" || last == "." {
                let next = String(current.dropLast()) + key
                return next.utf8.count <= 256 ? next : current
            }
            let next = current + key
            return next.utf8.count <= 256 ? next : current
        case ".":
            // Only allow one decimal point per numeric segment.
            let lastSegment = current.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "+" || $0 == "-" }).last.map(String.init) ?? ""
            if lastSegment.contains(".") { return current }
            let next = lastSegment.isEmpty ? current + "0." : current + "."
            return next.utf8.count <= 256 ? next : current
        default:
            // Digit 0-9: cap fractional digits to 2.
            let lastSegment = current.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "+" || $0 == "-" }).last.map(String.init) ?? ""
            if let dotIdx = lastSegment.firstIndex(of: ".") {
                let fracCount = lastSegment.distance(from: lastSegment.index(after: dotIdx), to: lastSegment.endIndex)
                if fracCount >= 2 { return current }
            } else if lastSegment.count >= 9 {
                return current
            }
            if lastSegment.count >= 12 { return current }
            let next = (lastSegment == "0" && key != ".") ? String(current.dropLast()) + key : current + key
            return next.utf8.count <= 256 ? next : current
        }
    }
}

public struct CalculatorKeypad: View {
    @Binding public var expression: String
    public let accentColor: Color
    public let confirmTitle: String
    public let canSubmit: Bool
    public let onSubmit: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    public init(
        expression: Binding<String>,
        accentColor: Color,
        confirmTitle: String = "记下",
        canSubmit: Bool,
        onSubmit: @escaping () -> Void
    ) {
        self._expression = expression
        self.accentColor = accentColor
        self.confirmTitle = confirmTitle
        self.canSubmit = canSubmit
        self.onSubmit = onSubmit
    }

    private var needsEvaluate: Bool {
        KeypadExpressionEngine.hasOperator(expression)
    }

    public var body: some View {
        let rows: [[String]] = [
            ["7", "8", "9", "⌫"],
            ["4", "5", "6", "+"],
            ["1", "2", "3", "-"],
            ["C", "0", ".", "SUBMIT"]
        ]

        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        keyButton(for: key)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func keyButton(for key: String) -> some View {
        let hairlineColor = Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
        let keyShadowColor = colorScheme == .dark ? Color.clear : Color.black.opacity(0.05)

        if key == "SUBMIT" {
            let canEvaluate = needsEvaluate && KeypadExpressionEngine.evaluate(expression) != nil
            let isButtonEnabled = needsEvaluate ? canEvaluate : canSubmit
            let enabledFill = needsEvaluate ? AppTheme.warningColor : accentColor
            let disabledFill = Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
            Button {
                if needsEvaluate {
                    Haptics.medium()
                    if let val = KeypadExpressionEngine.evaluate(expression) {
                        expression = formatForInput(val)
                    }
                } else {
                    onSubmit()
                }
            } label: {
                Text(needsEvaluate ? "=" : confirmTitle)
                    .font(.system(size: needsEvaluate ? 24 : 17, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(isButtonEnabled ? AppTheme.onSemanticFillForeground(for: colorScheme) : .secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(isButtonEnabled ? enabledFill : disabledFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isButtonEnabled ? Color.clear : hairlineColor, lineWidth: 0.5)
                    )
                    .shadow(color: isButtonEnabled ? keyShadowColor : .clear, radius: 1, x: 0, y: 1)
            }
            .buttonStyle(KeypadKeyButtonStyle())
            .disabled(!isButtonEnabled)
        } else {
            let isOperator = key == "+" || key == "-" || key == "⌫" || key == "C"
            Button {
                Haptics.light()
                expression = KeypadExpressionEngine.append(key, to: expression)
            } label: {
                Group {
                    if key == "⌫" {
                        Image(systemName: "delete.left.fill")
                            .font(.system(size: 18, weight: .medium))
                    } else if key == "C" {
                        Text("清空")
                            .font(.subheadline.weight(.semibold))
                    } else if key == "-" {
                        Text("−")
                            .font(.system(size: 24, weight: .medium, design: .rounded))
                    } else {
                        Text(key)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .foregroundStyle(isOperator ? .secondary : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            isOperator
                                ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                                : (colorScheme == .dark ? Color(.tertiarySystemGroupedBackground) : Color.white.opacity(0.92))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(hairlineColor, lineWidth: 0.5)
                )
                .shadow(color: keyShadowColor, radius: 1, x: 0, y: 1)
            }
            .buttonStyle(KeypadKeyButtonStyle())
            .accessibilityLabel(key == "⌫" ? "退格" : (key == "C" ? "清空" : key))
        }
    }

    private func formatForInput(_ value: Double) -> String {
        let cents = MoneyMath.toCents(value)
        if cents % 100 == 0 {
            return String(cents / 100)
        }
        return String(format: "%.2f", value).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
    }
}

private struct KeypadKeyButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.10 : 0))
                    .allowsHitTesting(false)
            )
            .scaleEffect(configuration.isPressed ? (reduceMotion ? 1.0 : 0.96) : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
