import SwiftUI

/// 遵循 Apple HIG 的配色与设计 Token（融入低饱和度森林绿 #4e9a7e）
enum AppTheme {
    /// 主品牌色：低饱和度森林绿 #4e9a7e
    static let forestGreen = Color(red: 78.0 / 255.0, green: 154.0 / 255.0, blue: 126.0 / 255.0)
    /// 预警色：柔和琥珀黄
    static let warningAmber = Color(red: 217.0 / 255.0, green: 147.0 / 255.0, blue: 42.0 / 255.0)
    /// 危险色：柔和珊瑚红
    static let criticalRed = Color(red: 214.0 / 255.0, green: 79.0 / 255.0, blue: 79.0 / 255.0)

    static func color(for status: TrafficStatusLevel) -> Color {
        switch status {
        case .normal: return forestGreen
        case .warning: return warningAmber
        case .critical: return criticalRed
        case .unknown: return .secondary
        }
    }
}
