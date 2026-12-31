import Foundation
import ImageIO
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

    case agenda, pace, bigExpenses, reimbursements, allocationFlow, loans = "loans"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .heroBalance: return "本期结余与储蓄率"
        case .trendChart: return "年度收支趋势图"
        case .breakdown: return "收支构成环形图"
        case .netWorth: return "近 12 个月净资产走势"
        case .budgetAlert: return "预算进度预警"
        case .recentTx: return "最近流水"
        case .allocationFlow: return "资金流向"
        case .loans: return "贷款与分期"
        case .agenda: return "账单日程"
        case .pace: return "消费节奏"
        case .bigExpenses: return "大额支出"
        case .reimbursements: return "待报销"
        }
    }

    public var subtitle: String {
        switch self {
        case .heroBalance: return "收支、结余与储蓄率，支持左右切换期间"
        case .trendChart: return "支持折线 / 柱状切换与拖拽看数"
        case .breakdown: return "可点击高亮并联动中心数字"
        case .netWorth: return "12 个月累计净资产成长曲线"
        case .budgetAlert: return "优先展示预算告急分类与日均额度"
        case .recentTx: return "本期最近五笔已到日期的流水，含备忘与平账"
        case .allocationFlow: return "按去向查看收入分配、原卡留存和实际转账进度"
        case .loans: return "剩余本息、还款进度、近期月供与结清倒计时"
        case .agenda: return "本月待办及逾期项目，历史期间看已记账单"
        case .pace: return "日均净支出、发生支出的天数和单日峰值"
        case .bigExpenses: return "原始支出按本期关联退款冲减，查看前三笔"
        case .reimbursements: return "本期支出中仍待报销的款项"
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
        case .allocationFlow: return "arrow.triangle.branch"
        case .loans: return "building.columns.fill"
        case .agenda: return "calendar.badge.clock"
        case .pace: return "waveform.path.ecg"
        case .bigExpenses: return "arrow.up.right.circle"
        case .reimbursements: return "arrow.uturn.backward.circle"
        }
    }

    public static let defaultOrder: [HomeModuleID] = [
        .heroBalance, .allocationFlow, .budgetAlert, .loans, .agenda, .recentTx, .trendChart, .breakdown,
        .pace, .bigExpenses, .reimbursements, .netWorth
    ]

    public static let defaultHidden: Set<HomeModuleID> = [.netWorth, .pace, .bigExpenses, .reimbursements]

    static func hiddenForUpgrade(order: [HomeModuleID], hidden: Set<HomeModuleID>) -> Set<HomeModuleID> {
        // Preserve existing preferences. Introduce new modules once at their default positions.
        guard !order.isEmpty else { return defaultHidden }
        var result = hidden.union(Set(defaultOrder).subtracting(order))
        guard result.count < defaultOrder.count else { return defaultHidden }
        if !order.contains(.allocationFlow) && !hidden.contains(.allocationFlow) {
            result.remove(.allocationFlow)
        }
        if !order.contains(.loans) && !hidden.contains(.loans) {
            result.remove(.loans)
        }
        return result
    }

    public static func sanitize(_ raw: [HomeModuleID]) -> [HomeModuleID] {
        var result: [HomeModuleID] = []
        for item in raw where !result.contains(item) {
            result.append(item)
        }
        if !result.isEmpty && !result.contains(.allocationFlow) {
            let anchor = result.firstIndex(of: .heroBalance) ?? 0
            result.insert(.allocationFlow, at: anchor + 1)
        }
        if !result.isEmpty && !result.contains(.loans) {
            if let anchor = result.firstIndex(of: .budgetAlert)
                ?? result.firstIndex(of: .allocationFlow)
                ?? result.firstIndex(of: .heroBalance) {
                result.insert(.loans, at: anchor + 1)
            } else {
                result.insert(.loans, at: 0)
            }
        }
        for fallback in defaultOrder where !result.contains(fallback) {
            result.append(fallback)
        }
        return result
    }
}

