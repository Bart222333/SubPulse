package com.subpulse.android

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarOutline
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material.icons.rounded.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import kotlinx.coroutines.launch
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt

class MainActivity : ComponentActivity() {
    private lateinit var repository: SubscriptionRepository
    private var lastAutoRefreshMillis: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        repository = SubscriptionRepository(applicationContext)
        lastAutoRefreshMillis = System.currentTimeMillis()
        setContent {
            val themePreset by repository.themePreset.collectAsState()
            SubPulseTheme(themePreset = themePreset) {
                SubPulseScreen(repository = repository)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        repository.reloadFromDisk()
        val now = System.currentTimeMillis()
        // 每次进入或从后台切回前台时自动刷新（10 秒内不重复触发）
        if (now - lastAutoRefreshMillis >= 10_000L) {
            lastAutoRefreshMillis = now
            repository.refreshAll()
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SubPulseScreen(repository: SubscriptionRepository) {
    val context = LocalContext.current
    val items by repository.items.collectAsState()
    val primaryId by repository.primaryId.collectAsState()
    val themePreset by repository.themePreset.collectAsState()
    val widgetOpacity by repository.widgetOpacity.collectAsState()
    val widgetDarkStyle by repository.widgetDarkStyle.collectAsState()
    val refreshingIds by repository.refreshingIds.collectAsState()
    val isRefreshingAll by repository.isRefreshingAll.collectAsState()

    var showFormDialog by remember { mutableStateOf(false) }
    var editingItem by remember { mutableStateOf<SubscriptionItem?>(null) }
    var showMoreMenu by remember { mutableStateOf(false) }
    var showThemeDialog by remember { mutableStateOf(false) }
    var checkingUpdate by remember { mutableStateOf(false) }
    var availableRelease by remember { mutableStateOf<ReleaseInfo?>(null) }
    var downloadProgress by remember { mutableStateOf<Int?>(null) }
    val uiScope = rememberCoroutineScope()
    val currentVersion = remember { UpdateChecker.currentVersionName(context) }

    val primaryItem = remember(items, primaryId) {
        items.firstOrNull { it.id == primaryId } ?: items.firstOrNull()
    }
    val subtitleText = remember(primaryItem) {
        when {
            primaryItem == null -> "机场订阅流量监控"
            primaryItem.remainingBytes != null -> "主机场（${primaryItem.name}）剩 ${ByteFormatter.format(primaryItem.remainingBytes)}"
            else -> "主机场：${primaryItem.name}"
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        Scaffold(
            containerColor = MaterialTheme.colorScheme.background,
            topBar = {
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.background
                    ),
                    title = {
                        Column {
                            Text(
                                text = "SubPulse",
                                fontSize = 20.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = subtitleText,
                                fontSize = 12.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    },
                    actions = {
                        IconButton(
                            onClick = { repository.refreshAll() },
                            enabled = !isRefreshingAll && items.isNotEmpty()
                        ) {
                            if (isRefreshingAll) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(18.dp),
                                    strokeWidth = 2.dp,
                                    color = themePreset.color
                                )
                            } else {
                                Icon(Icons.Rounded.Refresh, contentDescription = "刷新全部")
                            }
                        }
                    }
                )
            },
            floatingActionButton = {
                FloatingActionButton(
                    onClick = {
                        editingItem = null
                        showFormDialog = true
                    },
                    containerColor = themePreset.color,
                    contentColor = Color.White,
                    shape = RoundedCornerShape(16.dp)
                ) {
                    Icon(Icons.Rounded.Add, contentDescription = "添加订阅")
                }
            }
        ) { innerPadding ->
            if (items.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(innerPadding)
                        .padding(32.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = "还没有添加机场订阅",
                            fontSize = 17.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onBackground
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = "点击右下角 + 添加订阅链接，或点左下角菜单粘贴其他端导出的 JSON 配置。",
                            fontSize = 13.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(innerPadding),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 88.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    items(items, key = { it.id }) { item ->
                        SubscriptionCard(
                            item = item,
                            isPrimary = primaryItem?.id == item.id,
                            primaryColor = themePreset.color,
                            isRefreshing = refreshingIds.contains(item.id),
                            onSetPrimary = {
                                repository.setPrimary(item.id)
                                Toast.makeText(context, "已将「${item.name}」设为主机场", Toast.LENGTH_SHORT).show()
                            },
                            onRefresh = { repository.refreshItem(item.id) },
                            onEdit = {
                                editingItem = item
                                showFormDialog = true
                            },
                            onDelete = { repository.deleteItem(item.id) }
                        )
                    }
                }
            }
        }

        // 左下角更多菜单按钮（与右下角 + 对称）
        Box(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .navigationBarsPadding()
                .padding(start = 16.dp, bottom = 16.dp)
        ) {
            FloatingActionButton(
                onClick = { showMoreMenu = true },
                containerColor = MaterialTheme.colorScheme.surface,
                contentColor = MaterialTheme.colorScheme.onSurface,
                shape = RoundedCornerShape(16.dp)
            ) {
                Icon(Icons.Rounded.MoreVert, contentDescription = "更多选项")
            }

            DropdownMenu(
                expanded = showMoreMenu,
                onDismissRequest = { showMoreMenu = false }
            ) {
                DropdownMenuItem(
                    text = { Text("主题颜色（${themePreset.label}）") },
                    leadingIcon = {
                        Icon(
                            Icons.Rounded.Palette,
                            contentDescription = null,
                            tint = themePreset.color
                        )
                    },
                    onClick = {
                        showMoreMenu = false
                        showThemeDialog = true
                    }
                )
                DropdownMenuItem(
                    text = { Text("导出配置到剪贴板") },
                    leadingIcon = { Icon(Icons.Rounded.ContentCopy, contentDescription = null) },
                    onClick = {
                        showMoreMenu = false
                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                        cm.setPrimaryClip(ClipData.newPlainText("SubPulse", repository.exportJson()))
                        Toast.makeText(context, "已复制 ${items.size} 条订阅配置", Toast.LENGTH_SHORT).show()
                    }
                )
                DropdownMenuItem(
                    text = { Text("从剪贴板导入配置") },
                    leadingIcon = { Icon(Icons.Rounded.ContentPasteGo, contentDescription = null) },
                    onClick = {
                        showMoreMenu = false
                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                        val text = cm.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString()
                        if (text.isNullOrBlank()) {
                            Toast.makeText(context, "剪贴板为空", Toast.LENGTH_SHORT).show()
                        } else {
                            repository.importJson(text).fold(
                                onSuccess = { count ->
                                    Toast.makeText(context, "成功导入 $count 条新订阅", Toast.LENGTH_SHORT).show()
                                },
                                onFailure = { err ->
                                    Toast.makeText(context, err.message ?: "导入失败", Toast.LENGTH_SHORT).show()
                                }
                            )
                        }
                    }
                )
                DropdownMenuItem(
                    text = { Text(if (checkingUpdate) "正在检查更新…" else "检查更新（v$currentVersion）") },
                    leadingIcon = { Icon(Icons.Rounded.SystemUpdate, contentDescription = null) },
                    enabled = !checkingUpdate,
                    onClick = {
                        showMoreMenu = false
                        checkingUpdate = true
                        uiScope.launch {
                            val result = UpdateChecker.fetchLatestRelease()
                            checkingUpdate = false
                            result.fold(
                                onSuccess = { rel ->
                                    if (UpdateChecker.isNewerVersion(rel.version, currentVersion)) {
                                        availableRelease = rel
                                    } else {
                                        Toast.makeText(context, "当前已是最新版本（v$currentVersion）", Toast.LENGTH_SHORT).show()
                                    }
                                },
                                onFailure = { err ->
                                    Toast.makeText(context, err.message ?: "检查更新失败", Toast.LENGTH_SHORT).show()
                                }
                            )
                        }
                    }
                )
            }
        }
    }

    availableRelease?.let { rel ->
        AlertDialog(
            onDismissRequest = { if (downloadProgress == null) availableRelease = null },
            title = { Text("发现新版本 v${rel.version}") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = rel.notes,
                        fontSize = 13.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    downloadProgress?.let { pct ->
                        Text(
                            text = "正在下载安装包… $pct%",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = themePreset.color
                        )
                    }
                }
            },
            confirmButton = {
                Button(
                    enabled = downloadProgress == null && !rel.apkDownloadUrl.isNullOrBlank(),
                    colors = ButtonDefaults.buttonColors(containerColor = themePreset.color),
                    onClick = {
                        val url = rel.apkDownloadUrl ?: return@Button
                        downloadProgress = 0
                        uiScope.launch {
                            val res = UpdateChecker.downloadApk(context, url) { pct ->
                                downloadProgress = pct
                            }
                            downloadProgress = null
                            res.fold(
                                onSuccess = { file ->
                                    availableRelease = null
                                    UpdateChecker.installApk(context, file)
                                },
                                onFailure = { err ->
                                    Toast.makeText(context, err.message ?: "下载失败", Toast.LENGTH_SHORT).show()
                                }
                            )
                        }
                    }
                ) {
                    Text(if (downloadProgress != null) "下载中…" else "立即下载更新")
                }
            },
            dismissButton = {
                TextButton(
                    enabled = downloadProgress == null,
                    onClick = { availableRelease = null }
                ) {
                    Text("稍后再说")
                }
            }
        )
    }

    if (showThemeDialog) {
        AlertDialog(
            onDismissRequest = { showThemeDialog = false },
            title = { Text("主题与小组件外观") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    ThemePreset.entries.forEach { preset ->
                        val selected = preset == themePreset
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(
                                    if (selected) preset.color.copy(alpha = 0.12f)
                                    else Color.Transparent
                                )
                                .clickable {
                                    repository.setThemePreset(preset)
                                }
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(22.dp)
                                    .clip(CircleShape)
                                    .background(preset.color)
                                    .border(
                                        width = if (selected) 2.dp else 0.dp,
                                        color = if (selected) MaterialTheme.colorScheme.onSurface else Color.Transparent,
                                        shape = CircleShape
                                    )
                            )
                            Spacer(Modifier.width(12.dp))
                            Text(
                                text = preset.label,
                                fontSize = 15.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                modifier = Modifier.weight(1f)
                            )
                            if (selected) {
                                Icon(
                                    Icons.Rounded.Check,
                                    contentDescription = null,
                                    tint = preset.color,
                                    modifier = Modifier.size(18.dp)
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(4.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        val darkSelected = widgetDarkStyle
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(10.dp))
                                .background(
                                    if (darkSelected) themePreset.color.copy(alpha = 0.16f)
                                    else MaterialTheme.colorScheme.surfaceVariant
                                )
                                .clickable { repository.setWidgetDarkStyle(true) }
                                .padding(vertical = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "暗透白字",
                                fontSize = 13.sp,
                                fontWeight = if (darkSelected) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (darkSelected) themePreset.color else MaterialTheme.colorScheme.onSurface
                            )
                        }
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(10.dp))
                                .background(
                                    if (!darkSelected) themePreset.color.copy(alpha = 0.16f)
                                    else MaterialTheme.colorScheme.surfaceVariant
                                )
                                .clickable { repository.setWidgetDarkStyle(false) }
                                .padding(vertical = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "浅色黑字",
                                fontSize = 13.sp,
                                fontWeight = if (!darkSelected) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (!darkSelected) themePreset.color else MaterialTheme.colorScheme.onSurface
                            )
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "小组件背景不透明度",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium
                        )
                        Text(
                            text = "${widgetOpacity}%",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = themePreset.color
                        )
                    }

                    Slider(
                        value = widgetOpacity.toFloat(),
                        onValueChange = { repository.setWidgetOpacity(it.roundToInt()) },
                        valueRange = 0f..100f,
                        colors = SliderDefaults.colors(
                            thumbColor = themePreset.color,
                            activeTrackColor = themePreset.color
                        )
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = { showThemeDialog = false }) {
                    Text("完成")
                }
            }
        )
    }

