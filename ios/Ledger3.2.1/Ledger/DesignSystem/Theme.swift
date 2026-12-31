import SwiftUI
import UIKit

// MARK: - Color Hex & Account Palette

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            r = 0.0; g = 0.48; b = 1.0
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    static func relativeLuminance(hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        guard cleaned.count == 6 else { return 0.20 }
        func linearize(_ c: Double) -> Double {
            c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(Double((int >> 16) & 0xFF) / 255.0)
        let g = linearize(Double((int >> 8) & 0xFF) / 255.0)
        let b = linearize(Double(int & 0xFF) / 255.0)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// High-contrast foreground color (deep charcoal on bright hues, white on dark/rich hues).
    static func onHexForeground(_ hex: String) -> Color {
        relativeLuminance(hex: hex) > 0.26 ? Color(hex: "#0b1412") : .white
    }
}

public enum AppTheme {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    public static let incomeColor = adaptive(
        light: UIColor(red: 0.08, green: 0.50, blue: 0.24, alpha: 1),
        dark: UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 1)
    )
    public static let expenseColor = adaptive(
        light: UIColor(red: 0.78, green: 0.12, blue: 0.20, alpha: 1),
        dark: UIColor(red: 1.00, green: 0.42, blue: 0.48, alpha: 1)
    )
    public static let transferColor = adaptive(
        light: UIColor(red: 0.26, green: 0.22, blue: 0.79, alpha: 1),
        dark: UIColor(red: 0.55, green: 0.58, blue: 1.00, alpha: 1)
    )
    public static let refundColor = adaptive(
        light: UIColor(red: 0.01, green: 0.39, blue: 0.41, alpha: 1),
        dark: UIColor(red: 0.32, green: 0.89, blue: 0.87, alpha: 1)
    )
    public static let warningColor = adaptive(
        light: UIColor(red: 0.71, green: 0.33, blue: 0.04, alpha: 1),
        dark: UIColor(red: 0.98, green: 0.75, blue: 0.14, alpha: 1)
    )

    public static let chartPalette: [Color] = [
        Color(hex: "#007aff"),
        Color(hex: "#34c759"),
        Color(hex: "#ff9f0a"),
        Color(hex: "#ff375f"),
        Color(hex: "#5e5ce6"),
        Color(hex: "#30b0c7"),
        Color(hex: "#af52de"),
        Color(hex: "#ac8e68"),
        Color(hex: "#8e8e93")
    ]

    public static let accountSwatches: [(name: String, hex: String)] = [
        ("晴空蓝", "#007aff"),
        ("翡翠绿", "#34c759"),
        ("琥珀橙", "#ff9f0a"),
        ("靛青紫", "#5e5ce6"),
        ("绯红粉", "#ff375f"),
        ("青碧色", "#30b0c7"),
        ("星云紫", "#af52de"),
        ("大地棕", "#ac8e68"),
        ("石墨灰", "#636366")
    ]

    public static func color(for type: TransactionType) -> Color {
        switch type {
        case .income: return incomeColor
        case .expense: return expenseColor
        case .transfer: return transferColor
        }
    }

    /// High-contrast label color on solid semantic fill buttons (income/expense/transfer/warning).
    public static func onSemanticFillForeground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(hex: "#0b1412") : .white
    }
}

// MARK: - System baseline and optional theme backgrounds

public struct AmbientBackground: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init() {}

    public var body: some View {
        ThemeBackdropView(
            config: appState.themeConfig,
            customImage: appState.customWallpaperImage,
            colorScheme: colorScheme,
            reduceTransparency: reduceTransparency
        )
        .ignoresSafeArea()
    }
}

public struct ThemeBackdropView: View {
    public let config: ThemeConfiguration
    public let customImage: UIImage?
    public let colorScheme: ColorScheme
    public let reduceTransparency: Bool

    public init(config: ThemeConfiguration, customImage: UIImage?, colorScheme: ColorScheme, reduceTransparency: Bool) {
        self.config = config
        self.customImage = customImage
        self.colorScheme = colorScheme
        self.reduceTransparency = reduceTransparency
    }

    public var body: some View {
        if reduceTransparency {
            Color(.systemGroupedBackground)
        } else {
            switch config.style {
            case .systemGlass:
                Color(uiColor: .systemGroupedBackground)
            case .defaultAura:
                defaultAuraMesh
            case .frostedWallpaper:
                frostedWallpaperBackdrop
            case .minimalPaper:
                colorScheme == .dark ? Color.black : Color(red: 0.965, green: 0.969, blue: 0.978)
            case .warmEditorial:
                warmEditorialBackdrop
            case .midnightFinance:
                midnightFinanceBackdrop
            case .pineMist:
                colorScheme == .dark ? Color(hex: "#101c19") : Color(hex: "#f3f6f4")
            }
        }
    }