// MARK: - System appearance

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
    case systemGlass = "systemGlass"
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
    /// 主题 F：松青晨雾（3.1 推荐，低饱和松青 + 浅雾灰 / 深墨青护眼底）
    case pineMist = "pineMist"

    public var id: String { rawValue }

    public var code: String {
        switch self {
        case .systemGlass: return "系统"
        case .defaultAura: return "主题 A"
        case .frostedWallpaper: return "主题 B"
        case .minimalPaper: return "主题 C"
        case .warmEditorial: return "主题 D"
        case .midnightFinance: return "主题 E"
        case .pineMist: return "主题 F"
        }
    }

    public var title: String {
        switch self {
        case .systemGlass: return "Liquid Glass"
        case .defaultAura: return "清透默认"
        case .frostedWallpaper: return "磨砂透视背景"
        case .minimalPaper: return "极简纯白 / 黑"
        case .warmEditorial: return "暖调手账纸感"
        case .midnightFinance: return "午夜流光金融"
        case .pineMist: return "松青晨雾"
        }
    }

    public var summary: String {
        switch self {
        case .systemGlass: return "系统分组背景与原生玻璃控件"
        case .defaultAura: return "浅蓝与薄荷色渐变"
        case .frostedWallpaper: return "相册照片或内置渐变"
        case .minimalPaper: return "黑白底色与细边框"
        case .warmEditorial: return "米白、胡桃棕与陶土色"
        case .midnightFinance: return "靛青底色与冰蓝高光"
        case .pineMist: return "雾灰底色与松青点缀"
        }
    }

    public var accentColor: Color {
        switch self {
        case .systemGlass: return Color(uiColor: .systemBlue)
        case .defaultAura: return Color(hex: "#007aff")
        case .frostedWallpaper: return Color(hex: "#0066cc")
        case .minimalPaper: return Color(hex: "#2563eb")
        case .warmEditorial: return Color(hex: "#aa5324")
        case .midnightFinance: return Color(hex: "#0369a1")
        case .pineMist: return Color(hex: "#14604e")
        }
    }

    public var previewSwatch: [Color] {
        previewSwatch(for: .light)
    }

    public func previewSwatch(for scheme: ColorScheme) -> [Color] {
        if scheme == .dark {
            switch self {
            case .systemGlass: return [Color(uiColor: .secondarySystemGroupedBackground), Color(uiColor: .systemGray3), Color(uiColor: .systemBlue)]
            case .defaultAura: return [Color(hex: "#0f172a"), Color(hex: "#132a46"), Color(hex: "#83c5ff")]
            case .frostedWallpaper: return [Color(hex: "#1d4ed8"), Color(hex: "#7e22ce"), Color(hex: "#ec4899")]
            case .minimalPaper: return [Color(hex: "#0a0a0c"), Color(hex: "#27272a"), Color(hex: "#7fa6ff")]
            case .warmEditorial: return [Color(hex: "#1c1612"), Color(hex: "#3b2c22"), Color(hex: "#efa06f")]
            case .midnightFinance: return [Color(hex: "#071321"), Color(hex: "#0b3b52"), Color(hex: "#66ccff")]
            case .pineMist: return [Color(hex: "#101c19"), Color(hex: "#1e3a32"), Color(hex: "#65caae")]
            }
        }
        switch self {
        case .systemGlass: return [Color(uiColor: .secondarySystemGroupedBackground), Color(uiColor: .systemGray4), Color(uiColor: .systemBlue)]
        case .defaultAura: return [Color(hex: "#dbeafe"), Color(hex: "#d1fae5"), Color(hex: "#007aff")]
        case .frostedWallpaper: return [Color(hex: "#38bdf8"), Color(hex: "#a855f7"), Color(hex: "#f472b6")]
        case .minimalPaper: return [Color(hex: "#f8fafc"), Color(hex: "#cbd5e1"), Color(hex: "#0f172a")]
        case .warmEditorial: return [Color(hex: "#f7f3ec"), Color(hex: "#e7d8c5"), Color(hex: "#aa5324")]
        case .midnightFinance: return [Color(hex: "#e3eef8"), Color(hex: "#bae6fd"), Color(hex: "#0369a1")]
        case .pineMist: return [Color(hex: "#f3f6f4"), Color(hex: "#206b57"), Color(hex: "#14604e")]
        }
    }
}

public struct ThemeConfiguration: Equatable, Sendable {
    public var style: AppThemeStyle = .systemGlass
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
        style: AppThemeStyle = .systemGlass,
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

extension AppThemeStyle {
    static var customStyles: [AppThemeStyle] { allCases.filter { $0 != .systemGlass } }

    func tint(for scheme: ColorScheme) -> Color {
        if self == .systemGlass { return Color(uiColor: .systemBlue) }
        if scheme == .dark {
            switch self {
            case .midnightFinance: return Color(hex: "#66ccff")
            case .defaultAura, .frostedWallpaper: return Color(hex: "#83c5ff")
            case .pineMist: return Color(hex: "#65caae")
            case .warmEditorial: return Color(hex: "#efa06f")
            case .minimalPaper: return Color(hex: "#7fa6ff")
            default: break
            }
        }
        return accentColor
    }

