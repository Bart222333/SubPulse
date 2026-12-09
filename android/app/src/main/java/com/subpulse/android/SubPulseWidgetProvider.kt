package com.subpulse.android

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.widget.RemoteViews
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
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
        val repo = SubscriptionRepository(context)
        for (widgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, widgetId, repo, isRefreshing = false)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            val pendingResult = goAsync()
            val appContext = context.applicationContext
            val manager = AppWidgetManager.getInstance(appContext)
            val ids = manager.getAppWidgetIds(ComponentName(appContext, SubPulseWidgetProvider::class.java))
            val repo = SubscriptionRepository(appContext)

            // 先显示刷新中状态
            for (id in ids) {
                updateWidget(appContext, manager, id, repo, isRefreshing = true)
            }

            CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
                try {
                    repo.refreshAllSuspend()
                } finally {
                    val refreshedRepo = SubscriptionRepository(appContext)
                    for (id in ids) {
                        updateWidget(appContext, manager, id, refreshedRepo, isRefreshing = false)
                    }
                    pendingResult.finish()
                }
            }
        }
    }

    companion object {
        const val ACTION_REFRESH = "com.subpulse.android.ACTION_WIDGET_REFRESH"

        fun requestUpdate(context: Context) {
            val appContext = context.applicationContext
            val manager = AppWidgetManager.getInstance(appContext)
            val ids = manager.getAppWidgetIds(ComponentName(appContext, SubPulseWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val repo = SubscriptionRepository(appContext)
            for (id in ids) {
                updateWidget(appContext, manager, id, repo, isRefreshing = false)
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
            val themeColor = repo.themePreset.value.colorInt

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

            // 点击刷新按钮直接后台刷新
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
                views.setTextViewText(R.id.widget_title, "SubPulse")
                views.setTextViewText(R.id.widget_remaining, "未添加订阅")
                views.setTextColor(R.id.widget_remaining, themeColor)
                views.setTextViewText(R.id.widget_detail, "点击打开添加机场订阅")
                views.setTextViewText(R.id.widget_status, if (isRefreshing) "刷新中…" else "")
                views.setProgressBar(R.id.widget_progress, 100, 0, false)
            } else {
                val statusColor = when (primary.statusLevel) {
                    TrafficStatusLevel.NORMAL -> themeColor
                    TrafficStatusLevel.WARNING -> 0xFFD9932A.toInt()
                    TrafficStatusLevel.CRITICAL -> 0xFFD64F4F.toInt()
                    TrafficStatusLevel.UNKNOWN -> 0xFF8E8E93.toInt()
                }
                views.setTextViewText(R.id.widget_title, primary.name)
                val remText = if (primary.remainingBytes != null) {
                    "剩 ${ByteFormatter.format(primary.remainingBytes)}"
                } else {
                    "等待获取流量"
                }
                views.setTextViewText(R.id.widget_remaining, remText)
                views.setTextColor(R.id.widget_remaining, statusColor)

                val detailText = if (primary.lastError != null) {
                    primary.lastError
                } else if (primary.totalBytes != null) {
                    "已用 ${ByteFormatter.format(primary.usedBytes)} / ${ByteFormatter.format(primary.totalBytes)}"
                } else {
                    primary.expireDateText
                }
                views.setTextViewText(R.id.widget_detail, detailText)

                val timeStr = if (isRefreshing) {
                    "刷新中…"
                } else {
                    val timeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())
                    val updated = primary.lastUpdatedMillis?.let { timeFmt.format(Date(it)) } ?: "--:--"
                    "${primary.expireDateText} · $updated"
                }
                views.setTextViewText(R.id.widget_status, timeStr)

                val pct = ((primary.usageRatio ?: 0.0) * 100.0).roundToInt().coerceIn(0, 100)
                views.setProgressBar(R.id.widget_progress, 100, pct, false)
                views.setColorStateList(R.id.widget_progress, "setProgressTintList", ColorStateList.valueOf(statusColor))
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
