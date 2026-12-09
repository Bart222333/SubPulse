package com.subpulse.android

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

data class ReleaseInfo(
    val version: String,
    val notes: String,
    val apkDownloadUrl: String?,
    val htmlUrl: String
)

object UpdateChecker {
    private const val REPO = "Bart222333/SubPulse"

    fun currentVersionName(context: Context): String {
        return try {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            info.versionName ?: "1.0.0"
        } catch (_: Exception) {
            "1.0.0"
        }
    }

    fun isNewerVersion(remote: String, local: String): Boolean {
        val rParts = remote.removePrefix("v").removePrefix("V").split(".").map { it.toIntOrNull() ?: 0 }
        val lParts = local.removePrefix("v").removePrefix("V").split(".").map { it.toIntOrNull() ?: 0 }
        val count = maxOf(rParts.size, lParts.size)
        for (i in 0 until count) {
            val r = rParts.getOrElse(i) { 0 }
            val l = lParts.getOrElse(i) { 0 }
            if (r != l) return r > l
        }
        return false
    }

    suspend fun fetchLatestRelease(): Result<ReleaseInfo> = withContext(Dispatchers.IO) {
        try {
            // 直接请求 releases/latest 的 302 重定向，绕过 api.github.com 的 60次/小时 共享 IP 限流（403）
            val latestUrl = URL("https://github.com/$REPO/releases/latest")
            val conn = (latestUrl.openConnection() as HttpURLConnection).apply {
                requestMethod = "HEAD"
                instanceFollowRedirects = false
                connectTimeout = 15_000
                readTimeout = 15_000
                setRequestProperty("User-Agent", "Mozilla/5.0 SubPulse-Android")
            }
            val code = conn.responseCode
            val location = conn.getHeaderField("Location") ?: ""
            conn.disconnect()

            if (code !in 300..399 || !location.contains("/releases/tag/")) {
                return@withContext Result.failure(IllegalStateException("暂无已发布的版本（HTTP $code）"))
            }

            val rawTag = location.substringAfter("/releases/tag/").substringBefore("?").trim()
            val version = rawTag.removePrefix("v").removePrefix("V")
            val apkUrl = "https://github.com/$REPO/releases/download/$rawTag/SubPulse.apk"
            val htmlUrl = "https://github.com/$REPO/releases/tag/$rawTag"

            Result.success(
                ReleaseInfo(
                    version = version,
                    notes = "发现新版本 $rawTag，点击下方按钮即可应用内下载并覆盖安装。",
                    apkDownloadUrl = apkUrl,
                    htmlUrl = htmlUrl
                )
            )
        } catch (e: Exception) {
            Result.failure(IllegalStateException("网络异常：${e.message ?: "无法连接 GitHub"}"))
        }
    }

    suspend fun downloadApk(
        context: Context,
        downloadUrl: String,
        onProgress: (Int) -> Unit
    ): Result<File> = withContext(Dispatchers.IO) {
        try {
            val dir = File(context.cacheDir, "updates").apply { mkdirs() }
            val target = File(dir, "SubPulse-update.apk")
            if (target.exists()) target.delete()

            val conn = (URL(downloadUrl).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = true
                connectTimeout = 20_000
                readTimeout = 30_000
                setRequestProperty("User-Agent", "SubPulse-Android")
            }
            val total = conn.contentLengthLong
            conn.inputStream.use { input ->
                FileOutputStream(target).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    var downloaded = 0L
                    var lastPct = -1
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        downloaded += read
                        if (total > 0) {
                            val pct = ((downloaded * 100) / total).toInt().coerceIn(0, 100)
                            if (pct != lastPct) {
                                lastPct = pct
                                withContext(Dispatchers.Main) { onProgress(pct) }
                            }
                        }
                    }
                }
            }
            Result.success(target)
        } catch (e: Exception) {
            Result.failure(IllegalStateException("下载失败：${e.message ?: "网络中断"}"))
        }
    }

    fun installApk(context: Context, apkFile: File) {
        val uri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            apkFile
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }
}
