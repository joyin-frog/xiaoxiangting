import SwiftUI
import UIKit
import XiaoXiangTingCore

// MARK: - App Tab Definition

public enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case today
    case focus
    case route
    case mine

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "今日"
        case .focus: return "熏听"
        case .route: return "路线"
        case .mine: return "我的"
        }
    }

    public var systemImage: String {
        switch self {
        case .today: return "calendar.badge.checkmark"
        case .focus: return "headphones"
        case .route: return "point.bottomleft.forward.to.point.topright.scurvepath"
        case .mine: return "person"
        }
    }
}

// MARK: - Asset Registry (100% Synced with Resources/Assets.xcassets)

public enum AppAsset {
    public static let mascot = "blue_elephant_mascot_1024"
    public static let mascotReading = "mascot_reading_1024"
    public static let mascotCelebrate = "mascot_celebrate_1024"
    public static let mascotSleepy = "mascot_sleepy_1024"
    public static let mascotCloud = "mascot_nas_cloud_1024"

    public static let categoryAnimation = "tv"
    public static let categoryStorybook = "icon_storybook_1024"
    public static let categoryGraded = "books"
    public static let categoryApp = "icon_tablet_1024"
    public static let categoryExplore = "icon_explore_1024"

    public static let nas = "icon_nas_1024"
    public static let streakFire = "icon_streak_fire_1024"
    public static let timer = "icon_timer_1024"
}

/// Renders a 3D matte clay asset from Assets.xcassets with graceful SF Symbol fallback.
public struct ClayIconImage: View {
    public let assetName: String
    public var fallbackSymbol: String = "sparkles"
    public var fallbackColor: Color = Color(hex: "#2563EB")

    public init(_ assetName: String, fallbackSymbol: String = "sparkles", fallbackColor: Color = Color(hex: "#2563EB")) {
        self.assetName = assetName
        self.fallbackSymbol = fallbackSymbol
        self.fallbackColor = fallbackColor
    }

    public var body: some View {
        if UIImage(named: assetName) != nil {
            Image(assetName)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: fallbackSymbol)
                .resizable()
                .scaledToFit()
                .padding(4)
                .foregroundStyle(fallbackColor)
        }
    }
}

// MARK: - Color Hex Helper

public extension Color {
    init(hex: String, alpha: Double = 1.0) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        case 8:
            r = Double((value >> 24) & 0xFF) / 255.0
            g = Double((value >> 16) & 0xFF) / 255.0
            b = Double((value >> 8) & 0xFF) / 255.0
            let a = Double(value & 0xFF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: a * alpha)
            return
        default:
            r = 0.145; g = 0.388; b = 0.922
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - 3-Mood Sky Palette (Morning Sky Theatre)

public struct SkyPalette: Sendable {
    public let mood: SkyMood
    public let isNight: Bool
    public let isAfternoon: Bool

    public let canvas: Color
    public let skyTop: Color
    public let skyMid: Color
    public let skyBottom: Color
    public let sunGlow: Color
    public let cloud: Color

    public let accent: Color
    public let accentGradientStart: Color
    public let accentGradientEnd: Color
    public let accentSoft: Color

    public let cardNeutral: Color
    public let cardElevated: Color
    public let glassDockSolid: Color
    public let borderHairline: Color

    public let textPrimary: Color
    public let textSecondary: Color
    public let textMuted: Color
    public let shadowColor: Color

    public let qualifiedText: Color
    public let qualifiedBg: Color
    public let streakText: Color
    public let streakBg: Color
    public let destructive: Color

    public let timerAmberStart: Color
    public let timerAmberEnd: Color

    public var skyGradientColors: [Color] { [skyTop, skyMid, skyBottom] }