    private var defaultAuraMesh: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                [0.0, 0.5], [0.5, 0.5], [1.0, 0.5],
                [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
            ],
            colors: colorScheme == .dark ? [
                Color(red: 0.06, green: 0.09, blue: 0.16), Color(red: 0.08, green: 0.12, blue: 0.20), Color(red: 0.05, green: 0.11, blue: 0.16),
                Color(red: 0.07, green: 0.09, blue: 0.14), Color(red: 0.09, green: 0.11, blue: 0.18), Color(red: 0.06, green: 0.10, blue: 0.15),
                Color(red: 0.05, green: 0.06, blue: 0.10), Color(red: 0.08, green: 0.08, blue: 0.12), Color(red: 0.06, green: 0.07, blue: 0.11)
            ] : [
                Color(red: 0.88, green: 0.93, blue: 0.99), Color(red: 0.92, green: 0.95, blue: 0.99), Color(red: 0.89, green: 0.96, blue: 0.94),
                Color(red: 0.94, green: 0.96, blue: 0.98), Color(red: 0.95, green: 0.96, blue: 0.99), Color(red: 0.93, green: 0.96, blue: 0.97),
                Color(red: 0.94, green: 0.95, blue: 0.97), Color(red: 0.97, green: 0.94, blue: 0.92), Color(red: 0.93, green: 0.95, blue: 0.98)
            ]
        )
    }

    private var frostedWallpaperBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                if config.hasCustomWallpaper, let img = customImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(config.wallpaperBlur > 0 ? 1.06 : 1.0)
                        .clipped()
                        .blur(radius: config.wallpaperBlur, opaque: true)
                } else {
                    builtinWallpaperMesh(config.builtinWallpaper)
                        .scaleEffect(1.04)
                        .clipped()
                        .blur(radius: config.wallpaperBlur * 0.45, opaque: true)
                }

                // Adaptive contrast-protecting scrim so text and charts always stay legible
                if colorScheme == .dark {
                    Color.black.opacity(min(0.75, 0.10 + config.wallpaperDim))
                } else {
                    Color.white.opacity(min(0.68, config.wallpaperDim * 0.85))
                }
            }
            .clipped()
        }
    }

    private func builtinWallpaperMesh(_ preset: BuiltinWallpaperPreset) -> some View {
        let c = preset.previewColors
        return MeshGradient(
            width: 3, height: 3,
            points: [
                [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                [0.0, 0.5], [0.5, 0.5], [1.0, 0.5],
                [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
            ],
            colors: [
                c[0], c[1], c[2],
                c[1].opacity(0.85), c[0].opacity(0.9), c[1],
                c[2], c[0].opacity(0.8), c[2].opacity(0.95)
            ]
        )
    }

    private var warmEditorialBackdrop: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(hex: "#1c1612"), Color(hex: "#14100d")]
                : [Color(hex: "#f8f3ea"), Color(hex: "#f1e8da")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var midnightFinanceBackdrop: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                [0.0, 0.5], [0.5, 0.5], [1.0, 0.5],
                [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
            ],
            colors: colorScheme == .dark ? [
                Color(hex: "#071321"), Color(hex: "#0b2239"), Color(hex: "#06252c"),
                Color(hex: "#081726"), Color(hex: "#0d1f33"), Color(hex: "#071f28"),
                Color(hex: "#050b14"), Color(hex: "#071220"), Color(hex: "#05141b")
            ] : [
                Color(hex: "#e3eef8"), Color(hex: "#d9eff4"), Color(hex: "#e2f5f2"),
                Color(hex: "#eaf1f8"), Color(hex: "#e5f0f7"), Color(hex: "#e4f2f4"),
                Color(hex: "#edf2f7"), Color(hex: "#e7eef6"), Color(hex: "#e8f2f5")
            ]
        )
    }
}

// MARK: - Theme-Aware Elevated / Frosted Card

public struct LedgerCard<Content: View>: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    private let padding: CGFloat
    private let moodTint: Color?
    private let content: Content

    public init(padding: CGFloat = 18, moodTint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.moodTint = moodTint
        self.content = content()
    }

    public var body: some View {
        ThemeCardSurface(
            config: appState.themeConfig,
            colorScheme: colorScheme,
            padding: padding,
            moodTint: moodTint
        ) {
            content
        }
    }
}

public struct ThemeCardSurface<Content: View>: View {
    public let config: ThemeConfiguration
    public let colorScheme: ColorScheme
    public let padding: CGFloat
    public let moodTint: Color?
    public let content: Content

    public init(
        config: ThemeConfiguration,
        colorScheme: ColorScheme,
        padding: CGFloat = 18,
        moodTint: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.config = config
        self.colorScheme = colorScheme
        self.padding = padding
        self.moodTint = moodTint
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ThemeBackdrop(config: config, colorScheme: colorScheme, moodTint: moodTint))
    }
}