    if (showFormDialog) {
        SubscriptionFormDialog(
            initial = editingItem,
            onDismiss = { showFormDialog = false },
            onSave = { name, url, ua ->
                val target = editingItem
                if (target == null) {
                    repository.addItem(name, url, ua)
                } else {
                    repository.updateItem(target.id, name, url, ua)
                }
                showFormDialog = false
            }
        )
    }
}

@Composable
private fun SubscriptionCard(
    item: SubscriptionItem,
    isPrimary: Boolean,
    primaryColor: Color,
    isRefreshing: Boolean,
    onSetPrimary: () -> Unit,
    onRefresh: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit
) {
    val statusColor = AppColors.statusColor(item.statusLevel, primaryColor)
    val animatedProgress by animateFloatAsState(
        targetValue = item.usageRatio ?: 0f,
        animationSpec = spring(dampingRatio = 0.85f, stiffness = 350f),
        label = "progress"
    )

    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.5.dp)
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = if (isPrimary) Icons.Rounded.Star else Icons.Rounded.StarOutline,
                    contentDescription = if (isPrimary) "主机场" else "设为主机场",
                    tint = if (isPrimary) primaryColor else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.45f),
                    modifier = Modifier
                        .size(20.dp)
                        .clickable { onSetPrimary() }
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    text = item.name,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (isRefreshing) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 2.dp,
                        color = primaryColor
                    )
                } else if (item.usageRatio != null) {
                    Text(
                        text = "${(item.usageRatio!! * 100).roundToInt()}%",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = statusColor
                    )
                }
            }

            Spacer(Modifier.height(10.dp))

            // 圆角胶囊进度条
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(7.dp)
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

            Spacer(Modifier.height(10.dp))

            if (item.lastError != null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = Icons.Rounded.WarningAmber,
                        contentDescription = null,
                        tint = AppColors.WarningAmber,
                        modifier = Modifier.size(15.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        text = item.lastError,
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        text = "已用 ${ByteFormatter.format(item.usedBytes)} / ${ByteFormatter.format(item.totalBytes)}",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Text(
                        text = "剩 ${ByteFormatter.format(item.remainingBytes)}",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                }

                Spacer(Modifier.height(4.dp))

                Text(
                    text = "今日 ${ByteFormatter.format(item.todayUsedBytes)}  ·  昨日 ${ByteFormatter.format(item.yesterdayUsedBytes)}",
                    fontSize = 11.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            Spacer(Modifier.height(8.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = item.expireDateText,
                    fontSize = 11.5.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )

                val rel = ByteFormatter.relativeTime(item.lastUpdatedMillis)
                if (rel.isNotEmpty()) {
                    Text(
                        text = rel,
                        fontSize = 11.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.7f)
                    )
                    Spacer(Modifier.width(4.dp))
                }

                IconButton(onClick = onRefresh, modifier = Modifier.size(30.dp)) {
                    Icon(
                        Icons.Rounded.Refresh,
                        contentDescription = "刷新",
                        modifier = Modifier.size(16.dp),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                IconButton(onClick = onEdit, modifier = Modifier.size(30.dp)) {
                    Icon(
                        Icons.Rounded.Edit,
                        contentDescription = "编辑",
                        modifier = Modifier.size(16.dp),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                IconButton(onClick = onDelete, modifier = Modifier.size(30.dp)) {
                    Icon(
                        Icons.Rounded.DeleteOutline,
                        contentDescription = "删除",
                        modifier = Modifier.size(16.dp),
                        tint = AppColors.CriticalRed
                    )
                }
            }
        }
    }
}

@Composable
private fun SubscriptionFormDialog(
    initial: SubscriptionItem?,
    onDismiss: () -> Unit,
    onSave: (String, String, String) -> Unit
) {
    var name by remember { mutableStateOf(initial?.name ?: "") }
    var url by remember { mutableStateOf(initial?.url ?: "") }
    var ua by remember { mutableStateOf(initial?.userAgent ?: "clash.meta") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (initial == null) "添加订阅" else "编辑订阅", fontWeight = FontWeight.SemiBold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("机场名称") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = url,
                    onValueChange = { url = it },
                    label = { Text("订阅链接（URL）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = ua,
                    onValueChange = { ua = it },
                    label = { Text("User-Agent") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = { onSave(name, url, ua) },
                enabled = name.isNotBlank() && url.isNotBlank(),
                colors = ButtonDefaults.buttonColors(containerColor = AppColors.ForestGreen)
            ) {
                Text("保存并拉取")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("取消")
            }
        }
    )
}
