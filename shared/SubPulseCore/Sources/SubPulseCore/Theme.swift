import SwiftUI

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
    public static let warningAmber = Color(red: 217.0 / 255.0, green: 147.0 / 255.0, blue: 42.0 / 255.0)
    public static let criticalRed = Color(red: 214.0 / 255.0, green: 79.0 / 255.0, blue: 79.0 / 255.0)

    public static func color(for status: TrafficStatusLevel, primary: Color = forestGreen) -> Color {
        switch status {
        case .normal: return primary
        case .warning: return warningAmber
        case .critical: return criticalRed
        case .unknown: return .secondary
        }
    }
}
