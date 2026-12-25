package com.subpulse.android

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.CloudSync
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material.icons.rounded.Widgets
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt

private enum class SettingsPage(val title: String) {
    MAIN("设置"),
    THEME("外观与主题"),
    WIDGET("桌面小组件"),
    API_KEYS("API 用量"),
    SYNC("同步与备份")
}

@Composable
fun SettingsScreen(
    repository: SubscriptionRepository,
    themePreset: ThemePreset,
    primaryColor: Color,
    widgetOpacity: Int,
    widgetDarkStyle: Boolean,
    webDAVConfig: WebDAVConfig,
    isSyncingWebDAV: Boolean,
    webDAVStatus: String?,
    itemCount: Int,
    currentVersion: String,
    checkingUpdate: Boolean,
    onCheckUpdate: () -> Unit,
    onBack: () -> Unit
) {
    val context = LocalContext.current
    val apiState by repository.apiState.collectAsState()
    var currentPage by remember { mutableStateOf(SettingsPage.MAIN) }

    var wokeyKeyText by remember(apiState.wokeyApiKey) { mutableStateOf(apiState.wokeyApiKey) }
    var deepseekKeyText by remember(apiState.deepseekApiKey) { mutableStateOf(apiState.deepseekApiKey) }

    var davEnabled by remember(webDAVConfig) { mutableStateOf(webDAVConfig.enabled) }
    var davUrl by remember(webDAVConfig) { mutableStateOf(webDAVConfig.serverUrl) }
    var davUser by remember(webDAVConfig) { mutableStateOf(webDAVConfig.username) }
    var davPass by remember(webDAVConfig) { mutableStateOf(webDAVConfig.password) }
    var davPath by remember(webDAVConfig) { mutableStateOf(webDAVConfig.remotePath) }
    var davEncPass by remember(webDAVConfig) { mutableStateOf(webDAVConfig.encryptionPassphrase) }
    var davAutoSync by remember(webDAVConfig) { mutableStateOf(webDAVConfig.autoSync) }
    var showDavAdvanced by remember { mutableStateOf(false) }

    fun currentDavConfig() = WebDAVConfig(
        enabled = davEnabled,
        serverUrl = davUrl,
        username = davUser,
        password = davPass,
        remotePath = davPath.ifBlank { "SubPulse/sync.json" },
        encryptionPassphrase = davEncPass,
        autoSync = davAutoSync
    )

    fun handleBack() {
        if (currentPage == SettingsPage.MAIN) {
            repository.updateWebDAVConfig(currentDavConfig())
            onBack()
        } else {
            if (currentPage == SettingsPage.SYNC) {
                repository.updateWebDAVConfig(currentDavConfig())
            }
            currentPage = SettingsPage.MAIN
        }
    }

    BackHandler(onBack = ::handleBack)

    val configuredKeyCount = listOf(apiState.wokeyApiKey, apiState.deepseekApiKey).count { it.isNotBlank() }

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
                onClick = ::handleBack,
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
            Text(
                text = currentPage.title,
                fontFamily = PlusJakartaFamily,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold
            )
        }

        AnimatedContent(
            targetState = currentPage,
            transitionSpec = {
                if (targetState != SettingsPage.MAIN) {
                    (slideInHorizontally { it / 4 } + fadeIn()) togetherWith
                        (slideOutHorizontally { -it / 6 } + fadeOut())
                } else {
                    (slideInHorizontally { -it / 4 } + fadeIn()) togetherWith
                        (slideOutHorizontally { it / 6 } + fadeOut())
                }
            },
            modifier = Modifier.weight(1f),
            label = "SettingsPageTransition"
        ) { page ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                when (page) {
                    SettingsPage.MAIN -> {
                        Surface(
                            shape = RoundedCornerShape(26.dp),
                            color = MaterialTheme.colorScheme.surface,
                            shadowElevation = 1.5.dp,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column {
                                SettingsNavRow(
                                    icon = Icons.Rounded.Palette,
                                    title = "外观与主题",
                                    subtitle = themePreset.label,
                                    accentColor = primaryColor,
                                    onClick = { currentPage = SettingsPage.THEME }
                                )
                                SettingsRowDivider()
                                SettingsNavRow(
                                    icon = Icons.Rounded.Widgets,
                                    title = "桌面小组件",
                                    subtitle = "${if (widgetDarkStyle) "暗透白字" else "浅色黑字"} · $widgetOpacity%",
                                    accentColor = primaryColor,
                                    onClick = { currentPage = SettingsPage.WIDGET }
                                )
                            }
                        }

                        Surface(
                            shape = RoundedCornerShape(26.dp),
                            color = MaterialTheme.colorScheme.surface,
                            shadowElevation = 1.5.dp,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column {
                                SettingsNavRow(
                                    icon = Icons.Rounded.Key,
                                    title = "API 用量",
                                    subtitle = if (configuredKeyCount > 0) "已配置 $configuredKeyCount 个 Key" else "未配置",
                                    accentColor = primaryColor,
                                    onClick = { currentPage = SettingsPage.API_KEYS }
                                )
                                SettingsRowDivider()
                                SettingsNavRow(
                                    icon = Icons.Rounded.CloudSync,
                                    title = "同步与备份",
                                    subtitle = if (davEnabled) "WebDAV 已开启" else "仅本地与剪贴板",
                                    accentColor = primaryColor,
                                    onClick = { currentPage = SettingsPage.SYNC }
                                )
                            }
                        }

                        // 版本与更新直接留在一级页底部（与上方入口行统一图标底座）
                        Surface(
                            shape = RoundedCornerShape(26.dp),
                            color = MaterialTheme.colorScheme.surface,
                            shadowElevation = 1.5.dp,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 18.dp, vertical = 15.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(36.dp)
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(primaryColor.copy(alpha = 0.12f)),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.SystemUpdate,
                                        contentDescription = null,
                                        tint = primaryColor,
                                        modifier = Modifier.size(19.dp)
                                    )
                                }
                                Spacer(Modifier.width(12.dp))
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = "版本与更新",
                                        fontSize = 14.5.sp,
                                        fontWeight = FontWeight.Medium
                                    )
                                    Spacer(Modifier.height(1.dp))
                                    Text(
                                        text = "v$currentVersion",
                                        fontFamily = PlusJakartaFamily,
                                        fontSize = 12.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                                Button(
                                    onClick = onCheckUpdate,
                                    enabled = !checkingUpdate,
                                    colors = ButtonDefaults.buttonColors(containerColor = primaryColor)
                                ) {
                                    Text(if (checkingUpdate) "检查中…" else "检查更新", fontSize = 13.sp)
                                }
                            }
                        }
                    }

                    SettingsPage.THEME -> {
                        SettingsGroupCard(
                            icon = Icons.Rounded.Palette,
                            title = "主题配色",
                            accentColor = primaryColor
                        ) {
                            val visiblePresets = remember {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                    ThemePreset.entries
                                } else {
                                    ThemePreset.entries.filter { it != ThemePreset.DYNAMIC }
                                }
                            }

                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                visiblePresets.forEach { preset ->
                                    val selected = preset == themePreset
                                    val swatchColor = if (preset == ThemePreset.DYNAMIC && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                        Color(context.getColor(android.R.color.system_accent1_600))
                                    } else {
                                        preset.color
                                    }
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(14.dp))
                                            .background(
                                                if (selected) swatchColor.copy(alpha = 0.12f)
                                                else Color.Transparent
                                            )
                                            .clickable { repository.setThemePreset(preset) }
                                            .padding(horizontal = 10.dp, vertical = 10.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(20.dp)
                                                .clip(CircleShape)
                                                .background(swatchColor)
                                                .border(
                                                    width = if (selected) 2.dp else 0.dp,
                                                    color = if (selected) MaterialTheme.colorScheme.onSurface else Color.Transparent,
                                                    shape = CircleShape
                                                )
                                        )
                                        Spacer(Modifier.width(12.dp))
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = preset.label,
                                                fontSize = 14.sp,
                                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal
                                            )
                                            if (preset == ThemePreset.DYNAMIC) {
                                                Text(
                                                    text = "Material You 壁纸动态取色",
                                                    fontSize = 11.sp,
                                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                                )
                                            }
                                        }
                                        if (selected) {
                                            Icon(
                                                Icons.Rounded.Check,
                                                contentDescription = null,
                                                tint = swatchColor,
                                                modifier = Modifier.size(18.dp)
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsPage.WIDGET -> {
                        // 轻量实时预览卡片
                        WidgetLivePreviewCard(
                            primaryColor = primaryColor,
                            widgetDarkStyle = widgetDarkStyle,
                            widgetOpacity = widgetOpacity
                        )

                        SettingsGroupCard(
                            icon = Icons.Rounded.Widgets,
                            title = "小组件样式",
                            accentColor = primaryColor
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(
                                            if (widgetDarkStyle) primaryColor.copy(alpha = 0.15f)
                                            else MaterialTheme.colorScheme.surfaceVariant
                                        )
                                        .clickable { repository.setWidgetDarkStyle(true) }
                                        .padding(vertical = 11.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = "暗透白字",
                                        fontSize = 13.sp,
                                        fontWeight = if (widgetDarkStyle) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (widgetDarkStyle) primaryColor else MaterialTheme.colorScheme.onSurface
                                    )
                                }
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(
                                            if (!widgetDarkStyle) primaryColor.copy(alpha = 0.15f)
                                            else MaterialTheme.colorScheme.surfaceVariant
                                        )
                                        .clickable { repository.setWidgetDarkStyle(false) }
                                        .padding(vertical = 11.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = "浅色黑字",
                                        fontSize = 13.sp,
                                        fontWeight = if (!widgetDarkStyle) FontWeight.SemiBold else FontWeight.Normal,
                                        color = if (!widgetDarkStyle) primaryColor else MaterialTheme.colorScheme.onSurface
                                    )
                                }
                            }

                            Spacer(Modifier.height(4.dp))

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("背景不透明度", fontSize = 13.5.sp)
                                Text(
                                    text = "$widgetOpacity%",
                                    fontFamily = PlusJakartaFamily,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = primaryColor
                                )
                            }

                            Slider(
                                value = widgetOpacity.toFloat(),
                                onValueChange = { repository.setWidgetOpacity(it.roundToInt()) },
                                valueRange = 0f..100f,
                                colors = SliderDefaults.colors(
                                    thumbColor = primaryColor,
                                    activeTrackColor = primaryColor,
                                    inactiveTrackColor = primaryColor.copy(alpha = 0.16f),
                                    activeTickColor = Color.Transparent,
                                    inactiveTickColor = Color.Transparent
                                )
                            )
                        }
                    }

                    SettingsPage.API_KEYS -> {
                        SettingsGroupCard(
                            icon = Icons.Rounded.Key,
                            title = "API Key（Wokey / DeepSeek）",
                            accentColor = primaryColor
                        ) {
                            Text(
                                text = "填写后主界面显示余额与用量；Key 随 WebDAV / 剪贴板同步到其他设备。",
                                fontSize = 12.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            SecretOutlinedTextField(
                                value = wokeyKeyText,
                                onValueChange = { wokeyKeyText = it },
                                label = "Wokey API Key",
                                modifier = Modifier.fillMaxWidth()
                            )
                            SecretOutlinedTextField(
                                value = deepseekKeyText,
                                onValueChange = { deepseekKeyText = it },
                                label = "DeepSeek API Key",
                                modifier = Modifier.fillMaxWidth()
                            )
                            Button(
                                onClick = {
                                    val changed = repository.updateApiKeys(wokeyKeyText, deepseekKeyText)
                                    Toast.makeText(
                                        context,
                                        if (changed) "已保存 API Key" else "API Key 未变化",
                                        Toast.LENGTH_SHORT
                                    ).show()
                                },
                                colors = ButtonDefaults.buttonColors(containerColor = primaryColor),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Text("保存 API Key", fontSize = 13.sp)
                            }
                        }
                    }

                    SettingsPage.SYNC -> {
                        SettingsGroupCard(
                            icon = Icons.Rounded.CloudSync,
                            title = "WebDAV 云端 / NAS 同步",
                            accentColor = primaryColor
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("启用 WebDAV 同步", fontSize = 14.sp)
                                Switch(
                                    checked = davEnabled,
                                    onCheckedChange = {
                                        davEnabled = it
                                        repository.updateWebDAVConfig(currentDavConfig())
                                    }
                                )
                            }

                            if (davEnabled) {
                                OutlinedTextField(
                                    value = davUrl,
                                    onValueChange = { davUrl = it },
                                    label = { Text("WebDAV 地址（https://...）") },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                OutlinedTextField(
                                    value = davUser,
                                    onValueChange = { davUser = it },
                                    label = { Text("用户名") },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                SecretOutlinedTextField(
                                    value = davPass,
                                    onValueChange = { davPass = it },
                                    label = "密码",
                                    modifier = Modifier.fillMaxWidth()
                                )
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(12.dp))
                                        .clickable { showDavAdvanced = !showDavAdvanced }
                                        .padding(vertical = 6.dp, horizontal = 2.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        text = "高级选项（远端路径 / 加密）",
                                        fontSize = 12.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.weight(1f)
                                    )
                                    if (davEncPass.isNotBlank() && !showDavAdvanced) {
                                        Text(
                                            text = "已加密",
                                            fontSize = 11.5.sp,
                                            color = primaryColor
                                        )
                                        Spacer(Modifier.width(4.dp))
                                    }
                                    Icon(
                                        imageVector = if (showDavAdvanced) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                                        contentDescription = if (showDavAdvanced) "收起" else "展开",
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.size(18.dp)
                                    )
                                }
                                if (showDavAdvanced) {
                                    OutlinedTextField(
                                        value = davPath,
                                        onValueChange = { davPath = it },
                                        label = { Text("远端路径") },
                                        singleLine = true,
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                    SecretOutlinedTextField(
                                        value = davEncPass,
                                        onValueChange = { davEncPass = it },
                                        label = "加密密码（可选）",
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                    Text(
                                        text = "留空则明文同步；填写后使用 AES-256-GCM 加密，三端需填相同密码。",
                                        fontSize = 11.5.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text("修改配置时自动上传", fontSize = 13.sp)
                                    Switch(
                                        checked = davAutoSync,
                                        onCheckedChange = {
                                            davAutoSync = it
                                            repository.updateWebDAVConfig(currentDavConfig())
                                        }
                                    )
                                }

                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    OutlinedButton(
                                        onClick = {
                                            repository.updateWebDAVConfig(currentDavConfig())
                                            repository.testWebDAV { msg ->
                                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                            }
                                        },
                                        enabled = !isSyncingWebDAV,
                                        modifier = Modifier.weight(1f),
                                        contentPadding = PaddingValues(horizontal = 6.dp)
                                    ) {
                                        Text("测试", fontSize = 12.5.sp)
                                    }
                                    OutlinedButton(
                                        onClick = {
                                            repository.updateWebDAVConfig(currentDavConfig())
                                            repository.syncPushWebDAV { msg ->
                                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                            }
                                        },
                                        enabled = !isSyncingWebDAV,
                                        modifier = Modifier.weight(1f),
                                        contentPadding = PaddingValues(horizontal = 6.dp)
                                    ) {
                                        Text("上传", fontSize = 12.5.sp)
                                    }
                                    Button(
                                        onClick = {
                                            repository.updateWebDAVConfig(currentDavConfig())
                                            repository.syncPullWebDAV { msg ->
                                                Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                            }
                                        },
                                        enabled = !isSyncingWebDAV,
                                        colors = ButtonDefaults.buttonColors(containerColor = primaryColor),
                                        modifier = Modifier.weight(1f),
                                        contentPadding = PaddingValues(horizontal = 6.dp)
                                    ) {
                                        Text("拉取同步", fontSize = 12.5.sp)
                                    }
                                }

                                if (!webDAVStatus.isNullOrBlank()) {
                                    Text(
                                        text = webDAVStatus,
                                        fontSize = 12.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                            }
                        }

                        SettingsGroupCard(
                            icon = Icons.Rounded.ContentCopy,
                            title = "剪贴板跨端同步",
                            accentColor = primaryColor
                        ) {
                            Text(
                                text = "导出或导入 JSON v2 配置，与 macOS / iOS 端 100% 互通。",
                                fontSize = 12.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                OutlinedButton(
                                    onClick = {
                                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                        cm.setPrimaryClip(ClipData.newPlainText("Subpulse", repository.exportJson()))
                                        Toast.makeText(context, "已复制 $itemCount 条订阅配置", Toast.LENGTH_SHORT).show()
                                    },
                                    enabled = itemCount > 0 || apiState.hasAnyKey,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Icon(Icons.Rounded.ContentCopy, contentDescription = null, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("导出", fontSize = 13.sp)
                                }
                                Button(
                                    onClick = {
                                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                        val text = cm.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString()
                                        if (text.isNullOrBlank()) {
                                            Toast.makeText(context, "剪贴板为空", Toast.LENGTH_SHORT).show()
                                        } else {
                                            repository.importJson(text).fold(
                                                onSuccess = { (added, updated) ->
                                                    val msg = if (added == 0 && updated == 0) {
                                                        "订阅已全部存在，无需重复导入"
                                                    } else {
                                                        "已导入 $added 条新订阅" + if (updated > 0) "，更新 $updated 条" else ""
                                                    }
                                                    Toast.makeText(context, msg, Toast.LENGTH_SHORT).show()
                                                },
                                                onFailure = { err ->
                                                    Toast.makeText(context, err.message ?: "导入失败", Toast.LENGTH_SHORT).show()
                                                }
                                            )
                                        }
                                    },
                                    colors = ButtonDefaults.buttonColors(containerColor = primaryColor),
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Icon(Icons.Rounded.ContentPasteGo, contentDescription = null, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("导入", fontSize = 13.sp)
                                }
                            }
                        }
                    }
                }

                Spacer(Modifier.height(16.dp))
            }
        }
    }
}

@Composable
private fun SettingsNavRow(
    icon: ImageVector,
    title: String,
    subtitle: String,
    accentColor: Color,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 15.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(accentColor.copy(alpha = 0.12f)),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = accentColor,
                modifier = Modifier.size(19.dp)
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                fontSize = 14.5.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(1.dp))
            Text(
                text = subtitle,
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Icon(
            imageVector = Icons.Rounded.ChevronRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.65f),
            modifier = Modifier.size(20.dp)
        )
    }
}

