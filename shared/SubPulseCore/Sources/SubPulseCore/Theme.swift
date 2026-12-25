import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// 三端统一的低饱和度主题色预设
public enum ThemePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case forestGreen = "forest_green"
    case oceanBlue = "ocean_blue"
    case warmTerracotta = "warm_terracotta"
    case duskPurple = "dusk_purple"
    case slateGray = "slate_gray"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .forestGreen: return "森林绿"
        case .oceanBlue: return "静谧蓝"
        case .warmTerracotta: return "暖陶橙"
        case .duskPurple: return "暮山紫"
        case .slateGray: return "石墨灰"
        }
    }

    public var color: Color {
        switch self {
        case .forestGreen:
            return Color(red: 78.0 / 255.0, green: 154.0 / 255.0, blue: 126.0 / 255.0)
        case .oceanBlue:
            return Color(red: 61.0 / 255.0, green: 122.0 / 255.0, blue: 158.0 / 255.0)
        case .warmTerracotta:
            return Color(red: 200.0 / 255.0, green: 122.0 / 255.0, blue: 75.0 / 255.0)
        case .duskPurple:
            return Color(red: 123.0 / 255.0, green: 104.0 / 255.0, blue: 158.0 / 255.0)
        case .slateGray:
            return Color(red: 90.0 / 255.0, green: 101.0 / 255.0, blue: 112.0 / 255.0)
        }
    }

    public static func fromKey(_ key: String?) -> ThemePreset {
        guard let key = key else { return .forestGreen }
        return ThemePreset(rawValue: key) ?? .forestGreen
    }
}

/// 设计 Token（兼容原有 AppTheme.forestGreen 调用）
public enum AppTheme {
    public static let forestGreen = ThemePreset.forestGreen.color

    /// 用量警告色：原橙色 #D9932A 在浅色底上对比度仅约 2.4:1，眨眼又看不清。
    /// 改为低饱和深橄榄绿，浅色 #3F6212（对白约 7.1:1）、深色 #A3C585（对深底约 8.6:1），
    /// 柔和但对比度足够；与正常态森林绿靠明暗和色相区分。
    public static let warningAmber = dynamicColor(
        light: (63, 98, 18),
        dark: (163, 197, 133)
    )

    /// DeepSeek 谷时徽标色：深绿，浅色 #1F6B4A（对白约 6.4:1）、深色 #5FBF94（对深底约 7.4:1）
    public static let valleyGreen = dynamicColor(
        light: (31, 107, 74),
        dark: (95, 191, 148)
    )

    /// DeepSeek 峰时徽标色：沉稳深琥珀（非亮橙），浅色 #7A5200（对白约 6.9:1）、深色 #E0B45C（对深底约 8.6:1）
    public static let peakAmber = dynamicColor(
        light: (122, 82, 0),
        dark: (224, 180, 92)
    )

    public static let criticalRed = Color(red: 214.0 / 255.0, green: 79.0 / 255.0, blue: 79.0 / 255.0)

    /// 浅色/深色模式自适应颜色（macOS / iOS）
    static func dynamicColor(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat(rgb.0) / 255.0,
                green: CGFloat(rgb.1) / 255.0,
                blue: CGFloat(rgb.2) / 255.0,
                alpha: 1
            )
        })
        #elseif os(iOS)
        return Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat(rgb.0) / 255.0,
                green: CGFloat(rgb.1) / 255.0,
                blue: CGFloat(rgb.2) / 255.0,
                alpha: 1
            )
        })
        #else
        return Color(
            red: Double(light.0) / 255.0,
            green: Double(light.1) / 255.0,
            blue: Double(light.2) / 255.0
        )
        #endif
    }

    public static func color(for status: TrafficStatusLevel, primary: Color = forestGreen) -> Color {
        switch status {
        case .normal: return primary
        case .warning: return warningAmber
        case .critical: return criticalRed
        case .unknown: return .secondary
        }
    }
}
