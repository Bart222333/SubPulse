package com.subpulse.android

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/**
 * 后台定时刷新与小组件原地刷新 Worker（替代易超时的 BroadcastReceiver.goAsync()）
 */
class RefreshWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        val repo = SubscriptionRepository.getInstance(applicationContext)
        repo.reloadFromDisk()
        if (repo.items.value.isEmpty() && !repo.apiState.value.hasAnyKey) {
            SubPulseWidgetProvider.requestUpdate(applicationContext, isRefreshing = false)
            return Result.success()
        }
        return try {
            repo.refreshAllSuspend()
            SubPulseWidgetProvider.requestUpdate(applicationContext, isRefreshing = false)
            Result.success()
        } catch (_: Exception) {
            SubPulseWidgetProvider.requestUpdate(applicationContext, isRefreshing = false)
            Result.retry()
        }
    }

    companion object {
        private const val PERIODIC_WORK_NAME = "subpulse_periodic_refresh"
        private const val IMMEDIATE_WORK_NAME = "subpulse_immediate_refresh"

        fun enqueuePeriodic(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val request = PeriodicWorkRequestBuilder<RefreshWorker>(30, TimeUnit.MINUTES)
                .setConstraints(constraints)
                .build()
            WorkManager.getInstance(context.applicationContext).enqueueUniquePeriodicWork(
                PERIODIC_WORK_NAME,
                ExistingPeriodicWorkPolicy.KEEP,
                request
            )
        }

        fun enqueueImmediate(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val request = OneTimeWorkRequestBuilder<RefreshWorker>()
                .setConstraints(constraints)
                .build()
            WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(
                IMMEDIATE_WORK_NAME,
                ExistingWorkPolicy.REPLACE,
                request
            )
        }
    }
}
