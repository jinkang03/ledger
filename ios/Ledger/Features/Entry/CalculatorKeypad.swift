import SwiftUI

public enum KeypadExpressionEngine {
    /// Evaluates simple addition/subtraction expressions like "48+15.5-3" accurately using cents.
    public static func evaluate(_ expr: String) -> Double? {
        let cleaned = expr
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }

        var totalCents: Int64 = 0
        var sign: Int64 = 1
        var currentToken = ""
        var hasNumber = false

        func flushToken() -> Bool {
            guard !currentToken.isEmpty else { return true }
            guard let val = Double(currentToken), val.isFinite else { return false }
            totalCents += sign * MoneyMath.toCents(val)
            currentToken = ""
            hasNumber = true
            return true
        }

        for ch in cleaned {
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
        return trimmed.dropFirst().contains(where: { $0 == "+" || $0 == "-" || $0 == "−" })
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
                return String(current.dropLast()) + key
            }
            return current + key
        case ".":
            // Only allow one decimal point per numeric segment.
            let lastSegment = current.split(whereSeparator: { $0 == "+" || $0 == "-" }).last.map(String.init) ?? ""
            if lastSegment.contains(".") { return current }
            if lastSegment.isEmpty { return current + "0." }
            return current + "."
        default:
            // Digit 0-9: cap fractional digits to 2.
            let lastSegment = current.split(whereSeparator: { $0 == "+" || $0 == "-" }).last.map(String.init) ?? ""
            if let dotIdx = lastSegment.firstIndex(of: ".") {
                let fracCount = lastSegment.distance(from: lastSegment.index(after: dotIdx), to: lastSegment.endIndex)
                if fracCount >= 2 { return current }
            }
            if lastSegment.count >= 10 { return current }
            if lastSegment == "0" && key != "." {
                return String(current.dropLast()) + key
            }
            return current + key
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
        if key == "SUBMIT" {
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
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(needsEvaluate ? Color.orange : (canSubmit ? accentColor : accentColor.opacity(0.4)))
                    )
            }
            .buttonStyle(.plain)
            .disabled(!needsEvaluate && !canSubmit)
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
            }
            .buttonStyle(.plain)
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
