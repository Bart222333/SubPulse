import SwiftUI
import SubPulseCore

/// API 用量卡片行（Wokey / DeepSeek），视觉语言与机场卡片一致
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
            HStack {
                Circle()
                    .fill(hasKey ? statusColor : Color.secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                Text(provider.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text("API")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(accentColor.opacity(0.12))
                    .clipShape(Capsule())
                Spacer()
                if hasKey && snapshot.isLowBalance {
                    Text("余额偏低")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(AppTheme.warningAmber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.warningAmber.opacity(0.14))
                        .clipShape(Capsule())
                }
                if hasKey {
                    if isRefreshing {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !hasKey {
                HStack {
                    Text("未填写 API Key，填写后显示余额与用量")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("去设置填写", action: onOpenSettings)
                        .font(.caption.weight(.medium))
                        .buttonStyle(.bordered)
                        .tint(accentColor)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("余额")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(MoneyFormatter.format(snapshot.balance, currency: snapshot.currency))
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundColor(snapshot.isLowBalance ? AppTheme.warningAmber : .primary)
                        .monospacedDigit()
                    Spacer()
                    if let updated = snapshot.lastUpdated {
                        Text(DailyUsageHelper.relativeTimeString(for: updated))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                if let error = snapshot.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(AppTheme.criticalRed)
                        .lineLimit(2)
                }

                detailLines

                if isExpanded {
                    spendTrendSection
                }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var detailLines: some View {
        switch provider {
        case .wokey:
            HStack {
                Text("已用 \(MoneyFormatter.format(snapshot.totalUsed, currency: snapshot.currency))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Spacer()
                if let count = snapshot.requestCount {
                    Text("\(count) 次请求")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
            }
            HStack {
                Text("输入 \(MoneyFormatter.formatTokens(snapshot.inputTokens)) · 输出 \(MoneyFormatter.formatTokens(snapshot.outputTokens)) token")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Spacer()
                Text("今日 \(MoneyFormatter.format(snapshot.todayUsed ?? snapshot.todaySpend(), currency: snapshot.currency))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
        case .deepseek:
            HStack {
                if snapshot.isAvailable == false {
                    Text("账户不可用（余额不足或已停用）")
                        .font(.caption.weight(.medium))
                        .foregroundColor(AppTheme.criticalRed)
                } else {
                    Text("账户可用")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text("今日花费约 \(MoneyFormatter.format(snapshot.todaySpend(), currency: snapshot.currency))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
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
                    .foregroundColor(.secondary)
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
