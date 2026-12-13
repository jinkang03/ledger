import AppKit
import SwiftUI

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
}

public enum AppTheme {
    public static let incomeColor = Color(red: 0.11, green: 0.62, blue: 0.32)
    public static let expenseColor = Color(red: 0.85, green: 0.22, blue: 0.28)
    public static let transferColor = Color(red: 0.35, green: 0.36, blue: 0.88)
    public static let warningColor = Color(red: 0.90, green: 0.58, blue: 0.04)

    public static let chartPalette: [Color] = [
        Color(hex: "#007aff"), Color(hex: "#34c759"), Color(hex: "#ff9f0a"),
        Color(hex: "#ff375f"), Color(hex: "#5e5ce6"), Color(hex: "#30b0c7"),
        Color(hex: "#af52de"), Color(hex: "#ac8e68"), Color(hex: "#8e8e93")
    ]

    public static let accountSwatches: [(name: String, hex: String)] = [
        ("晴空蓝", "#007aff"), ("翡翠绿", "#34c759"), ("琥珀橙", "#ff9f0a"),
        ("靛青紫", "#5e5ce6"), ("绯红粉", "#ff375f"), ("青碧色", "#30b0c7"),
        ("星云紫", "#af52de"), ("大地棕", "#ac8e68"), ("石墨灰", "#636366")
    ]

    public static func color(for type: TransactionType) -> Color {
        switch type {
        case .income: return incomeColor
        case .expense: return expenseColor
        case .transfer: return transferColor
        }
    }
}

// MARK: - Adaptive macOS 26 Liquid Glass / macOS 15 Vibrancy Helpers

public extension View {
    @ViewBuilder
    func adaptiveGlassCapsule() -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75))
        }
    }

    @ViewBuilder
    func adaptiveGlassCircle() -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: .circle)
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75))
        }
    }

    @ViewBuilder
    func adaptivePrimaryButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func adaptiveSecondaryButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}

// MARK: - Multi-Theme Desktop Backdrop (Themes A / B / C / D / E)

public struct MacAmbientBackground: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init() {}

    public var body: some View {
        MacThemeBackdropView(
            config: appState.themeConfig,
            customImage: appState.customWallpaperImage,
            colorScheme: colorScheme,
            reduceTransparency: reduceTransparency
        )
        .ignoresSafeArea()
    }
}

public struct MacThemeBackdropView: View {
    public let config: ThemeConfiguration
    public let customImage: NSImage?
    public let colorScheme: ColorScheme
    public let reduceTransparency: Bool

    public init(config: ThemeConfiguration, customImage: NSImage?, colorScheme: ColorScheme, reduceTransparency: Bool) {
        self.config = config
        self.customImage = customImage
        self.colorScheme = colorScheme
        self.reduceTransparency = reduceTransparency
    }

