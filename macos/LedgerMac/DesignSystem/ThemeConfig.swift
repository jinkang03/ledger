import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Home Dashboard Custom Modules

public enum HomeModuleID: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case heroBalance = "heroBalance"
    case trendChart = "trendChart"
    case breakdown = "breakdown"
    case netWorth = "netWorth"
    case budgetAlert = "budgetAlert"
    case recentTx = "recentTx"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .heroBalance: return "本期结余与储蓄率"
        case .trendChart: return "年度收支趋势图"
        case .breakdown: return "收支构成环形图"
        case .netWorth: return "近 12 个月净资产走势"
        case .budgetAlert: return "预算进度预警"
        case .recentTx: return "最近流水"
        }
    }

    public var subtitle: String {
        switch self {
        case .heroBalance: return "主视觉结余、环比与储蓄率仪表"
        case .trendChart: return "支持折线 / 柱状切换与拖拽看数"
        case .breakdown: return "可点击高亮并联动中心数字"
        case .netWorth: return "12 个月累计净资产成长曲线"
        case .budgetAlert: return "优先展示预算告急分类与日均额度"
        case .recentTx: return "当期最新记账记录快捷入口"
        }
    }

    public var systemImage: String {
        switch self {
        case .heroBalance: return "sparkles.rectangle.stack.fill"
        case .trendChart: return "chart.bar.xaxis"
        case .breakdown: return "chart.pie.fill"
        case .netWorth: return "chart.line.uptrend.xyaxis"
        case .budgetAlert: return "gauge.with.dots.needle.33percent"
        case .recentTx: return "list.bullet.rectangle.fill"
        }
    }

    public static let defaultOrder: [HomeModuleID] = [
        .heroBalance, .trendChart, .breakdown, .netWorth, .budgetAlert, .recentTx
    ]

    public static func sanitize(_ raw: [HomeModuleID]) -> [HomeModuleID] {
        var result: [HomeModuleID] = []
        for item in raw where !result.contains(item) {
            result.append(item)
        }
        for fallback in defaultOrder where !result.contains(fallback) {
            result.append(fallback)
        }
        return result
    }
}

// MARK: - App Themes (A / B / C / D / E) & Appearance

public enum AppAppearanceMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "始终浅色"
        case .dark: return "始终深色"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public enum BuiltinWallpaperPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case alpineMist = "alpineMist"
    case sunsetAmber = "sunsetAmber"
    case auroraJade = "auroraJade"
    case blossomDawn = "blossomDawn"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .alpineMist: return "晨雾雪山"
        case .sunsetAmber: return "日落琥珀"
        case .auroraJade: return "极光翠夜"
        case .blossomDawn: return "樱粉晨光"
        }
    }

    public var previewColors: [Color] {
        switch self {
        case .alpineMist:
            return [Color(hex: "#3b82f6"), Color(hex: "#67e8f9"), Color(hex: "#1e3a8a")]
        case .sunsetAmber:
            return [Color(hex: "#f97316"), Color(hex: "#f43f5e"), Color(hex: "#7c3aed")]
        case .auroraJade:
            return [Color(hex: "#0f766e"), Color(hex: "#10b981"), Color(hex: "#1e1b4b")]
        case .blossomDawn:
            return [Color(hex: "#f472b6"), Color(hex: "#fb923c"), Color(hex: "#60a5fa")]
        }
    }
}

public enum AppThemeStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    /// 主题 A：默认 v2.1 清透极光渐变 + 玻璃倒角卡片
    case defaultAura = "defaultAura"
    /// 主题 B：磨砂玻璃透视自定义壁纸（支持选本地图片 + 模糊/压暗/通透度调节）
    case frostedWallpaper = "frostedWallpaper"
    /// 主题 C：极简纯白 / OLED 纯黑（零背景干扰，极致清晰省电）
    case minimalPaper = "minimalPaper"
    /// 主题 D：暖调手账纸感（护眼米白 / 深胡桃棕 + 暖陶土强调色）
    case warmEditorial = "warmEditorial"
    /// 主题 E：午夜流光金融（深邃金融靛蓝青绿质感）
    case midnightFinance = "midnightFinance"

    public var id: String { rawValue }

    public var code: String {
        switch self {
        case .defaultAura: return "主题 A"
        case .frostedWallpaper: return "主题 B"
        case .minimalPaper: return "主题 C"
        case .warmEditorial: return "主题 D"
        case .midnightFinance: return "主题 E"
        }
    }

    public var title: String {
        switch self {
        case .defaultAura: return "清透默认"
        case .frostedWallpaper: return "磨砂透视背景"
        case .minimalPaper: return "极简纯白 / 黑"
        case .warmEditorial: return "暖调手账纸感"
        case .midnightFinance: return "午夜流光金融"
        }
    }

    public var summary: String {
        switch self {
        case .defaultAura: return "v2.1 经典柔和渐变与玻璃高光边框"
        case .frostedWallpaper: return "透视自定义相册壁纸或风景渐变，智能控对比不伤眼"
        case .minimalPaper: return "纯白 / OLED 真黑底色，极简聚焦、省电清晰"
        case .warmEditorial: return "护眼暖米白与深胡桃棕，柔和陶土色调手账感"
        case .midnightFinance: return "深邃靛青流光与冰蓝高光，专业金融终端气质"
        }
    }

    public var accentColor: Color {
        switch self {
        case .defaultAura: return Color(hex: "#007aff")
        case .frostedWallpaper: return Color(hex: "#0a84ff")
        case .minimalPaper: return Color(hex: "#2563eb")
        case .warmEditorial: return Color(hex: "#c86d3b")
        case .midnightFinance: return Color(hex: "#0ea5e9")
        }
    }

    public var previewSwatch: [Color] {
        switch self {
        case .defaultAura: return [Color(hex: "#dbeafe"), Color(hex: "#d1fae5"), Color(hex: "#007aff")]
        case .frostedWallpaper: return [Color(hex: "#38bdf8"), Color(hex: "#a855f7"), Color(hex: "#f472b6")]
        case .minimalPaper: return [Color(hex: "#f8fafc"), Color(hex: "#cbd5e1"), Color(hex: "#0f172a")]
        case .warmEditorial: return [Color(hex: "#f7f3ec"), Color(hex: "#e7d8c5"), Color(hex: "#c86d3b")]
        case .midnightFinance: return [Color(hex: "#0f172a"), Color(hex: "#0e7490"), Color(hex: "#38bdf8")]
        }
    }
}

