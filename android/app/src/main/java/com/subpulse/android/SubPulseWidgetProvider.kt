package com.subpulse.android

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

class SubPulseWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val repo = SubscriptionRepository.getInstance(context)
        repo.reloadFromDisk()
        for (widgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, widgetId, repo, isRefreshing = false)
        }
        RefreshWorker.enqueuePeriodic(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            requestUpdate(context, isRefreshing = true)
            RefreshWorker.enqueueImmediate(context)
        }
    }

    companion object {
        const val ACTION_REFRESH = "com.subpulse.android.ACTION_WIDGET_REFRESH"

        fun requestUpdate(context: Context, isRefreshing: Boolean = false) {
            val appContext = context.applicationContext
            val manager = AppWidgetManager.getInstance(appContext)
            val ids = manager.getAppWidgetIds(ComponentName(appContext, SubPulseWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val repo = SubscriptionRepository.getInstance(appContext)
            for (id in ids) {
                updateWidget(appContext, manager, id, repo, isRefreshing = isRefreshing)
            }
        }

        private fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            repo: SubscriptionRepository,
            isRefreshing: Boolean
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_subpulse)
            val primary = repo.getPrimaryItem()
            val themeColor = repo.themePreset.value.resolveColorInt(context)
            val isDarkStyle = repo.widgetDarkStyle.value
            val bgAlpha = (repo.widgetOpacity.value.coerceIn(0, 100) * 255) / 100

            views.setImageViewResource(
                R.id.widget_bg_view,
                if (isDarkStyle) R.drawable.widget_bg_dark else R.drawable.widget_bg
            )
            views.setInt(R.id.widget_bg_view, "setImageAlpha", bgAlpha)

            views.setImageViewResource(
                R.id.widget_refresh_btn,
                if (isDarkStyle) R.drawable.ic_widget_refresh_light else R.drawable.ic_widget_refresh
            )
            views.setTextColor(R.id.widget_title, if (isDarkStyle) 0xFFFFFFFF.toInt() else 0xFF181C1A.toInt())
            views.setTextColor(R.id.widget_today, if (isDarkStyle) 0xD9FFFFFF.toInt() else 0xFF5E6662.toInt())
            views.setTextColor(R.id.widget_detail, if (isDarkStyle) 0xD9FFFFFF.toInt() else 0xFF5E6662.toInt())
            views.setTextColor(R.id.widget_status, if (isDarkStyle) 0xA6FFFFFF.toInt() else 0xFF8E9692.toInt())
            views.setColorStateList(
                R.id.widget_progress,
                "setProgressBackgroundTintList",
                ColorStateList.valueOf(if (isDarkStyle) 0x3DFFFFFF else 0xFFE6EAE8.toInt())
            )

            // 点击卡片主体打开 App
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                0,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPending)

            // 点击刷新按钮触发 WorkManager 原地刷新
            val refreshIntent = Intent(context, SubPulseWidgetProvider::class.java).apply {
                action = ACTION_REFRESH
            }
            val refreshPending = PendingIntent.getBroadcast(
                context,
                1,
                refreshIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_refresh_btn, refreshPending)

            if (primary == null) {
                views.setTextViewText(R.id.widget_title, "Subpulse")
                views.setTextViewText(R.id.widget_percent, "")
                views.setTextViewText(R.id.widget_remaining, "未添加订阅")
                views.setTextColor(R.id.widget_remaining, themeColor)
                views.setTextViewText(R.id.widget_today, "")
                views.setTextViewText(R.id.widget_detail, "点击打开添加机场订阅")
                views.setTextViewText(R.id.widget_status, if (isRefreshing) "刷新中…" else "")
                views.setProgressBar(R.id.widget_progress, 100, 0, false)
            } else {
                val statusColor = when (primary.statusLevel) {
                    TrafficStatusLevel.NORMAL -> themeColor
                    TrafficStatusLevel.WARNING -> 0xFFF2B64E.toInt()
                    TrafficStatusLevel.CRITICAL -> 0xFFFF6B6B.toInt()
                    TrafficStatusLevel.UNKNOWN -> 0xFFB0B0B5.toInt()
                }
                val remainingColor = if (isDarkStyle && primary.statusLevel == TrafficStatusLevel.NORMAL) {
                    0xFFFFFFFF.toInt()
                } else {
                    statusColor
                }
                views.setTextViewText(R.id.widget_title, primary.name)

                val pct = if (primary.isUnlimitedTraffic) 0 else ((primary.usageRatio ?: 0f) * 100f).roundToInt().coerceIn(0, 100)
                val pctText = when {
                    primary.isUnlimitedTraffic -> "不限流"
                    primary.usageRatio != null -> "$pct%"
                    else -> ""
                }
                views.setTextViewText(R.id.widget_percent, pctText)
                views.setTextColor(R.id.widget_percent, statusColor)

                val remText = when {
                    primary.isUnlimitedTraffic -> "不限流量"
                    primary.remainingBytes != null -> "剩 ${ByteFormatter.format(primary.remainingBytes)}"
                    else -> "等待获取流量"
                }
                views.setTextViewText(R.id.widget_remaining, remText)
                views.setTextColor(R.id.widget_remaining, remainingColor)

                val todayStr = primary.todayUsedBytes?.let { "今日 ${ByteFormatter.format(it)}" } ?: ""
                views.setTextViewText(R.id.widget_today, todayStr)

                val detailText = when {
                    primary.lastError != null -> primary.lastError
                    primary.isUnlimitedTraffic -> "已用 ${ByteFormatter.format(primary.usedBytes)}"
                    primary.totalBytes != null -> "${ByteFormatter.format(primary.usedBytes)} / ${ByteFormatter.format(primary.totalBytes)}"
                    else -> primary.expireDateText
                }
                views.setTextViewText(R.id.widget_detail, detailText)

                val statusStr = if (isRefreshing) {
                    "刷新中…"
                } else {
                    val timeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())
                    val updated = primary.lastUpdatedMillis?.let { timeFmt.format(Date(it)) } ?: "--:--"
                    updated
                }
                views.setTextViewText(R.id.widget_status, statusStr)

                views.setProgressBar(R.id.widget_progress, 100, pct, false)
                views.setColorStateList(R.id.widget_progress, "setProgressTintList", ColorStateList.valueOf(statusColor))
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