@Composable
private fun SettingsRowDivider() {
    HorizontalDivider(
        modifier = Modifier.padding(horizontal = 18.dp),
        thickness = 0.5.dp,
        color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f)
    )
}

@Composable
private fun SecretOutlinedTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier
) {
    var visible by remember { mutableStateOf(false) }
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        label = { Text(label) },
        singleLine = true,
        visualTransformation = if (visible) VisualTransformation.None else PasswordVisualTransformation(),
        trailingIcon = {
            IconButton(onClick = { visible = !visible }) {
                Icon(
                    imageVector = if (visible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                    contentDescription = if (visible) "隐藏" else "显示",
                    modifier = Modifier.size(20.dp)
                )
            }
        },
        modifier = modifier
    )
}

@Composable
private fun WidgetLivePreviewCard(
    primaryColor: Color,
    widgetDarkStyle: Boolean,
    widgetOpacity: Int
) {
    val alpha = (widgetOpacity.coerceIn(0, 100) / 100f)
    val widgetBg = if (widgetDarkStyle) {
        Color(0xFF141816).copy(alpha = alpha)
    } else {
        Color.White.copy(alpha = alpha)
    }
    val fgPrimary = if (widgetDarkStyle) Color.White else Color(0xFF181C1A)
    val fgSecondary = if (widgetDarkStyle) Color.White.copy(alpha = 0.72f) else Color(0xFF5E6662)
    val trackBg = if (widgetDarkStyle) Color.White.copy(alpha = 0.22f) else Color.Black.copy(alpha = 0.08f)
    val wallpaperBrush = if (widgetDarkStyle) {
        Brush.linearGradient(listOf(Color(0xFF283C36), Color(0xFF1E2B38)))
    } else {
        Brush.linearGradient(listOf(Color(0xFFDCE8E2), Color(0xFFE7ECF0)))
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(26.dp))
            .background(wallpaperBrush)
            .padding(18.dp)
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(20.dp))
                .background(widgetBg)
                .border(
                    width = 0.8.dp,
                    color = if (widgetDarkStyle) Color.White.copy(alpha = 0.14f) else Color.Black.copy(alpha = 0.06f),
                    shape = RoundedCornerShape(20.dp)
                )
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "Subpulse 预览",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = fgPrimary
                )
                Text(
                    text = "已用 42%",
                    fontFamily = PlusJakartaFamily,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = fgSecondary
                )
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(6.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(trackBg)
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(0.42f)
                        .height(6.dp)
                        .clip(RoundedCornerShape(3.dp))
                        .background(primaryColor)
                )
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text("128.4 GB / 300 GB", fontSize = 11.5.sp, color = fgSecondary)
                Text("剩余 18 天", fontSize = 11.5.sp, color = fgSecondary)
            }
        }
    }
}

@Composable
private fun SettingsGroupCard(
    icon: ImageVector,
    title: String,
    accentColor: Color,
    content: @Composable () -> Unit
) {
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
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = accentColor,
                    modifier = Modifier.size(18.dp)
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    text = title,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
            content()
        }
    }
}