public struct ThemeConfiguration: Equatable, Sendable {
    public var style: AppThemeStyle = .defaultAura
    public var appearance: AppAppearanceMode = .system
    public var builtinWallpaper: BuiltinWallpaperPreset = .alpineMist
    public var hasCustomWallpaper: Bool = false
    /// Wallpaper blur radius (0...30pt) for Theme B.
    public var wallpaperBlur: Double = 14
    /// Background scrim dim/soften strength (0...0.65) for Theme B.
    public var wallpaperDim: Double = 0.22
    /// Frosted glass card readability opacity (0.45...0.92) for Theme B.
    public var cardOpacity: Double = 0.68

    public init(
        style: AppThemeStyle = .defaultAura,
        appearance: AppAppearanceMode = .system,
        builtinWallpaper: BuiltinWallpaperPreset = .alpineMist,
        hasCustomWallpaper: Bool = false,
        wallpaperBlur: Double = 14,
        wallpaperDim: Double = 0.22,
        cardOpacity: Double = 0.68
    ) {
        self.style = style
        self.appearance = appearance
        self.builtinWallpaper = builtinWallpaper
        self.hasCustomWallpaper = hasCustomWallpaper
        self.wallpaperBlur = wallpaperBlur
        self.wallpaperDim = wallpaperDim
        self.cardOpacity = cardOpacity
    }
}

// MARK: - Local Custom Wallpaper Persistence (Downsampled JPEG, Zero Bloat)

public enum WallpaperStore {
    public static func wallpaperURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        #if os(macOS)
        let dir = appSupport.appendingPathComponent("记账", isDirectory: true)
        #else
        let dir = appSupport.appendingPathComponent("LedgerTheme", isDirectory: true)
        #endif
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("custom-wallpaper.jpg")
    }

    public static func exists() -> Bool {
        FileManager.default.fileExists(atPath: wallpaperURL().path)
    }

    public static func remove() {
        try? FileManager.default.removeItem(at: wallpaperURL())
    }

    #if canImport(UIKit)
    @discardableResult
    public static func saveImageData(_ rawData: Data) -> UIImage? {
        guard let img = UIImage(data: rawData) else { return nil }
        let resized = downsample(img, maxDimension: 2048)
        guard let jpeg = resized.jpegData(compressionQuality: 0.84) else { return nil }
        try? jpeg.write(to: wallpaperURL(), options: .atomic)
        return resized
    }

    public static func loadUIImage() -> UIImage? {
        guard let data = try? Data(contentsOf: wallpaperURL()) else { return nil }
        return UIImage(data: data)
    }

    private static func downsample(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
    #elseif canImport(AppKit)
    @discardableResult
    public static func saveImageData(_ rawData: Data) -> NSImage? {
        guard let img = NSImage(data: rawData) else { return nil }
        let resized = downsample(img, maxDimension: 2400)
        guard let tiff = resized.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
            return nil
        }
        try? jpeg.write(to: wallpaperURL(), options: .atomic)
        return resized
    }

    public static func loadNSImage() -> NSImage? {
        guard let data = try? Data(contentsOf: wallpaperURL()) else { return nil }
        return NSImage(data: data)
    }

    private static func downsample(_ image: NSImage, maxDimension: CGFloat) -> NSImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let target = NSSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let out = NSImage(size: target)
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: target), from: NSRect(origin: .zero, size: size), operation: .copy, fraction: 1.0)
        out.unlockFocus()
        return out
    }
    #endif
}
