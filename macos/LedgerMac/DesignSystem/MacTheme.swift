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
    public static func onSemanticFillForeground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#0b1118") : .white
    }

    private static func adaptive(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }

    public static let incomeColor = adaptive(light: (0.08, 0.50, 0.24), dark: (0.20, 0.83, 0.60))
    public static let expenseColor = adaptive(light: (0.78, 0.12, 0.20), dark: (1.00, 0.42, 0.48))
    public static let transferColor = adaptive(light: (0.26, 0.22, 0.79), dark: (0.55, 0.58, 1.00))
    public static let refundColor = adaptive(light: (0.01, 0.39, 0.41), dark: (0.32, 0.89, 0.87))
    public static let warningColor = adaptive(light: (0.71, 0.33, 0.04), dark: (0.98, 0.75, 0.14))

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

// MARK: - Unified Desktop Button & Interaction System

public struct MacPrimaryButtonStyle: ButtonStyle {
    @Environment(MacAppState.self) private var appState: MacAppState?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var isHovered = false

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let accent = appState?.accentColor(for: colorScheme) ?? Color(nsColor: .controlAccentColor)
        let fg = appState?.onAccentForeground(for: colorScheme) ?? .white
        let hPad: CGFloat = switch controlSize {
        case .mini: 9
        case .small: 11
        case .large: 16
        default: 13
        }
        let vPad: CGFloat = switch controlSize {
        case .mini: 4
        case .small: 5.5
        case .large: 8.5
        default: 6.5
        }
        let radius: CGFloat = controlSize == .mini || controlSize == .small ? 7.5 : 9
        let font: Font = switch controlSize {
        case .mini: .caption2.weight(.semibold)
        case .small: .caption.weight(.semibold)
        default: .subheadline.weight(.semibold)
        }

        configuration.label
            .font(font)
            .foregroundStyle(fg)
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(accent)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                configuration.isPressed
                                    ? Color.black.opacity(0.14)
                                    : (isHovered ? Color.white.opacity(colorScheme == .dark ? 0.14 : 0.10) : Color.clear)
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(colorScheme == .dark ? 0.25 : 0.30), Color.black.opacity(0.10)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    }
            }
            .shadow(color: accent.opacity(colorScheme == .dark ? 0.22 : 0.18), radius: isHovered ? 5 : 3, x: 0, y: 1.5)
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

public struct MacSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var isHovered = false

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let hPad: CGFloat = switch controlSize {
        case .mini: 8
        case .small: 10
        case .large: 15
        default: 12
        }
        let vPad: CGFloat = switch controlSize {
        case .mini: 3.5
        case .small: 5
        case .large: 8
        default: 6
        }
        let radius: CGFloat = controlSize == .mini || controlSize == .small ? 7.5 : 9
        let font: Font = switch controlSize {
        case .mini: .caption2.weight(.medium)
        case .small: .caption.weight(.medium)
        default: .subheadline.weight(.medium)
        }
        let fillOpacity: Double = if configuration.isPressed {
            colorScheme == .dark ? 0.20 : 0.12
        } else if isHovered {
            colorScheme == .dark ? 0.15 : 0.085
        } else {
            colorScheme == .dark ? 0.10 : 0.05
        }

        configuration.label
            .font(font)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.primary.opacity(fillOpacity))
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(colorScheme == .dark ? (isHovered ? 0.22 : 0.15) : (isHovered ? 0.16 : 0.10)),
                                lineWidth: 0.75
                            )
                    }
            }
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

public struct MacTintedButtonStyle: ButtonStyle {
    public let tint: Color
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var isHovered = false

    public init(tint: Color) {
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        let hPad: CGFloat = switch controlSize {
        case .mini: 8
        case .small: 10
        case .large: 14
        default: 12
        }
        let vPad: CGFloat = switch controlSize {
        case .mini: 3.5
        case .small: 5
        case .large: 7.5
        default: 6
        }
        let radius: CGFloat = controlSize == .mini || controlSize == .small ? 7.5 : 9
        let fillOpacity: Double = if configuration.isPressed {
            colorScheme == .dark ? 0.30 : 0.20
        } else if isHovered {
            colorScheme == .dark ? 0.24 : 0.155
        } else {
            colorScheme == .dark ? 0.17 : 0.10
        }

        configuration.label
            .foregroundStyle(tint)
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(tint.opacity(fillOpacity))
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(tint.opacity(colorScheme == .dark ? 0.34 : 0.22), lineWidth: 0.75)
                    }
            }
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

public struct MacCardHeaderLinkLabel: View {
    public let title: String
    public let color: Color
    @State private var isHovered = false

    public init(_ title: String, color: Color) {
        self.title = title
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 3) {
            Text(title)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .accessibilityHidden(true)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? color.opacity(0.11) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .fixedSize()
    }
}

private struct MacHoverHighlightModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.045) : Color.clear)
            )
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

