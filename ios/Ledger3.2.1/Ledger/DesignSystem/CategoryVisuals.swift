import SwiftUI

public struct CategoryVisual: Sendable, Equatable {
    public let icon: String
    public let hex: String

    public init(icon: String, hex: String) {
        self.icon = icon
        self.hex = hex
    }

    public var color: Color { Color(hex: hex) }

    public var onFillForeground: Color { Color.onHexForeground(hex) }

    public func displayColor(for scheme: ColorScheme) -> Color {
        if scheme == .dark && hex.lowercased() == "#636366" {
            return Color(hex: "#98989d")
        }
        return color
    }
}

/// Curated category icon & color identity system (shared across iOS & macOS).
/// Respects user customizations in `document.categoryStyles`, falling back to
/// smart semantic defaults so every category is recognizable at a glance.
public enum CategoryVisuals {

    public static let iconChoices: [String] = [
        "fork.knife", "cup.and.saucer.fill", "cart.fill", "bag.fill",
        "car.fill", "fuelpump.fill", "tram.fill", "airplane",
        "house.fill", "building.columns.fill", "lightbulb.fill", "wifi",
        "gamecontroller.fill", "film.fill", "music.note", "figure.run",
        "cross.case.fill", "pills.fill", "book.fill", "graduationcap.fill",
        "gift.fill", "heart.fill", "pawprint.fill", "wrench.and.screwdriver.fill",
        "banknote.fill", "briefcase.fill", "chart.line.uptrend.xyaxis", "building.2.fill",
        "sparkles", "creditcard.fill", "scale.3d", "ellipsis.circle.fill"
    ]

    public static let colorChoices: [String] = [
        "#ff9500", "#ff3b30", "#ff2d55", "#af52de",
        "#5856d6", "#007aff", "#32ade6", "#00c7be",
        "#34c759", "#a2845e", "#636366"
    ]

    public static func styleKey(category: String, type: TransactionType) -> String {
        "\(type.rawValue):\(category)"
    }

    public static func resolve(
        category: String,
        type: TransactionType,
        customStyles: [String: CategoryStyle] = [:]
    ) -> CategoryVisual {
        if type == .transfer {
            if category.contains("还") {
                return CategoryVisual(icon: "creditcard.and.123", hex: "#5856d6")
            }
            if category.contains("储蓄") {
                return CategoryVisual(icon: "arrow.triangle.swap", hex: "#00c7be")
            }
            return CategoryVisual(icon: "arrow.left.arrow.right", hex: "#5856d6")
        }

        if let custom = customStyles[styleKey(category: category, type: type)] ?? customStyles[category],
           !custom.icon.isEmpty, !custom.tint.isEmpty {
            return CategoryVisual(icon: custom.icon, hex: custom.tint)
        }

        let c = category.trimmingCharacters(in: .whitespacesAndNewlines)
        if c == "平帐" || c == "平账" {
            return CategoryVisual(icon: "scale.3d", hex: "#636366")
        }

        if type == .income {
            if c.contains("工资") || c.contains("薪") { return CategoryVisual(icon: "banknote.fill", hex: "#28a745") }
            if c.contains("奖") || c.contains("绩效") { return CategoryVisual(icon: "gift.fill", hex: "#ff9500") }
            if c.contains("兼职") || c.contains("副业") { return CategoryVisual(icon: "briefcase.fill", hex: "#007aff") }
            if c.contains("投资") || c.contains("理财") || c.contains("收益") { return CategoryVisual(icon: "chart.line.uptrend.xyaxis", hex: "#00c7be") }
            if c.contains("公积金") { return CategoryVisual(icon: "building.2.fill", hex: "#32ade6") }
            return CategoryVisual(icon: "plus.circle.fill", hex: "#34c759")
        }

        // Expense semantic matching
        if c.contains("餐") || c.contains("饭") || c.contains("食") || c.contains("吃") { return CategoryVisual(icon: "fork.knife", hex: "#ff9500") }
        if c.contains("咖啡") || c.contains("饮") || c.contains("茶") { return CategoryVisual(icon: "cup.and.saucer.fill", hex: "#a2845e") }
        if c.contains("油") { return CategoryVisual(icon: "fuelpump.fill", hex: "#ff9500") }
        if c.contains("车") || c.contains("交通") || c.contains("出行") { return CategoryVisual(icon: "car.fill", hex: "#007aff") }
        if c.contains("日常") { return CategoryVisual(icon: "cart.fill", hex: "#32ade6") }
        if c.contains("生活") { return CategoryVisual(icon: "house.fill", hex: "#00c7be") }
        if c.contains("购") || c.contains("买") || c.contains("服饰") { return CategoryVisual(icon: "bag.fill", hex: "#ff2d55") }
        if c.contains("月供") || c.contains("房") || c.contains("贷") { return CategoryVisual(icon: "building.columns.fill", hex: "#5856d6") }
        if c.contains("娱") || c.contains("游") || c.contains("玩") { return CategoryVisual(icon: "gamecontroller.fill", hex: "#af52de") }
        if c.contains("医") || c.contains("药") || c.contains("健") { return CategoryVisual(icon: "cross.case.fill", hex: "#ff3b30") }
        if c.contains("学") || c.contains("书") || c.contains("教") { return CategoryVisual(icon: "book.fill", hex: "#32ade6") }
        if c.contains("通") || c.contains("话费") || c.contains("网") { return CategoryVisual(icon: "wifi", hex: "#007aff") }
        if c.contains("宠") { return CategoryVisual(icon: "pawprint.fill", hex: "#a2845e") }
        if c.contains("旅") { return CategoryVisual(icon: "airplane", hex: "#32ade6") }
        if c.contains("人情") || c.contains("礼") { return CategoryVisual(icon: "heart.fill", hex: "#ff2d55") }

        // Deterministic pleasant fallback color based on category string
        var hash = 0
        for scalar in c.unicodeScalars { hash = (hash &* 31) &+ Int(scalar.value) }
        let hex = colorChoices[abs(hash) % colorChoices.count]
        return CategoryVisual(icon: "sparkles", hex: hex)
    }
}
