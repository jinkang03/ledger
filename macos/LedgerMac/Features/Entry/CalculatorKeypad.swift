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
        let next: String
        switch key {
        case "C":
            return ""
        case "⌫":
            return String(current.dropLast())
        case "+", "-":
            guard !current.isEmpty else { return current }
            if let last = current.last, last == "+" || last == "-" || last == "." {
                next = String(current.dropLast()) + key
            } else {
                next = current + key
            }
        case ".":
            // Only allow one decimal point per numeric segment.
            let lastSegment = current.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "+" || $0 == "-" }).last.map(String.init) ?? ""
            if lastSegment.contains(".") { return current }
            next = lastSegment.isEmpty ? current + "0." : current + "."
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
            if lastSegment == "0" && key != "." {
                next = String(current.dropLast()) + key
            } else {
                next = current + key
            }
        }
        return next.utf8.count <= 256 ? next : current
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
        if key == "SUBMIT" {
            let canEvaluate = needsEvaluate && KeypadExpressionEngine.evaluate(expression) != nil
            let isButtonEnabled = needsEvaluate ? canEvaluate : canSubmit
            Button {
                if needsEvaluate {
                    MacFeedback.medium()
                    if let val = KeypadExpressionEngine.evaluate(expression) {
                        expression = formatForInput(val)
                    }
                } else {
                    onSubmit()
                }
            } label: {
                Text(needsEvaluate ? "=" : confirmTitle)
                    .font(.system(size: needsEvaluate ? 24 : 16, weight: .bold, design: .rounded))
                    .foregroundStyle(isButtonEnabled ? AppTheme.onSemanticFillForeground(for: colorScheme) : (colorScheme == .dark ? Color.white.opacity(0.65) : Color.white.opacity(0.92)))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(needsEvaluate
                                  ? (canEvaluate ? AppTheme.warningColor : AppTheme.warningColor.opacity(0.4))
                                  : (canSubmit ? accentColor : accentColor.opacity(0.4)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75)
                            )
                    )
                    .shadow(color: (needsEvaluate ? AppTheme.warningColor : accentColor).opacity(isButtonEnabled ? 0.22 : 0), radius: 4, x: 0, y: 1.5)
            }
            .buttonStyle(.plain)
            .disabled(!isButtonEnabled)
        } else {
            let isOperator = key == "+" || key == "-" || key == "⌫" || key == "C"
            Button {
                MacFeedback.light()
                expression = KeypadExpressionEngine.append(key, to: expression)
            } label: {
                Group {
                    if key == "⌫" {
                        Image(systemName: "delete.left.fill")
                            .font(.system(size: 17, weight: .medium))
                    } else if key == "C" {
                        Text("清空")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    } else if key == "-" {
                        Text("−")
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                    } else {
                        Text(key)
                            .font(.system(size: 21, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(isOperator ? .secondary : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            isOperator
                                ? (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                                : (colorScheme == .dark ? Color.white.opacity(0.06) : Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10), lineWidth: 0.75)
                        )
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.045), radius: 2, x: 0, y: 1)
            }
            .buttonStyle(.plain)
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
