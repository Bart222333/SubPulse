import SwiftUI
import SubPulseCore

/// 三端统一的大圆角视觉 Token（对齐 Android Material 3 柔和卡片风格）
enum CardPalette {
    static let pageBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 17.0 / 255.0, green: 20.0 / 255.0, blue: 19.0 / 255.0, alpha: 1)
            : UIColor(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 244.0 / 255.0, alpha: 1)
    })

    static let cardSurface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 27.0 / 255.0, green: 31.0 / 255.0, blue: 29.0 / 255.0, alpha: 1)
            : UIColor.white
    })

    static let tileSurface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 37.0 / 255.0, green: 42.0 / 255.0, blue: 39.0 / 255.0, alpha: 1)
            : UIColor(red: 240.0 / 255.0, green: 243.0 / 255.0, blue: 241.0 / 255.0, alpha: 1)
    })
}

/// 卡片内部嵌套的圆角数据小块（对齐 Android NestedMetricTile）
struct MetricTile: View {
    let label: String
    let value: String
    var valueColor: Color = .primary
    let subText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundColor(valueColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subText)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(CardPalette.tileSurface)
        )
    }
}

/// 胶囊状态徽标（对齐 Android StatusPill）
struct CardStatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.13), in: Capsule())
    }
}

/// API 用量独立大圆角卡片（Wokey / DeepSeek），与 Android 视觉语言 100% 一致
struct ApiCardRow: View {
    let provider: ApiProvider
    let snapshot: ApiUsageSnapshot
    let hasKey: Bool
    let isRefreshing: Bool
    let accentColor: Color
    let isExpanded: Bool
    let onOpenSettings: () -> Void
    let onRefresh: () -> Void

    private var statusColor: Color {
        if snapshot.isAvailable == false { return AppTheme.criticalRed }
        if snapshot.isLowBalance { return AppTheme.warningAmber }
        if snapshot.lastError != nil { return AppTheme.warningAmber }
        return accentColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(hasKey ? statusColor : Color.secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                Text(provider.displayName)
                    .font(.system(size: 15.5, weight: .semibold))
                    .lineLimit(1)
                CardStatusPill(text: "API", color: accentColor)
                Spacer()
                if hasKey && snapshot.isLowBalance {
                    CardStatusPill(text: "余额偏低", color: AppTheme.warningAmber)
                }
                if hasKey {
                    if isRefreshing {
                        ProgressView()
                            .scaleEffect(0.75)
                            .frame(width: 28, height: 28)
                    } else {
                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !hasKey {
                HStack(spacing: 8) {
                    Text("未填写 API Key，填写后显示余额与用量")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("去设置填写", action: onOpenSettings)
                        .font(.caption.weight(.medium))
                        .buttonStyle(.borderedProminent)
                        .tint(accentColor)
                }
            } else {
                let todaySpend = snapshot.todayUsed ?? snapshot.todaySpend()
                HStack(spacing: 10) {
                    MetricTile(
                        label: "余额",
                        value: MoneyFormatter.format(snapshot.balance, currency: snapshot.currency),
                        valueColor: .primary,
                        subText: provider == .wokey
                            ? "已用 \(MoneyFormatter.format(snapshot.totalUsed, currency: snapshot.currency))"
                            : (snapshot.isAvailable == false ? "账户不可用" : "账户可用")
                    )
                    MetricTile(
                        label: "今日花费",
                        value: MoneyFormatter.format(todaySpend, currency: snapshot.currency),
                        valueColor: snapshot.isAvailable == false ? AppTheme.criticalRed : accentColor,
                        subText: provider == .wokey
                            ? (snapshot.requestCount.map { "\($0) 次请求" } ?? "请求数 --")
                            : "按余额差值推算"
                    )
                }

                if let error = snapshot.lastError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(AppTheme.warningAmber)
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }

                if isExpanded {
                    spendTrendSection
                }

                footerLine
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(CardPalette.cardSurface)
                .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    @ViewBuilder
    private var footerLine: some View {
        let rel = snapshot.lastUpdated.map { DailyUsageHelper.relativeTimeString(for: $0) } ?? ""
        if provider == .wokey {
            HStack(spacing: 8) {
                Text("输入 \(MoneyFormatter.formatTokens(snapshot.inputTokens)) · 输出 \(MoneyFormatter.formatTokens(snapshot.outputTokens)) token")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !rel.isEmpty {
                    Text(rel)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.75))
                }
            }
        } else if !rel.isEmpty {
            HStack {
                Spacer()
                Text(rel)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary.opacity(0.75))
            }
        }
    }

    private var spendTrendSection: some View {
        let points = snapshot.recentDailySpend(days: 7)
        let maxVal = max(0.0001, points.map(\.amount).max() ?? 0)

        return VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                Text("近 7 天花费")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text("按余额差值推算")
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.8))
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(points) { pt in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(pt.amount > 0 ? accentColor.opacity(0.85) : Color.secondary.opacity(0.15))
                            .frame(height: max(3, CGFloat(pt.amount / maxVal) * 34))
                        Text(pt.shortLabel)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 48, alignment: .bottom)
        }
        .padding(.top, 2)
    }
}
