package com.subpulse.android

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.WarningAmber
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** API 用量卡片（Wokey / DeepSeek），视觉语言与机场卡片一致 */
@Composable
fun ApiCard(
    provider: ApiProvider,
    snapshot: ApiUsageSnapshot,
    hasKey: Boolean,
    isRefreshing: Boolean,
    primaryColor: Color,
    onOpenSettings: () -> Unit,
    onRefresh: () -> Unit
) {
    var expanded by remember(provider) { mutableStateOf(false) }
    val warningColor = resolvedWarningAmber()
    val statusColor = when {
        snapshot.isAvailable == false -> AppColors.CriticalRed
        snapshot.isLowBalance -> warningColor
        snapshot.lastError != null -> warningColor
        else -> primaryColor
    }

    Surface(
        shape = RoundedCornerShape(26.dp),
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 1.5.dp,
        modifier = Modifier
            .fillMaxWidth()
            .clickable(enabled = hasKey) { expanded = !expanded }
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(
                            if (hasKey) statusColor
                            else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f)
                        )
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    text = provider.displayName,
                    fontSize = 15.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.width(6.dp))
                StatusPill("API", primaryColor)
                Spacer(Modifier.weight(1f))
                if (hasKey && snapshot.isLowBalance) {
                    StatusPill("余额偏低", warningColor)
                    Spacer(Modifier.width(6.dp))
                }
                if (hasKey) {
                    if (isRefreshing) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            strokeWidth = 2.dp,
                            color = primaryColor
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .clip(CircleShape)
                                .clickable { onRefresh() },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Refresh,
                                contentDescription = "刷新 API 用量",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }

            Spacer(Modifier.height(10.dp))

            if (!hasKey) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "未填写 API Key，填写后显示余额与用量",
                        fontSize = 12.5.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f)
                    )
                    Spacer(Modifier.width(8.dp))
                    Button(
                        onClick = onOpenSettings,
                        colors = ButtonDefaults.buttonColors(containerColor = primaryColor)
                    ) {
                        Text("去设置填写", fontSize = 12.5.sp)
                    }
                }
            } else {
                val todaySpend = snapshot.todayUsed ?: snapshot.todaySpend()
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    NestedMetricTile(
                        label = "余额",
                        value = MoneyFormatter.format(snapshot.balance, snapshot.currency),
                        valueColor = MaterialTheme.colorScheme.onSurface,
                        subText = when (provider) {
                            ApiProvider.WOKEY -> "已用 ${MoneyFormatter.format(snapshot.totalUsed, snapshot.currency)}"
                            ApiProvider.DEEPSEEK ->
                                if (snapshot.isAvailable == false) "账户不可用" else "账户可用"
                        },
                        modifier = Modifier.weight(1f)
                    )
                    NestedMetricTile(
                        label = "今日花费",
                        value = MoneyFormatter.format(todaySpend, snapshot.currency),
                        valueColor = if (snapshot.isAvailable == false) AppColors.CriticalRed
                        else MaterialTheme.colorScheme.onSurface,
                        subText = when (provider) {
                            ApiProvider.WOKEY -> snapshot.requestCount?.let { "$it 次请求" } ?: "请求数 --"
                            ApiProvider.DEEPSEEK -> "按余额差值推算"
                        },
                        modifier = Modifier.weight(1f)
                    )
                }

                val rel = ByteFormatter.relativeTime(snapshot.lastUpdatedMillis)

                snapshot.lastError?.let { error ->
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Rounded.WarningAmber,
                            contentDescription = null,
                            tint = warningColor,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = error,
                            fontSize = 12.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                if (expanded) {
                    Spacer(Modifier.height(12.dp))
                    ApiSpendTrend(snapshot = snapshot, primaryColor = primaryColor)
                }

                if (provider == ApiProvider.WOKEY) {
                    Spacer(Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "输入 ${MoneyFormatter.formatTokens(snapshot.inputTokens)} · 输出 ${MoneyFormatter.formatTokens(snapshot.outputTokens)} token",
                            fontSize = 11.5.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        if (rel.isNotEmpty()) {
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = rel,
                                fontSize = 11.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.72f)
                            )
                        }
                    }
                } else if (rel.isNotEmpty()) {
                    Spacer(Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.End
                    ) {
                        Text(
                            text = rel,
                            fontSize = 11.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.72f)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ApiSpendTrend(snapshot: ApiUsageSnapshot, primaryColor: Color) {
    val points = snapshot.recentDailySpend(days = 7)
    val maxVal = maxOf(0.0001, points.maxOfOrNull { it.amount } ?: 0.0)

    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(
                text = "近 7 天花费",
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                text = "按余额差值推算",
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.72f)
            )
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(52.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            points.forEach { pt ->
                Column(
                    modifier = Modifier.weight(1f),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Bottom
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(maxOf(3f, (pt.amount / maxVal).toFloat() * 36f).dp)
                            .clip(RoundedCornerShape(3.dp))
                            .background(
                                if (pt.amount > 0) primaryColor.copy(alpha = 0.85f)
                                else MaterialTheme.colorScheme.surfaceVariant
                            )
                    )
                    Spacer(Modifier.height(3.dp))
                    Text(
                        text = pt.shortLabel,
                        fontSize = 9.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.72f)
                    )
                }
            }
        }
    }
}