/// Shared compositing for dashboard cards and native grouped lists. UIKit clips
/// grouped rows as one continuous shape, so individual rows have no corners.
struct ThemeBackdrop: View {
    let config: ThemeConfiguration
    let colorScheme: ColorScheme
    var moodTint: Color? = nil
    var isListRow = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isListRow ? 0 : 24, style: .continuous)
        ZStack {
            if reduceTransparency || config.style == .systemGlass {
                shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
            } else {
                cardBaseFill(shape: shape)
            }
            if let moodTint, !reduceTransparency && config.style != .systemGlass {
                shape.fill(
                    LinearGradient(
                        colors: [
                            moodTint.opacity(colorScheme == .dark ? 0.22 : 0.13),
                            moodTint.opacity(colorScheme == .dark ? 0.06 : 0.02),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .overlay(shape.strokeBorder(cardBorderGradient, lineWidth: reduceTransparency || isListRow ? 0 : 0.75))
        .shadow(color: reduceTransparency || isListRow ? Color.clear : cardShadowColor, radius: 6, x: 0, y: 2)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func cardBaseFill(shape: RoundedRectangle) -> some View {
        switch config.style {
        case .systemGlass:
            shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
        case .defaultAura:
            shape.fill(
                colorScheme == .dark
                    ? Color(.secondarySystemGroupedBackground).opacity(0.84)
                    : Color.white.opacity(0.80)
            )
        case .frostedWallpaper:
            // True frosted glass material + readability scrim calibrated by user's `cardOpacity`
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(
                    colorScheme == .dark
                        ? Color.black.opacity(config.cardOpacity * 0.56)
                        : Color.white.opacity(config.cardOpacity * 0.78)
                )
            }
        case .minimalPaper:
            shape.fill(
                colorScheme == .dark
                    ? Color(red: 0.10, green: 0.10, blue: 0.11)
                    : Color.white
            )
        case .warmEditorial:
            shape.fill(
                colorScheme == .dark
                    ? Color(hex: "#261f1a").opacity(0.92)
                    : Color(hex: "#fffdf9").opacity(0.94)
            )
        case .midnightFinance:
            ZStack {
                shape.fill(.thinMaterial)
                shape.fill(
                    colorScheme == .dark
                        ? Color(hex: "#0d1b2c").opacity(0.76)
                        : Color.white.opacity(0.78)
                )
            }
        case .pineMist:
            shape.fill(
                colorScheme == .dark
                    ? Color(hex: "#1e2e29")
                    : Color.white
            )
        }
    }

    private var cardBorderGradient: LinearGradient {
        switch config.style {
        case .systemGlass:
            return LinearGradient(colors: [.clear, .clear], startPoint: .top, endPoint: .bottom)
        case .minimalPaper:
            return LinearGradient(
                colors: [Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .frostedWallpaper:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.36), Color.white.opacity(0.14), Color.white.opacity(0.06)]
                    : [Color.white.opacity(0.95), Color.white.opacity(0.55), Color.white.opacity(0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .warmEditorial:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#e3b587").opacity(0.22), Color.white.opacity(0.04)]
                    : [Color(hex: "#d6c2a8").opacity(0.55), Color(hex: "#d6c2a8").opacity(0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .midnightFinance:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#38bdf8").opacity(0.36), Color.white.opacity(0.08), Color.clear]
                    : [Color.white.opacity(0.95), Color(hex: "#0ea5e9").opacity(0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .pineMist:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#2f423b").opacity(0.85), Color(hex: "#2f423b").opacity(0.35)]
                    : [Color(hex: "#e8eeea"), Color(hex: "#e8eeea").opacity(0.6)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .defaultAura:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.24), Color.white.opacity(0.08), Color.white.opacity(0.03)]
                    : [Color.white.opacity(0.95), Color.white.opacity(0.60), Color.white.opacity(0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var cardShadowColor: Color {
        switch config.style {
        case .systemGlass: return .clear
        case .minimalPaper, .pineMist:
            return Color.black.opacity(colorScheme == .dark ? 0.0 : 0.04)
        case .frostedWallpaper:
            return Color.black.opacity(colorScheme == .dark ? 0.34 : 0.12)
        default:
            return colorScheme == .dark
                ? Color.black.opacity(0.32)
                : Color(red: 0.11, green: 0.21, blue: 0.38).opacity(0.07)
        }
    }
}

// MARK: - Haptic Feedback

@MainActor
public enum Haptics {
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGen = UISelectionFeedbackGenerator()
    private static let notificationGen = UINotificationFeedbackGenerator()

    public static func light() { lightImpact.impactOccurred() }
    public static func medium() { mediumImpact.impactOccurred() }
    public static func selection() { selectionGen.selectionChanged() }
    public static func success() { notificationGen.notificationOccurred(.success) }
    public static func warning() { notificationGen.notificationOccurred(.warning) }
    public static func error() { notificationGen.notificationOccurred(.error) }
}