public extension View {
    @ViewBuilder
    func adaptiveGlassCapsule() -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: .capsule)
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule(style: .circular))
                .overlay(Capsule(style: .circular).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.14), radius: 14, x: 0, y: 6)
        }
    }

    @ViewBuilder
    func adaptiveGlassCircle() -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: .circle)
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
        }
    }

    func adaptivePrimaryButtonStyle() -> some View {
        self.buttonStyle(MacPrimaryButtonStyle())
    }

    func adaptiveSecondaryButtonStyle() -> some View {
        self.buttonStyle(MacSecondaryButtonStyle())
    }

    func macTintedButtonStyle(_ tint: Color) -> some View {
        self.buttonStyle(MacTintedButtonStyle(tint: tint))
    }

    func macHoverHighlight(cornerRadius: CGFloat = 10) -> some View {
        self.modifier(MacHoverHighlightModifier(cornerRadius: cornerRadius))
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
            case .systemGlass: Color(nsColor: .windowBackgroundColor)
            case .pineMist:
                LinearGradient(colors: colorScheme == .dark ? [Color(hex:"#10221f"),Color(hex:"#0a1714")] : [Color(hex:"#e4efe9"),Color(hex:"#f6faf6")], startPoint:.topLeading,endPoint:.bottomTrailing)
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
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
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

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
                                    moodTint.opacity(colorScheme == .dark ? 0.20 : 0.11),
                                    moodTint.opacity(colorScheme == .dark ? 0.05 : 0.02),
                                    Color.clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
                .overlay(shape.strokeBorder(cardBorderGradient, lineWidth: config.style == .minimalPaper ? 0.75 : 1.0))
                .shadow(color: cardShadowColor, radius: config.style == .minimalPaper ? 4 : 9, x: 0, y: config.style == .minimalPaper ? 1.5 : 3)
            )
    }

    @ViewBuilder
    private func cardBaseFill(shape: RoundedRectangle) -> some View {
        if reduceTransparency || config.style == .systemGlass {
            shape.fill(
                colorScheme == .dark
                    ? Color(red: 0.155, green: 0.160, blue: 0.175)
                    : Color(nsColor: .controlBackgroundColor)
            )
        } else {
            switch config.style {
            case .systemGlass:
                shape.fill(
                    colorScheme == .dark
                        ? Color(red: 0.155, green: 0.160, blue: 0.175)
                        : Color(nsColor: .controlBackgroundColor)
                )
            case .pineMist: shape.fill(colorScheme == .dark ? Color(hex: "#1c302a") : Color.white.opacity(0.90))
            case .defaultAura:
                shape.fill(
                    colorScheme == .dark
                        ? Color(red: 0.135, green: 0.150, blue: 0.185).opacity(0.86)
                        : Color.white.opacity(0.88)
                )
            case .frostedWallpaper:
                // The desktop backdrop is already blurred. A second full-strength material
                // can obscure the wallpaper even at the lowest opacity setting.
                let tint = colorScheme == .dark ? Color(hex: "#101116") : Color.white
                shape.fill(tint.opacity(config.cardOpacity))
            case .minimalPaper:
                shape.fill(
                    colorScheme == .dark
                        ? Color(red: 0.12, green: 0.12, blue: 0.13)
                        : Color.white
                )
            case .warmEditorial:
                shape.fill(
                    colorScheme == .dark
                        ? Color(hex: "#261f1a").opacity(0.93)
                        : Color(hex: "#fffdf9").opacity(0.95)
                )
            case .midnightFinance:
                ZStack {
                    shape.fill(.thinMaterial)
                    shape.fill(
                        colorScheme == .dark
                            ? Color(hex: "#0d1b2c").opacity(0.78)
                            : Color.white.opacity(0.84)
                    )
                }
            }
        }
    }

    private var cardBorderGradient: LinearGradient {
        switch config.style {
        case .minimalPaper, .systemGlass, .pineMist:
            return LinearGradient(
                colors: [Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .frostedWallpaper:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.28), Color.white.opacity(0.12), Color.white.opacity(0.06)]
                    : [Color.white.opacity(0.85), Color.black.opacity(0.07), Color.black.opacity(0.09)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .warmEditorial:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#e3b587").opacity(0.22), Color.white.opacity(0.05)]
                    : [Color(hex: "#cbb394").opacity(0.50), Color(hex: "#cbb394").opacity(0.28)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .midnightFinance:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#38bdf8").opacity(0.32), Color.white.opacity(0.09), Color.white.opacity(0.04)]
                    : [Color(hex: "#0ea5e9").opacity(0.22), Color.black.opacity(0.08)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .defaultAura:
            return LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.18), Color.white.opacity(0.09), Color.white.opacity(0.05)]
                    : [Color.black.opacity(0.055), Color.black.opacity(0.08)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    private var cardShadowColor: Color {
        switch config.style {
        case .minimalPaper:
            return Color.black.opacity(colorScheme == .dark ? 0.0 : 0.035)
        case .frostedWallpaper:
            return Color.black.opacity(colorScheme == .dark ? 0.28 : 0.09)
        default:
            return colorScheme == .dark
                ? Color.black.opacity(0.24)
                : Color(red: 0.10, green: 0.18, blue: 0.34).opacity(0.055)
        }
    }
}

enum MacFeedback {
    // Keep keyboard entry and automatic changes silent. AppKit handles hardware support.
    private static func feedback(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        #if !LEDGER_TESTING
        Task { @MainActor in
            guard NSApp?.isActive == true, NSApp.currentEvent?.type == .leftMouseUp else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        }
        #endif
    }
    static func selection() { feedback(.alignment) }
    static func light() { feedback(.alignment) }
    static func medium() { feedback(.levelChange) }
    static func success() { feedback(.generic) }
    static func warning() { feedback(.levelChange) }
    static func error() { NSSound.beep() }
}
typealias Haptics = MacFeedback

extension View {
    func macPanel() -> some View {
        self.formStyle(.grouped).frame(minWidth: 520, idealWidth: 610, minHeight: 410, idealHeight: 540)
    }
    func ledgerToastOverlay() -> some View { modifier(MacSheetToast()) }
}
private struct MacSheetToast: ViewModifier {
    @Environment(AppState.self) private var state
    func body(content:Content) -> some View {
        content.overlay(alignment:.bottom) {
            if let toast = state.toast {
                MacToastBanner(toast:toast,onUndo:{state.performUndo()},onJump:{y,m in state.selectedYear=y;state.selectedMonth=m;state.syncPeriodToFilter();state.toast=nil}).padding(12)
            }
        }
    }
}