    func onTintForeground(for scheme: ColorScheme) -> Color {
        if scheme == .dark {
            switch self {
            case .midnightFinance, .defaultAura, .frostedWallpaper: return Color(hex: "#071f35")
            case .pineMist: return Color(hex: "#081c16")
            case .warmEditorial: return Color(hex: "#231309")
            case .minimalPaper: return Color(hex: "#0a162b")
            default: return .white
            }
        }
        return .white
    }
}

extension ThemeConfiguration {
    var wallpaperSummary: String {
        guard style == .frostedWallpaper else { return "未启用" }
        return hasCustomWallpaper ? "相册照片" : builtinWallpaper.title
    }

    mutating func selectPreset(_ preset: BuiltinWallpaperPreset) {
        style = .frostedWallpaper
        builtinWallpaper = preset
        hasCustomWallpaper = false
    }

    mutating func usePhoto() {
        style = .frostedWallpaper
        hasCustomWallpaper = true
    }

    mutating func resetReadability() {
        let defaults = ThemeConfiguration()
        wallpaperBlur = defaults.wallpaperBlur
        wallpaperDim = defaults.wallpaperDim
        cardOpacity = defaults.cardOpacity
    }
}

// Keep the original 3.1 preference keys. The presence of a saved photo is independent of
// whether the user is currently showing a built-in background.
enum ThemePreferences {
    static func load(from defaults: UserDefaults, photoAvailable: Bool) -> ThemeConfiguration {
        let style = AppThemeStyle(rawValue: defaults.string(forKey: "ledger.theme.style") ?? "") ?? .systemGlass
        let appearance = AppAppearanceMode(rawValue: defaults.string(forKey: "ledger.theme.appearance") ?? "") ?? .system
        let preset = BuiltinWallpaperPreset(rawValue: defaults.string(forKey: "ledger.theme.builtinWallpaper") ?? "") ?? .alpineMist
        let wantsPhoto = defaults.object(forKey: "ledger.theme.usePhoto") as? Bool ?? true
        func number(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
            guard let n = defaults.object(forKey: key) as? NSNumber, n.doubleValue.isFinite else { return fallback }
            return min(range.upperBound, max(range.lowerBound, n.doubleValue))
        }
        return ThemeConfiguration(style: style, appearance: appearance, builtinWallpaper: preset,
                                  hasCustomWallpaper: photoAvailable && wantsPhoto,
                                  wallpaperBlur: number("ledger.theme.blur", 14, 0...30),
                                  wallpaperDim: number("ledger.theme.dim", 0.22, 0...0.65),
                                  cardOpacity: number("ledger.theme.cardOpacity", 0.68, 0.45...0.92))
    }

    static func save(_ value: ThemeConfiguration, to defaults: UserDefaults) {
        defaults.set(value.style.rawValue, forKey: "ledger.theme.style")
        defaults.set(value.appearance.rawValue, forKey: "ledger.theme.appearance")
        defaults.set(value.builtinWallpaper.rawValue, forKey: "ledger.theme.builtinWallpaper")
        defaults.set(value.hasCustomWallpaper, forKey: "ledger.theme.usePhoto")
        defaults.set(value.wallpaperBlur, forKey: "ledger.theme.blur")
        defaults.set(value.wallpaperDim, forKey: "ledger.theme.dim")
        defaults.set(value.cardOpacity, forKey: "ledger.theme.cardOpacity")
    }
}

enum WallpaperStore {
    enum PhotoError: Error { case invalidImage, directoryUnavailable }

    static func localURL() throws -> URL {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw PhotoError.directoryUnavailable
        }
        return root.appendingPathComponent("LedgerTheme", isDirectory: true)
            .appendingPathComponent("custom-wallpaper.jpg")
    }

    // ImageIO decodes a bounded thumbnail, applying EXIF orientation before re-encoding.
    static func prepareJPEG(_ data: Data) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw PhotoError.invalidImage
        }
        guard let buffer = CFDataCreateMutable(nil, 0),
              let target = CGImageDestinationCreateWithData(buffer, "public.jpeg" as CFString, 1, nil)
        else { throw PhotoError.invalidImage }
        let encoding: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.84]
        CGImageDestinationAddImage(target, thumb, encoding as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw PhotoError.invalidImage }
        return buffer as Data
    }

    static func save(_ jpeg: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpeg.write(to: url, options: .atomic)
    }

    static func remove(at url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