    public var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentGradientStart, accentGradientEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public var timerAmberGradient: LinearGradient {
        LinearGradient(
            colors: [timerAmberStart, timerAmberEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Unified companion-reading indicator color across Today, Stats, and Poster.
    /// Switches to emerald in Afternoon mood so it never clashes with warm-orange accent.
    public var companionColor: Color {
        isAfternoon ? Color(hex: "#10B981") : Color(hex: "#F59E0B")
    }

    public var companionGradientColors: [Color] {
        isAfternoon
            ? [Color(hex: "#34D399"), Color(hex: "#10B981")]
            : [Color(hex: "#FBC16E"), Color(hex: "#F59E0B")]
    }

    public var companionText: Color {
        isAfternoon ? qualifiedText : streakText
    }

    private static let morningPalette = SkyPalette(
        mood: .morning,
        isNight: false,
        isAfternoon: false,
        canvas: Color(hex: "#FFFFFF"),
        skyTop: Color(hex: "#DDEEFF"),
        skyMid: Color(hex: "#EFF7FF"),
        skyBottom: Color(hex: "#FFFFFF"),
        sunGlow: Color(hex: "#FFFCE4", alpha: 0.78),
        cloud: Color(hex: "#FFFFFF", alpha: 0.56),
        accent: Color(hex: "#2563EB"),
        accentGradientStart: Color(hex: "#4F8BFF"),
        accentGradientEnd: Color(hex: "#2563EB"),
        accentSoft: Color(hex: "#E8F2FF"),
        cardNeutral: Color(hex: "#F4F7FC"),
        cardElevated: Color(hex: "#FFFFFF", alpha: 0.96),
        glassDockSolid: Color(hex: "#FFFFFF", alpha: 0.92),
        borderHairline: Color.black.opacity(0.05),
        textPrimary: Color(hex: "#111216"),
        textSecondary: Color(hex: "#64748B"),
        textMuted: Color(hex: "#CBD5E1"),
        shadowColor: Color(hex: "#2563EB", alpha: 0.08),
        qualifiedText: Color(hex: "#15803D"),
        qualifiedBg: Color(hex: "#DDF7E8"),
        streakText: Color(hex: "#B45309"),
        streakBg: Color(hex: "#FFF5E6"),
        destructive: Color(hex: "#EF4444"),
        timerAmberStart: Color(hex: "#FBBF24"),
        timerAmberEnd: Color(hex: "#EA580C")
    )

    private static let afternoonPalette = SkyPalette(
        mood: .afternoon,
        isNight: false,
        isAfternoon: true,
        canvas: Color(hex: "#FFFAF4"),
        skyTop: Color(hex: "#FFE6C7"),
        skyMid: Color(hex: "#FFF4E6"),
        skyBottom: Color(hex: "#FFFCF8"),
        sunGlow: Color(hex: "#FFF1B4", alpha: 0.92),
        cloud: Color(hex: "#FFFFFF", alpha: 0.62),
        accent: Color(hex: "#EA580C"),
        accentGradientStart: Color(hex: "#FB923C"),
        accentGradientEnd: Color(hex: "#EA580C"),
        accentSoft: Color(hex: "#FFF1E4"),
        cardNeutral: Color(hex: "#FFF5EB"),
        cardElevated: Color(hex: "#FFFFFF", alpha: 0.96),
        glassDockSolid: Color(hex: "#FFFAF4", alpha: 0.94),
        borderHairline: Color(hex: "#AA6014", alpha: 0.08),
        textPrimary: Color(hex: "#111216"),
        textSecondary: Color(hex: "#786452"),
        textMuted: Color(hex: "#D6C5B5"),
        shadowColor: Color(hex: "#AA6014", alpha: 0.09),
        qualifiedText: Color(hex: "#15803D"),
        qualifiedBg: Color(hex: "#DDF7E8"),
        streakText: Color(hex: "#B45309"),
        streakBg: Color(hex: "#FFF5E6"),
        destructive: Color(hex: "#EF4444"),
        timerAmberStart: Color(hex: "#FBBF24"),
        timerAmberEnd: Color(hex: "#EA580C")
    )

    private static let nightPalette = SkyPalette(
        mood: .night,
        isNight: true,
        isAfternoon: false,
        canvas: Color(hex: "#0D1426"),
        skyTop: Color(hex: "#101A3B"),
        skyMid: Color(hex: "#1A2852"),
        skyBottom: Color(hex: "#0D1426"),
        sunGlow: Color(hex: "#FDE68A", alpha: 0.22),
        cloud: Color(hex: "#94A3B8", alpha: 0.08),
        accent: Color(hex: "#60A5FA"),
        accentGradientStart: Color(hex: "#3B82F6"),
        accentGradientEnd: Color(hex: "#2563EB"),
        accentSoft: Color(hex: "#3B82F6", alpha: 0.18),
        cardNeutral: Color(hex: "#162238"),
        cardElevated: Color(hex: "#162238", alpha: 0.92),
        glassDockSolid: Color(hex: "#121D33", alpha: 0.94),
        borderHairline: Color.white.opacity(0.07),
        textPrimary: Color.white,
        textSecondary: Color.white.opacity(0.58),
        textMuted: Color.white.opacity(0.22),
        shadowColor: Color.black.opacity(0.36),
        qualifiedText: Color(hex: "#34D399"),
        qualifiedBg: Color(hex: "#152B33"),
        streakText: Color(hex: "#FCD34D"),
        streakBg: Color(hex: "#2E251F"),
        destructive: Color(hex: "#F87171"),
        timerAmberStart: Color(hex: "#FBBF24"),
        timerAmberEnd: Color(hex: "#EA580C")
    )

    public static func palette(for mood: SkyMood) -> SkyPalette {
        switch mood {
        case .morning: return morningPalette
        case .afternoon: return afternoonPalette
        case .night: return nightPalette
        }
    }
}

public extension SkyMood {
    var palette: SkyPalette { SkyPalette.palette(for: self) }

    var shortLabel: String {
        switch self {
        case .morning: return "晴空"
        case .afternoon: return "暖阳"
        case .night: return "星空"
        }
    }

    var scheduleHint: String {
        switch self {
        case .morning: return "05:00–13:59"
        case .afternoon: return "14:00–18:59"
        case .night: return "19:00–04:59"
        }
    }
}

// MARK: - Plan A: 5 Semantic Content Categories (Extensions on Core CategoryKey)

public extension CategoryKey {
    var fullLabel: String {
        switch self {
        case .animation: return "动画"
        case .storybook: return "故事绘本"
        case .graded: return "分级阅读"
        case .app: return "融合 APP"
        case .explore: return "趣味拓展"
        }
    }

    var assetName: String {
        switch self {
        case .animation: return AppAsset.categoryAnimation
        case .storybook: return AppAsset.categoryStorybook
        case .graded: return AppAsset.categoryGraded
        case .app: return AppAsset.categoryApp
        case .explore: return AppAsset.categoryExplore
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .animation: return "tv.fill"
        case .storybook: return "book.closed.fill"
        case .graded: return "books.vertical.fill"
        case .app: return "ipad.landscape"
        case .explore: return "sparkles"
        }
    }

    func tileColor(isNight: Bool) -> Color {
        switch self {
        case .animation: return isNight ? Color(hex: "#1B2E4E") : Color(hex: "#EBF4FF")
        case .storybook: return isNight ? Color(hex: "#2E251F") : Color(hex: "#FFF4E8")
        case .graded: return isNight ? Color(hex: "#232445") : Color(hex: "#F2F0FF")
        case .app: return isNight ? Color(hex: "#162F2B") : Color(hex: "#EBF9F2")
        case .explore: return isNight ? Color(hex: "#182D42") : Color(hex: "#EAF7FE")
        }
    }

    func accentColor(isNight: Bool) -> Color {
        switch self {
        case .animation: return isNight ? Color(hex: "#93C5FD") : Color(hex: "#1D4ED8")
        case .storybook: return isNight ? Color(hex: "#FCD34D") : Color(hex: "#B45309")
        case .graded: return isNight ? Color(hex: "#C7D2FE") : Color(hex: "#4F46E5")
        case .app: return isNight ? Color(hex: "#6EE7B7") : Color(hex: "#0F766E")
        case .explore: return isNight ? Color(hex: "#7DD3FC") : Color(hex: "#0369A1")
        }
    }

    var gradientColors: [Color] {
        switch self {
        case .animation: return [Color(hex: "#5B9BFF"), Color(hex: "#2563EB")]
        case .storybook: return [Color(hex: "#FBC16E"), Color(hex: "#F59E0B")]
        case .graded: return [Color(hex: "#A5B4FC"), Color(hex: "#6E7DF4")]
        case .app: return [Color(hex: "#6BD8B0"), Color(hex: "#2BB383")]
        case .explore: return [Color(hex: "#7DD3FC"), Color(hex: "#38A3E8")]
        }
    }
}

// MARK: - Light Plan B: 7 Stage Micro-Themes

public struct StageThemeStyle: Sendable {
    public let id: String
    public let name: String
    public let themeName: String
    public let dot: Color
    public let pillLight: Color
    public let textLight: Color
    public let pillDark: Color
    public let textDark: Color
    public let gradientFrom: Color
    public let gradientTo: Color

    public func pillBackground(isNight: Bool) -> Color { isNight ? pillDark : pillLight }
    public func pillText(isNight: Bool) -> Color { isNight ? textDark : textLight }

    public static func style(for stageId: String) -> StageThemeStyle {
        switch stageId {
        case "stage-1":
            return StageThemeStyle(
                id: "stage-1", name: "常规 1", themeName: "晨空蓝",
                dot: Color(hex: "#2563EB"),
                pillLight: Color(hex: "#EAF3FF"), textLight: Color(hex: "#1D4ED8"),
                pillDark: Color(hex: "#2563EB", alpha: 0.24), textDark: Color(hex: "#93C5FD"),
                gradientFrom: Color(hex: "#5B9BFF"), gradientTo: Color(hex: "#2563EB")
            )
        case "stage-2":
            return StageThemeStyle(
                id: "stage-2", name: "常规 2", themeName: "暖杏橙",
                dot: Color(hex: "#F59E0B"),
                pillLight: Color(hex: "#FFF3E4"), textLight: Color(hex: "#B45309"),
                pillDark: Color(hex: "#D97706", alpha: 0.22), textDark: Color(hex: "#FCD34D"),
                gradientFrom: Color(hex: "#FBC16E"), gradientTo: Color(hex: "#F59E0B")
            )
        case "stage-3":
            return StageThemeStyle(
                id: "stage-3", name: "常规 3", themeName: "柔薄荷",
                dot: Color(hex: "#10B981"),
                pillLight: Color(hex: "#E8F8F0"), textLight: Color(hex: "#0F766E"),
                pillDark: Color(hex: "#059669", alpha: 0.22), textDark: Color(hex: "#6EE7B7"),
                gradientFrom: Color(hex: "#6BD8B0"), gradientTo: Color(hex: "#2BB383")
            )
        case "stage-4":
            return StageThemeStyle(
                id: "stage-4", name: "常规 4", themeName: "柔紫蓝",
                dot: Color(hex: "#6366F1"),
                pillLight: Color(hex: "#F1EEFF"), textLight: Color(hex: "#4F46E5"),
                pillDark: Color(hex: "#6366F1", alpha: 0.24), textDark: Color(hex: "#C7D2FE"),
                gradientFrom: Color(hex: "#A5B4FC"), gradientTo: Color(hex: "#6E7DF4")
            )
        case "stage-5":
            return StageThemeStyle(
                id: "stage-5", name: "常规 5", themeName: "冰川青",
                dot: Color(hex: "#0284C7"),
                pillLight: Color(hex: "#E7F6FE"), textLight: Color(hex: "#0369A1"),
                pillDark: Color(hex: "#0284C7", alpha: 0.24), textDark: Color(hex: "#7DD3FC"),
                gradientFrom: Color(hex: "#7DD3FC"), gradientTo: Color(hex: "#38A3E8")
            )
        case "stage-6":
            return StageThemeStyle(
                id: "stage-6", name: "常规 6", themeName: "柔樱粉",
                dot: Color(hex: "#DB2777"),
                pillLight: Color(hex: "#FFF0F5"), textLight: Color(hex: "#BE185D"),
                pillDark: Color(hex: "#DB2777", alpha: 0.22), textDark: Color(hex: "#F9A8D4"),
                gradientFrom: Color(hex: "#F472B6"), gradientTo: Color(hex: "#DB2777")
            )
        case "stage-bridge":
            return StageThemeStyle(
                id: "stage-bridge", name: "准桥梁", themeName: "暖琥珀金",
                dot: Color(hex: "#D97706"),
                pillLight: Color(hex: "#FEF6E4"), textLight: Color(hex: "#92400E"),
                pillDark: Color(hex: "#B45309", alpha: 0.24), textDark: Color(hex: "#FDE68A"),
                gradientFrom: Color(hex: "#FBBF24"), gradientTo: Color(hex: "#D97706")
            )
        default:
            return StageThemeStyle(
                id: stageId, name: "其他拓展", themeName: "晴空青",
                dot: Color(hex: "#0EA5E9"),
                pillLight: Color(hex: "#EAF7FE"), textLight: Color(hex: "#0369A1"),
                pillDark: Color(hex: "#0EA5E9", alpha: 0.22), textDark: Color(hex: "#7DD3FC"),
                gradientFrom: Color(hex: "#7DD3FC"), gradientTo: Color(hex: "#38A3E8")
            )
        }
    }
}

public extension RoadmapStage {
    var themeStyle: StageThemeStyle { StageThemeStyle.style(for: id) }
}

// MARK: - Concentric Radii & Spacing Constants (docs/MOTION.md)

public enum AppRadius {
    public static let hero: CGFloat = 28
    public static let bridge: CGFloat = 26
    public static let card: CGFloat = 24
    public static let tile: CGFloat = 22
    public static let row: CGFloat = 20
    public static let strip: CGFloat = 16
    public static let innerIcon: CGFloat = 12

    public static func concentric(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(6, outer - padding)
    }
}

public enum AppSpacing {
    public static let unit: CGFloat = 4
    public static let pageHorizontal: CGFloat = 20
    public static let sectionGap: CGFloat = 16
    public static let gridGutter: CGFloat = 12
    public static let bottomScrollClearance: CGFloat = 148
    public static let collapsedDockHeight: CGFloat = 48
}

// MARK: - Semantic Typography Scale (700 / 600 / 500 / 400 + Micro-Typography)
//
// Design rules (aligned with docs/DESIGN.md & shared/design_tokens.json):
// 1. `.rounded` is reserved exclusively for pure display/KPI numbers so Chinese + English text
//    stays optically unified in SF Pro + PingFang SC.
// 2. Introduce Regular (400) for prose & metadata to reduce typographic density ("版面灰度").
// 3. Eliminate fractional (.5pt) and sub-11pt ant-text sizes across the app.
// 4. Apply tight negative tracking on large display/heading text and comfortable lineSpacing on prose.

public struct AppTextStyle: Sendable {
    public let font: Font
    public let tracking: CGFloat
    public let lineSpacing: CGFloat
    public let monospacedDigits: Bool

    public init(
        font: Font,
        tracking: CGFloat = 0,
        lineSpacing: CGFloat = 0,
        monospacedDigits: Bool = false
    ) {
        self.font = font
        self.tracking = tracking
        self.lineSpacing = lineSpacing
        self.monospacedDigits = monospacedDigits
    }

    // Display & Numeric Metrics (.rounded + monospaced digits)
    public static let heroClock = AppTextStyle(
        font: AppTypography.heroClock, tracking: -1.2, lineSpacing: 0, monospacedDigits: true
    )
    public static let heroMetric = AppTextStyle(
        font: AppTypography.heroMetric, tracking: -1.0, lineSpacing: 0, monospacedDigits: true
    )
    public static let displayClock = AppTextStyle(
        font: AppTypography.displayClock, tracking: -0.8, lineSpacing: 0, monospacedDigits: true
    )
    public static let metricHero = AppTextStyle(
        font: AppTypography.metricHero, tracking: -0.5, lineSpacing: 0, monospacedDigits: true
    )
    public static let metricCard = AppTextStyle(
        font: AppTypography.metricCard, tracking: -0.4, lineSpacing: 0, monospacedDigits: true
    )
    public static let metricCompact = AppTextStyle(
        font: AppTypography.metricCompact, tracking: -0.2, lineSpacing: 0, monospacedDigits: true
    )

    // UI Headings & Body Hierarchy (SF Pro + PingFang SC, never .rounded)
    public static let pageTitle = AppTextStyle(
        font: AppTypography.pageTitle, tracking: -0.5, lineSpacing: 2
    )
    public static let trackTitle = AppTextStyle(
        font: AppTypography.trackTitle, tracking: -0.3, lineSpacing: 3
    )
    public static let sectionTitle = AppTextStyle(
        font: AppTypography.sectionTitle, tracking: -0.2, lineSpacing: 2
    )
    public static let bodyStrong = AppTextStyle(
        font: AppTypography.bodyStrong, tracking: -0.1, lineSpacing: 3
    )
    public static let bodyCard = AppTextStyle(
        font: AppTypography.bodyCard, tracking: 0, lineSpacing: 3
    )
    public static let bodyRegular = AppTextStyle(
        font: AppTypography.bodyRegular, tracking: 0, lineSpacing: 4
    )
    public static let sublabelStrong = AppTextStyle(
        font: AppTypography.sublabelStrong, tracking: 0, lineSpacing: 2
    )
    public static let sublabel = AppTextStyle(
        font: AppTypography.sublabel, tracking: 0, lineSpacing: 2
    )
    public static let sublabelRegular = AppTextStyle(
        font: AppTypography.sublabelRegular, tracking: 0, lineSpacing: 3
    )
    public static let bodyMetaStrong = AppTextStyle(
        font: AppTypography.bodyMetaStrong, tracking: 0, lineSpacing: 2
    )
    public static let bodyMeta = AppTextStyle(
        font: AppTypography.bodyMeta, tracking: 0, lineSpacing: 3
    )
    public static let labelMicro = AppTextStyle(
        font: AppTypography.labelMicro, tracking: 0.1, lineSpacing: 1
    )
    public static let labelMicroStrong = AppTextStyle(
        font: AppTypography.labelMicroStrong, tracking: 0.1, lineSpacing: 1
    )
    public static let codeMono = AppTextStyle(
        font: AppTypography.codeMono, tracking: 0, lineSpacing: 3
    )
}

public extension View {
    @ViewBuilder
    func appTextStyle(_ style: AppTextStyle) -> some View {
        if style.monospacedDigits {
            self.font(style.font)
                .tracking(style.tracking)
                .lineSpacing(style.lineSpacing)
                .monospacedDigit()
        } else {
            self.font(style.font)
                .tracking(style.tracking)
                .lineSpacing(style.lineSpacing)
        }
    }
}

public enum AppTypography {
    // Pure Display / KPI Numbers (.rounded)
    public static let heroClock = Font.system(size: 64, weight: .bold, design: .rounded)
    public static let heroMetric = Font.system(size: 52, weight: .bold, design: .rounded)
    public static let displayClock = Font.system(size: 44, weight: .bold, design: .rounded)
    public static let metricHero = Font.system(size: 28, weight: .bold, design: .rounded)
    public static let metricCard = Font.system(size: 22, weight: .bold, design: .rounded)
    public static let metricCompact = Font.system(size: 16, weight: .bold, design: .rounded)

    // UI Headings & Body (default SF Pro + PingFang SC)
    public static let pageTitle = Font.system(size: 26, weight: .bold)
    public static let trackTitle = Font.system(size: 20, weight: .semibold)
    public static let sectionTitle = Font.system(size: 17, weight: .semibold)
    public static let bodyStrong = Font.system(size: 15, weight: .semibold)
    public static let bodyCard = Font.system(size: 15, weight: .medium)
    public static let bodyRegular = Font.system(size: 15, weight: .regular)
    public static let sublabelStrong = Font.system(size: 13, weight: .semibold)
    public static let sublabel = Font.system(size: 13, weight: .medium)
    public static let sublabelRegular = Font.system(size: 13, weight: .regular)
    public static let bodyMetaStrong = Font.system(size: 12, weight: .semibold)
    public static let bodyMeta = Font.system(size: 12, weight: .regular)
    public static let labelMicro = Font.system(size: 11, weight: .medium)
    public static let labelMicroStrong = Font.system(size: 11, weight: .semibold)
    public static let codeMono = Font.system(size: 12, weight: .regular, design: .monospaced)
}

// MARK: - Physics Spring Presets (docs/MOTION.md)

public enum AppSpring {
    /// Zero-delay, zero-overshoot finger tracking (900, 50)
    public static let follow = Animation.interpolatingSpring(mass: 1, stiffness: 900, damping: 50)
    /// Restrained single settle after release (280, 22)
    public static let settle = Animation.interpolatingSpring(mass: 1, stiffness: 280, damping: 22)
    /// Smooth calm layout morph / sheet / dock collapse (260, 24)
    public static let soft = Animation.interpolatingSpring(mass: 1, stiffness: 260, damping: 24)
    /// Leading edge of elastic dock pill (620, 36)
    public static let lead = Animation.interpolatingSpring(mass: 1, stiffness: 620, damping: 36)
    /// Trailing edge of elastic dock pill (190, 19)
    public static let trail = Animation.interpolatingSpring(mass: 1, stiffness: 190, damping: 19)
    /// Playful confirmation pop for checkmarks / favorite heart (520, 16)
    public static let pop = Animation.interpolatingSpring(mass: 1, stiffness: 520, damping: 16)
    /// Zero-flicker cross-dissolve for mood / mascot / label swaps
    public static let xswap = Animation.easeOut(duration: 0.22)
}

// MARK: - Haptics Wrapper

@MainActor
public enum Haptics {
    public static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.prepare()
        gen.selectionChanged()
    }

    public static func light() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.prepare()
        gen.impactOccurred()
    }

    public static func medium() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.prepare()
        gen.impactOccurred()
    }