    public var body: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            switch config.style {
            case .defaultAura:
                defaultAuraMesh
            case .frostedWallpaper:
                frostedWallpaperBackdrop
            case .minimalPaper:
                colorScheme == .dark ? Color.black : Color(red: 0.965, green: 0.969, blue: 0.978)
            case .warmEditorial:
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(hex: "#1c1612"), Color(hex: "#14100d")]
                        : [Color(hex: "#f8f3ea"), Color(hex: "#f1e8da")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .midnightFinance:
                midnightFinanceBackdrop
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
                Color(red: 0.07, green: 0.10, blue: 0.16), Color(red: 0.09, green: 0.12, blue: 0.19), Color(red: 0.06, green: 0.11, blue: 0.15),
                Color(red: 0.08, green: 0.09, blue: 0.13), Color(red: 0.10, green: 0.11, blue: 0.16), Color(red: 0.07, green: 0.10, blue: 0.14),
                Color(red: 0.06, green: 0.07, blue: 0.10), Color(red: 0.09, green: 0.09, blue: 0.12), Color(red: 0.07, green: 0.08, blue: 0.11)
            ] : [
                Color(red: 0.90, green: 0.94, blue: 0.99), Color(red: 0.93, green: 0.96, blue: 0.99), Color(red: 0.91, green: 0.97, blue: 0.95),
                Color(red: 0.95, green: 0.96, blue: 0.98), Color(red: 0.96, green: 0.97, blue: 0.99), Color(red: 0.94, green: 0.97, blue: 0.98),
                Color(red: 0.95, green: 0.95, blue: 0.97), Color(red: 0.98, green: 0.95, blue: 0.93), Color(red: 0.94, green: 0.96, blue: 0.98)
            ]
        )
    }

    private var frostedWallpaperBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                if config.hasCustomWallpaper, let img = customImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: config.wallpaperBlur, opaque: true)
                        .scaleEffect(config.wallpaperBlur > 0 ? 1.06 : 1.0)
                } else {
                    let c = config.builtinWallpaper.previewColors
                    MeshGradient(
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
                    .blur(radius: config.wallpaperBlur * 0.45, opaque: true)
                    .scaleEffect(1.04)
                }

                if colorScheme == .dark {
                    Color.black.opacity(min(0.75, 0.24 + config.wallpaperDim))
                } else {
                    Color.white.opacity(min(0.68, config.wallpaperDim * 0.85))
                }
            }
        }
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

// MARK: - Theme-Aware Desktop Card

public struct MacCard<Content: View>: View {
    @Environment(MacAppState.self) private var appState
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
        MacThemeCardSurface(
            config: appState.themeConfig,
            colorScheme: colorScheme,
            padding: padding,
            moodTint: moodTint
        ) {
            content
        }
    }
}

public struct MacThemeCardSurface<Content: View>: View {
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
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    cardBaseFill(shape: shape)
                    if let moodTint {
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
                .overlay(shape.strokeBorder(cardBorderGradient, lineWidth: config.style == .minimalPaper ? 0.75 : 1.0))
                .shadow(color: cardShadowColor, radius: config.style == .minimalPaper ? 5 : 14, x: 0, y: config.style == .minimalPaper ? 2 : 5)
            )
    }

    @ViewBuilder
    private func cardBaseFill(shape: RoundedRectangle) -> some View {
        switch config.style {
        case .defaultAura:
            shape.fill(
                colorScheme == .dark
                    ? Color(nsColor: .controlBackgroundColor).opacity(0.78)
                    : Color.white.opacity(0.84)
            )
        case .frostedWallpaper:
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
                    ? Color(red: 0.11, green: 0.11, blue: 0.12)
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
        }
    }

    private var cardBorderGradient: LinearGradient {
        switch config.style {
        case .minimalPaper:
            return LinearGradient(colors: [Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)], startPoint: .top, endPoint: .bottom)
        case .frostedWallpaper:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.36), Color.white.opacity(0.14), Color.white.opacity(0.06)]
                    : [Color.white.opacity(0.95), Color.white.opacity(0.55), Color.white.opacity(0.25)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .warmEditorial:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#e3b587").opacity(0.22), Color.white.opacity(0.04)]
                    : [Color(hex: "#d6c2a8").opacity(0.55), Color(hex: "#d6c2a8").opacity(0.20)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .midnightFinance:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#38bdf8").opacity(0.36), Color.white.opacity(0.08), Color.clear]
                    : [Color.white.opacity(0.95), Color(hex: "#0ea5e9").opacity(0.20)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .defaultAura:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.24), Color.white.opacity(0.08), Color.white.opacity(0.03)]
                    : [Color.white.opacity(0.96), Color.white.opacity(0.62), Color.white.opacity(0.25)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    private var cardShadowColor: Color {
        switch config.style {
        case .minimalPaper:
            return Color.black.opacity(colorScheme == .dark ? 0.0 : 0.04)
        case .frostedWallpaper:
            return Color.black.opacity(colorScheme == .dark ? 0.34 : 0.12)
        default:
            return colorScheme == .dark
                ? Color.black.opacity(0.30)
                : Color(red: 0.11, green: 0.21, blue: 0.38).opacity(0.06)
        }
    }
}
