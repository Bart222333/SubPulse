import SwiftUI
import SubPulseCore

/// API 用量卡片（Wokey / DeepSeek），视觉语言与机场卡片一致
struct ApiCardView: View {
    let provider: ApiProvider
    let snapshot: ApiUsageSnapshot
    let hasKey: Bool
    let isRefreshing: Bool
    let accentColor: Color
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpenSettings: () -> Void
    let onRefresh: () -> Void

    private var statusColor: Color {
        if snapshot.isAvailable == false { return AppTheme.criticalRed }
        if snapshot.isLowBalance { return AppTheme.warningAmber }
        if snapshot.lastError != nil { return AppTheme.warningAmber }
        return accentColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(hasKey ? statusColor : Color.secondary.opacity(0.4))
                    .frame(width: 7, height: 7)

                Text(provider.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                Text("API")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(accentColor.opacity(0.12), in: Capsule())

                Spacer()

                if hasKey && snapshot.isLowBalance {
                    Text("余额偏低")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AppTheme.warningAmber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.warningAmber.opacity(0.14), in: Capsule())
                }

                if hasKey {
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.borderless)
                        .help("刷新 API 用量")
                    }
                }
            }

            if !hasKey {
                HStack(spacing: 8) {
                    Text("未填写 API Key，填写后显示余额与用量")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("去设置填写", action: onOpenSettings)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(accentColor)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("余额")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(MoneyFormatter.format(snapshot.balance, currency: snapshot.currency))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(snapshot.isLowBalance ? AppTheme.warningAmber : .primary)
                        .monospacedDigit()
                    Spacer()
                    if let updated = snapshot.lastUpdated {
                        Text(DailyUsageHelper.relativeTimeString(for: updated))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }

                if let err = snapshot.lastError {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(AppTheme.warningAmber)
                        Text(err)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                detailLines

                if isExpanded {
                    spendTrendSection
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    snapshot.isLowBalance && hasKey
                        ? AppTheme.warningAmber.opacity(0.45)
                        : Color.primary.opacity(0.06),
                    lineWidth: snapshot.isLowBalance && hasKey ? 1 : 0.5
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if hasKey { onToggleExpand() }
        }
    }

    @ViewBuilder
    private var detailLines: some View {
        switch provider {
        case .wokey:
            HStack {
                Text("已用 \(MoneyFormatter.format(snapshot.totalUsed, currency: snapshot.currency))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if let count = snapshot.requestCount {
                    Text("\(count) 次请求")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            HStack {
                Text("输入 \(MoneyFormatter.formatTokens(snapshot.inputTokens)) · 输出 \(MoneyFormatter.formatTokens(snapshot.outputTokens)) token")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Text("今日 \(MoneyFormatter.format(snapshot.todayUsed ?? snapshot.todaySpend(), currency: snapshot.currency))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .deepseek:
            HStack {
                if snapshot.isAvailable == false {
                    Text("账户不可用（余额不足或已停用）")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.criticalRed)
                } else {
                    Text("账户可用")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("今日花费约 \(MoneyFormatter.format(snapshot.todaySpend(), currency: snapshot.currency))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var spendTrendSection: some View {
        let points = snapshot.recentDailySpend(days: 7)
        let maxVal = max(0.0001, points.map(\.amount).max() ?? 0)

        return VStack(alignment: .leading, spacing: 6) {
            Divider().opacity(0.5)
            HStack {
                Text("近 7 天花费")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("按余额差值推算")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(points) { pt in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(pt.amount > 0 ? accentColor.opacity(0.85) : Color.primary.opacity(0.1))
                            .frame(height: max(3, CGFloat(pt.amount / maxVal) * 32))
                        Text(pt.shortLabel)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(pt.dateKey)：\(MoneyFormatter.format(pt.amount, currency: snapshot.currency))")
                }
            }
            .frame(height: 46, alignment: .bottom)
        }
        .padding(.top, 2)
    }
}