    public static func heavy() {
        let gen = UIImpactFeedbackGenerator(style: .heavy)
        gen.prepare()
        gen.impactOccurred()
    }

    public static func rigid() {
        let gen = UIImpactFeedbackGenerator(style: .rigid)
        gen.prepare()
        gen.impactOccurred()
    }

    public static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.success)
    }

    public static func warning() {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.warning)
    }
}

// MARK: - Interactive Button Style

public struct SpringPressButtonStyle: ButtonStyle {
    public var pressedScale: CGFloat = 0.95

    public init(pressedScale: CGFloat = 0.95) {
        self.pressedScale = pressedScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(AppSpring.follow, value: configuration.isPressed)
    }
}

// MARK: - Formatting Utilities

public func formatMMSS(_ seconds: Int) -> String {
    let clamped = max(0, seconds)
    let m = clamped / 60
    let s = clamped % 60
    return String(format: "%02d:%02d", m, s)
}

public func formatMMSS(_ seconds: Double) -> String {
    formatMMSS(Int(seconds.rounded(.down)))
}

public func formatHours(_ hours: Double) -> String {
    if hours >= 100 {
        return String(format: "%.0f", hours)
    }
    let rounded = (hours * 10).rounded() / 10
    if rounded.truncatingRemainder(dividingBy: 1) == 0 {
        return String(format: "%.0f", rounded)
    }
    return String(format: "%.1f", rounded)
}

public func formatBytes(_ bytes: Int64) -> String {
    let kb = Double(bytes) / 1024.0
    if kb < 1024 {
        return String(format: "%.0f KB", max(0, kb))
    }
    let mb = kb / 1024.0
    if mb < 1024 {
        return String(format: "%.1f MB", mb)
    }
    let gb = mb / 1024.0
    return String(format: "%.2f GB", gb)
}
