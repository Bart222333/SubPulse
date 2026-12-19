package com.subpulse.android

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.widget.Toast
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
import androidx.compose.material.icons.rounded.CloudSync
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt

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
    var wokeyKeyText by remember(apiState.wokeyApiKey) { mutableStateOf(apiState.wokeyApiKey) }
    var deepseekKeyText by remember(apiState.deepseekApiKey) { mutableStateOf(apiState.deepseekApiKey) }

    var davEnabled by remember(webDAVConfig) { mutableStateOf(webDAVConfig.enabled) }
    var davUrl by remember(webDAVConfig) { mutableStateOf(webDAVConfig.serverUrl) }
    var davUser by remember(webDAVConfig) { mutableStateOf(webDAVConfig.username) }
    var davPass by remember(webDAVConfig) { mutableStateOf(webDAVConfig.password) }
    var davPath by remember(webDAVConfig) { mutableStateOf(webDAVConfig.remotePath) }
    var davEncPass by remember(webDAVConfig) { mutableStateOf(webDAVConfig.encryptionPassphrase) }
    var davAutoSync by remember(webDAVConfig) { mutableStateOf(webDAVConfig.autoSync) }

    fun currentDavConfig() = WebDAVConfig(
        enabled = davEnabled,
        serverUrl = davUrl,
        username = davUser,
        password = davPass,
        remotePath = davPath.ifBlank { "SubPulse/sync.json" },
        encryptionPassphrase = davEncPass,
        autoSync = davAutoSync
    )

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
                onClick = {
                    repository.updateWebDAVConfig(currentDavConfig())
                    onBack()
                },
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
                text = "设置与同步",
                fontFamily = PlusJakartaFamily,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold
            )
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // 1. 主题与小组件外观
            SettingsGroupCard(
                icon = Icons.Rounded.Palette,
                title = "主题与小组件外观",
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
                                .padding(horizontal = 10.dp, vertical = 9.dp),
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

                Spacer(Modifier.height(6.dp))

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
                            .padding(vertical = 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "小组件 · 暗透白字",
                            fontSize = 12.5.sp,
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
                            .padding(vertical = 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "小组件 · 浅色黑字",
                            fontSize = 12.5.sp,
                            fontWeight = if (!widgetDarkStyle) FontWeight.SemiBold else FontWeight.Normal,
                            color = if (!widgetDarkStyle) primaryColor else MaterialTheme.colorScheme.onSurface
                        )
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("小组件背景不透明度", fontSize = 13.sp)
                    Text(
                        text = "$widgetOpacity%",
                        fontFamily = PlusJakartaFamily,
                        fontSize = 13.sp,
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
                        activeTrackColor = primaryColor
                    )
                )
            }

            // 2. API 用量模块 key
            SettingsGroupCard(
                icon = Icons.Rounded.Key,
                title = "API 用量（Wokey / DeepSeek）",
                accentColor = primaryColor
            ) {
                Text(
                    text = "填写后主界面显示余额与用量；Key 随 WebDAV / 剪贴板同步到其他设备。",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                OutlinedTextField(
                    value = wokeyKeyText,
                    onValueChange = { wokeyKeyText = it },
                    label = { Text("Wokey API Key") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = deepseekKeyText,
                    onValueChange = { deepseekKeyText = it },
                    label = { Text("DeepSeek API Key") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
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

            // 3. WebDAV 同步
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
                    OutlinedTextField(
                        value = davPass,
                        onValueChange = { davPass = it },
                        label = { Text("密码") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = davPath,
                        onValueChange = { davPath = it },
                        label = { Text("远端路径") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = davEncPass,
                        onValueChange = { davEncPass = it },
                        label = { Text("加密密码（可选，留空明文）") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        modifier = Modifier.fillMaxWidth()
                    )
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
                                repository.testWebDAV { msg -> Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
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
                                repository.syncPushWebDAV { msg -> Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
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
                                repository.syncPullWebDAV { msg -> Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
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

            // 4. 剪贴板导入导出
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

            // 5. 应用更新
            SettingsGroupCard(
                icon = Icons.Rounded.SystemUpdate,
                title = "应用版本与更新",
                accentColor = primaryColor
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column {
                        Text("当前版本", fontSize = 13.sp)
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

            Spacer(Modifier.height(16.dp))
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
