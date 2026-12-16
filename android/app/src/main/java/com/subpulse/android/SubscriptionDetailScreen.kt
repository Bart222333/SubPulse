package com.subpulse.android

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.OpenInBrowser
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarOutline
import androidx.compose.material.icons.rounded.WarningAmber
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.max
import kotlin.math.roundToInt

@Composable
fun SubscriptionDetailScreen(
    item: SubscriptionItem,
    isPrimary: Boolean,
    primaryColor: Color,
    isRefreshing: Boolean,
    onBack: () -> Unit,
    onSetPrimary: () -> Unit,
    onRefresh: () -> Unit,
    onCopyUrl: () -> Unit,
    onOpenWebsite: () -> Unit,
    onEdit: () -> Unit,
    onRequestDelete: () -> Unit
) {
    val statusColor = AppColors.statusColor(item.statusLevel, primaryColor)
    val animatedProgress by animateFloatAsState(
        targetValue = item.usageRatio ?: 0f,
        animationSpec = spring(dampingRatio = 0.85f, stiffness = 350f),
        label = "detail_progress"
    )
    val points = remember(item) { item.recentDailyUsage(7) }
    val maxVal = max(1L, points.maxOfOrNull { it.bytes } ?: 1L)
    val avg = remember(item) { item.averageDailyBytes(7) }
    val estDays = remember(item) { item.estimatedRemainingDays() }
    val relTime = ByteFormatter.relativeTime(item.lastUpdatedMillis)

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .statusBarsPadding()
            .navigationBarsPadding()
    ) {
        // 顶部栏
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Surface(
                onClick = onBack,
                shape = CircleShape,
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 1.dp,
                modifier = Modifier.size(40.dp)
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "返回",
                        modifier = Modifier.size(20.dp)
                    )
                }
            }

            Spacer(Modifier.width(12.dp))

            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = item.name,
                    fontFamily = PlusJakartaFamily,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = buildString {
                        append(if (isPrimary) "主机场" else "订阅详情")
                        if (relTime.isNotEmpty()) append(" · 更新于 $relTime")
                    },
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            Surface(
                onClick = onSetPrimary,
                shape = CircleShape,
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 1.dp,
                modifier = Modifier.size(40.dp)
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Icon(
                        imageVector = if (isPrimary) Icons.Rounded.Star else Icons.Rounded.StarOutline,
                        contentDescription = "设为主机场",
                        tint = if (isPrimary) primaryColor else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // 主流量大卡
            Surface(
                shape = RoundedCornerShape(26.dp),
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 1.5.dp,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(18.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = if (item.isUnlimitedTraffic) "已用总流量" else "剩余可用流量",
                            fontSize = 13.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        when {
                            isRefreshing -> CircularProgressIndicator(
                                modifier = Modifier.size(16.dp),
                                strokeWidth = 2.dp,
                                color = primaryColor
                            )
                            item.isUnlimitedTraffic -> StatusPill("不限流量", statusColor)
                            item.usageRatio != null -> StatusPill(
                                "已用 ${(item.usageRatio!! * 100).roundToInt()}%",
                                statusColor
                            )
                        }
                    }

                    Spacer(Modifier.height(6.dp))

                    Text(
                        text = when {
                            item.isUnlimitedTraffic -> ByteFormatter.format(item.usedBytes)
                            item.remainingBytes != null -> ByteFormatter.format(item.remainingBytes)
                            else -> "--"
                        },
                        fontFamily = PlusJakartaFamily,
                        fontSize = 32.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.5).sp,
                        color = MaterialTheme.colorScheme.onSurface
                    )

                    if (item.lastError != null) {
                        Spacer(Modifier.height(8.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                imageVector = Icons.Rounded.WarningAmber,
                                contentDescription = null,
                                tint = AppColors.WarningAmber,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = item.lastError,
                                fontSize = 12.5.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    } else if (!item.isUnlimitedTraffic) {
                        Spacer(Modifier.height(12.dp))
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(9.dp)
                                .clip(CircleShape)
                                .background(MaterialTheme.colorScheme.surfaceVariant)
                        ) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth(animatedProgress.coerceAtLeast(0.02f))
                                    .fillMaxHeight()
                                    .clip(CircleShape)
                                    .background(statusColor)
                            )
                        }
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = "已用 ${ByteFormatter.format(item.usedBytes)} / 总计 ${ByteFormatter.format(item.totalBytes)}",
                            fontSize = 12.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }

                    Spacer(Modifier.height(14.dp))

                    // 上传 / 下载分项小卡（FlClash 嵌套圆角）
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        NestedMetricTile(
                            label = "↑ 上传流量",
                            value = ByteFormatter.format(item.uploadBytes),
                            modifier = Modifier.weight(1f)
                        )
                        NestedMetricTile(
                            label = "↓ 下载流量",
                            value = ByteFormatter.format(item.downloadBytes),
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }

            // 近 7 天流量趋势卡
            Surface(
                shape = RoundedCornerShape(26.dp),
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 1.5.dp,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(18.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "近 7 天流量趋势",
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                        if (avg != null) {
                            Text(
                                text = "日均 ${ByteFormatter.format(avg)}" + if (estDays != null) " · 约可用 $estDays 天" else "",
                                fontSize = 11.5.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }

                    Spacer(Modifier.height(12.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        NestedMetricTile(
                            label = "今日消耗",
                            value = ByteFormatter.format(item.todayUsedBytes),
                            valueColor = statusColor,
                            modifier = Modifier.weight(1f)
                        )
                        NestedMetricTile(
                            label = "昨日消耗",
                            value = ByteFormatter.format(item.yesterdayUsedBytesAccurate),
                            modifier = Modifier.weight(1f)
                        )
                    }

                    Spacer(Modifier.height(16.dp))

                    // 柱状图与日期标签分两行布局，确保所有日期标签严格水平对齐
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(64.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.Bottom
                    ) {
                        points.forEachIndexed { idx, pt ->
                            val frac = (pt.bytes.toFloat() / maxVal.toFloat()).coerceIn(0f, 1f)
                            val isToday = idx == points.lastIndex
                            Box(
                                modifier = Modifier.weight(1f),
                                contentAlignment = Alignment.BottomCenter
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth(0.75f)
                                        .height((6f + frac * 54f).dp)
                                        .clip(RoundedCornerShape(topStart = 6.dp, topEnd = 6.dp, bottomStart = 3.dp, bottomEnd = 3.dp))
                                        .background(
                                            when {
                                                pt.bytes <= 0L -> MaterialTheme.colorScheme.surfaceVariant
                                                isToday -> statusColor
                                                else -> statusColor.copy(alpha = 0.45f)
                                            }
                                        )
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(6.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        points.forEachIndexed { idx, pt ->
                            val isToday = idx == points.lastIndex
                            Box(
                                modifier = Modifier.weight(1f),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = if (isToday) "今日" else pt.shortLabel,
                                    fontSize = 10.sp,
                                    maxLines = 1,
                                    color = if (isToday) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    }
                }
            }

            // 周期与元信息卡
            Surface(
                shape = RoundedCornerShape(26.dp),
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 1.5.dp,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(18.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    InfoRow("到期时间", item.expireDateText)
                    val resetText = item.daysUntilReset()?.let { d ->
                        val dayStr = "${item.resetDay} 号"
                        if (d == 0) "$dayStr（今日重置）" else "$dayStr（距重置 $d 天）"
                    } ?: "未设置"
                    InfoRow("每月重置", resetText, valueColor = if (item.resetDay != null) primaryColor else MaterialTheme.colorScheme.onSurfaceVariant)
                    InfoRow("User-Agent", item.userAgent)
                    if (!item.websiteUrl.isNullOrBlank()) {
                        InfoRow("官网地址", item.websiteUrl)
                    }
                }
            }

            // 快捷操作按钮行
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                DetailActionTile(
                    icon = Icons.Rounded.Refresh,
                    label = "刷新",
                    onClick = onRefresh,
                    modifier = Modifier.weight(1f)
                )
                DetailActionTile(
                    icon = Icons.Rounded.Link,
                    label = "复制",
                    onClick = onCopyUrl,
                    modifier = Modifier.weight(1f)
                )
                if (!item.websiteUrl.isNullOrBlank()) {
                    DetailActionTile(
                        icon = Icons.Rounded.OpenInBrowser,
                        label = "官网",
                        onClick = onOpenWebsite,
                        modifier = Modifier.weight(1f)
                    )
                }
                DetailActionTile(
                    icon = Icons.Rounded.Edit,
                    label = "编辑",
                    onClick = onEdit,
                    modifier = Modifier.weight(1f)
                )
            }

            // 删除入口
            Surface(
                onClick = onRequestDelete,
                shape = RoundedCornerShape(20.dp),
                color = AppColors.CriticalRed.copy(alpha = 0.1f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    modifier = Modifier.padding(vertical = 13.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Rounded.DeleteOutline,
                        contentDescription = null,
                        tint = AppColors.CriticalRed,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        text = "删除此订阅",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = AppColors.CriticalRed
                    )
                }
            }

            Spacer(Modifier.height(16.dp))
        }
    }
}

@Composable
fun NestedMetricTile(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    subText: String? = null,
    valueColor: Color = MaterialTheme.colorScheme.onSurface
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(18.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .padding(horizontal = 12.dp, vertical = 10.dp)
    ) {
        Text(
            text = label,
            fontSize = 11.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1
        )
        Spacer(Modifier.height(2.dp))
        Text(
            text = value,
            fontFamily = PlusJakartaFamily,
            fontSize = 18.sp,
            fontWeight = FontWeight.Bold,
            color = valueColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        if (!subText.isNullOrEmpty()) {
            Spacer(Modifier.height(2.dp))
            Text(
                text = subText,
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
fun StatusPill(text: String, color: Color) {
    Box(
        modifier = Modifier
            .clip(CircleShape)
            .background(color.copy(alpha = 0.13f))
            .padding(horizontal = 9.dp, vertical = 3.dp)
    ) {
        Text(
            text = text,
            fontFamily = PlusJakartaFamily,
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = color
        )
    }
}

@Composable
private fun InfoRow(
    label: String,
    value: String,
    valueColor: Color = MaterialTheme.colorScheme.onSurface
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = label,
            fontSize = 13.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Spacer(Modifier.width(12.dp))
        Text(
            text = value,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            color = valueColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun DetailActionTile(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 1.dp,
        modifier = modifier
    ) {
        Column(
            modifier = Modifier.padding(vertical = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Icon(
                imageVector = icon,
                contentDescription = label,
                modifier = Modifier.size(19.dp),
                tint = MaterialTheme.colorScheme.onSurface
            )
            Text(
                text = label,
                fontSize = 11.5.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}
