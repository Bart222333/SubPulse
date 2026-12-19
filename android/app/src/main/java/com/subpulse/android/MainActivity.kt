package com.subpulse.android

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.OpenInBrowser
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarOutline
import androidx.compose.material.icons.rounded.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

private sealed interface ScreenRoute {
    data object Home : ScreenRoute
    data class Detail(val itemId: String) : ScreenRoute
    data object Settings : ScreenRoute
}

class MainActivity : ComponentActivity() {
    private lateinit var repository: SubscriptionRepository
    private var lastAutoRefreshMillis: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        repository = SubscriptionRepository.getInstance(applicationContext)
        RefreshWorker.enqueuePeriodic(applicationContext)
        setContent {
            val themePreset by repository.themePreset.collectAsState()
            SubPulseTheme(themePreset = themePreset) {
                SubPulseAppRoot(repository = repository)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        repository.reloadFromDisk()
        val now = System.currentTimeMillis()
        if (now - lastAutoRefreshMillis >= 10_000L) {
            lastAutoRefreshMillis = now
            repository.refreshAll()
        }
    }
}

@Composable
fun SubPulseAppRoot(repository: SubscriptionRepository) {
    val context = LocalContext.current
    val items by repository.items.collectAsState()
    val primaryId by repository.primaryId.collectAsState()
    val themePreset by repository.themePreset.collectAsState()
    val accentColor = resolvedAccentColor(themePreset)
    val widgetOpacity by repository.widgetOpacity.collectAsState()
    val widgetDarkStyle by repository.widgetDarkStyle.collectAsState()
    val webDAVConfig by repository.webDAVConfig.collectAsState()
    val isSyncingWebDAV by repository.isSyncingWebDAV.collectAsState()
    val webDAVStatus by repository.webDAVStatus.collectAsState()
    val refreshingIds by repository.refreshingIds.collectAsState()
    val isRefreshingAll by repository.isRefreshingAll.collectAsState()
    val apiState by repository.apiState.collectAsState()
    val isRefreshingApi by repository.isRefreshingApi.collectAsState()

    var route by remember { mutableStateOf<ScreenRoute>(ScreenRoute.Home) }
    var showFormDialog by remember { mutableStateOf(false) }
    var editingItem by remember { mutableStateOf<SubscriptionItem?>(null) }
    var pendingDeleteItem by remember { mutableStateOf<SubscriptionItem?>(null) }
    var checkingUpdate by remember { mutableStateOf(false) }
    var availableRelease by remember { mutableStateOf<ReleaseInfo?>(null) }
    var downloadProgress by remember { mutableStateOf<Int?>(null) }
    val uiScope = rememberCoroutineScope()
    val currentVersion = remember { UpdateChecker.currentVersionName(context) }

    val primaryItem = remember(items, primaryId) {
        items.firstOrNull { it.id == primaryId } ?: items.firstOrNull()
    }

    BackHandler(enabled = route !is ScreenRoute.Home) {
        route = ScreenRoute.Home
    }

    when (val currentRoute = route) {
        is ScreenRoute.Detail -> {
            val targetItem = items.firstOrNull { it.id == currentRoute.itemId }
            if (targetItem == null) {
                route = ScreenRoute.Home
            } else {
                SubscriptionDetailScreen(
                    item = targetItem,
                    isPrimary = primaryItem?.id == targetItem.id,
                    primaryColor = accentColor,
                    isRefreshing = refreshingIds.contains(targetItem.id),
                    onBack = { route = ScreenRoute.Home },
                    onSetPrimary = {
                        repository.setPrimary(targetItem.id)
                        Toast.makeText(context, "已将「${targetItem.name}」设为主机场", Toast.LENGTH_SHORT).show()
                    },
                    onRefresh = { repository.refreshItem(targetItem.id) },
                    onCopyUrl = {
                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                        cm.setPrimaryClip(ClipData.newPlainText("Subpulse URL", targetItem.url))
                        Toast.makeText(context, "已复制「${targetItem.name}」订阅链接", Toast.LENGTH_SHORT).show()
                    },
                    onOpenWebsite = {
                        targetItem.websiteUrl?.let { web ->
                            runCatching {
                                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(web)))
                            }.onFailure {
                                Toast.makeText(context, "无法打开官网链接", Toast.LENGTH_SHORT).show()
                            }
                        }
                    },
                    onEdit = {
                        editingItem = targetItem
                        showFormDialog = true
                    },
                    onRequestDelete = { pendingDeleteItem = targetItem }
                )
            }
        }

        ScreenRoute.Settings -> {
            SettingsScreen(
                repository = repository,
                themePreset = themePreset,
                primaryColor = accentColor,
                widgetOpacity = widgetOpacity,
                widgetDarkStyle = widgetDarkStyle,
                webDAVConfig = webDAVConfig,
                isSyncingWebDAV = isSyncingWebDAV,
                webDAVStatus = webDAVStatus,
                itemCount = items.size,
                currentVersion = currentVersion,
                checkingUpdate = checkingUpdate,
                onCheckUpdate = {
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
                },
                onBack = { route = ScreenRoute.Home }
            )
        }

        ScreenRoute.Home -> {
            Box(modifier = Modifier.fillMaxSize()) {
                Scaffold(
                    containerColor = MaterialTheme.colorScheme.background,
                    topBar = {
                        // 极简协调顶栏：首字母大写的 Google 风格 Subpulse + 右侧圆形柔和刷新按钮
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .statusBarsPadding()
                                .padding(horizontal = 20.dp, vertical = 14.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = "Subpulse",
                                fontFamily = PlusJakartaFamily,
                                fontSize = 27.sp,
                                fontWeight = FontWeight.Bold,
                                letterSpacing = (-0.6).sp,
                                color = MaterialTheme.colorScheme.onBackground
                            )

                            Surface(
                                onClick = { if (!isRefreshingAll && (items.isNotEmpty() || apiState.hasAnyKey)) repository.refreshAll() },
                                shape = CircleShape,
                                color = MaterialTheme.colorScheme.surface,
                                shadowElevation = 1.dp,
                                modifier = Modifier.size(42.dp)
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    if (isRefreshingAll) {
                                        CircularProgressIndicator(
                                            modifier = Modifier.size(18.dp),
                                            strokeWidth = 2.dp,
                                            color = accentColor
                                        )
                                    } else {
                                        Icon(
                                            imageVector = Icons.Rounded.Refresh,
                                            contentDescription = "刷新全部",
                                            tint = if (items.isEmpty() && !apiState.hasAnyKey) MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f)
                                            else MaterialTheme.colorScheme.onSurface,
                                            modifier = Modifier.size(20.dp)
                                        )
                                    }
                                }
                            }
                        }
                    }
                ) { innerPadding ->
                    if (items.isEmpty() && !apiState.hasAnyKey) {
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
                                    text = "点击右下角 + 添加订阅链接，或点左下角设置导入配置、填写 Wokey / DeepSeek API Key。",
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
                            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 88.dp),
                            verticalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            itemsIndexed(items, key = { _, it -> it.id }) { index, item ->
                                SubscriptionCard(
                                    item = item,
                                    isPrimary = primaryItem?.id == item.id,
                                    primaryColor = accentColor,
                                    isRefreshing = refreshingIds.contains(item.id),
                                    canMoveUp = index > 0,
                                    canMoveDown = index < items.lastIndex,
                                    onOpenDetail = { route = ScreenRoute.Detail(item.id) },
                                    onSetPrimary = {
                                        repository.setPrimary(item.id)
                                        Toast.makeText(context, "已将「${item.name}」设为主机场", Toast.LENGTH_SHORT).show()
                                    },
                                    onMoveUp = { repository.moveItemUp(item.id) },
                                    onMoveDown = { repository.moveItemDown(item.id) },
                                    onCopyUrl = {
                                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                        cm.setPrimaryClip(ClipData.newPlainText("Subpulse URL", item.url))
                                        Toast.makeText(context, "已复制「${item.name}」订阅链接", Toast.LENGTH_SHORT).show()
                                    },
                                    onOpenWebsite = {
                                        item.websiteUrl?.let { web ->
                                            runCatching {
                                                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(web)))
                                            }.onFailure {
                                                Toast.makeText(context, "无法打开官网链接", Toast.LENGTH_SHORT).show()
                                            }
                                        }
                                    },
                                    onRefresh = { repository.refreshItem(item.id) },
                                    onEdit = {
                                        editingItem = item
                                        showFormDialog = true
                                    },
                                    onRequestDelete = { pendingDeleteItem = item }
                                )
                            }

                            item(key = "api_section_header") {
                                Text(
                                    text = "API 用量",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(top = 2.dp)
                                )
                            }

                            itemsIndexed(
                                ApiProvider.entries,
                                key = { _, provider -> "api_${provider.name}" }
                            ) { _, provider ->
                                ApiCard(
                                    provider = provider,
                                    snapshot = apiState.snapshot(provider),
                                    hasKey = apiState.apiKey(provider).isNotEmpty(),
                                    isRefreshing = isRefreshingApi,
                                    primaryColor = accentColor,
                                    onOpenSettings = { route = ScreenRoute.Settings },
                                    onRefresh = { repository.refreshApiUsage() }
                                )
                            }
                        }
                    }
                }

                // 左下角：设置按钮（46dp 圆形柔和按钮，与右下角 + 保持完全一致尺寸）
                Surface(
                    onClick = { route = ScreenRoute.Settings },
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surface,
                    shadowElevation = 3.dp,
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .navigationBarsPadding()
                        .padding(start = 18.dp, bottom = 16.dp)
                        .size(46.dp)
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Rounded.Settings,
                            contentDescription = "设置与同步",
                            tint = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.size(21.dp)
                        )
                    }
                }

                // 右下角：添加订阅按钮（46dp 圆形主题色按钮，与左下角设置对称协调）
                Surface(
                    onClick = {
                        editingItem = null
                        showFormDialog = true
                    },
                    shape = CircleShape,
                    color = accentColor,
                    shadowElevation = 3.dp,
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .navigationBarsPadding()
                        .padding(end = 18.dp, bottom = 16.dp)
                        .size(46.dp)
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = "添加订阅",
                            tint = Color.White,
                            modifier = Modifier.size(22.dp)
                        )
                    }
                }
            }
        }
    }

    // 删除二次确认弹窗
    pendingDeleteItem?.let { target ->
        AlertDialog(
            onDismissRequest = { pendingDeleteItem = null },
            title = { Text("确认删除订阅") },
            text = { Text("删除后将移除「${target.name}」及其本地统计记录，是否继续？") },
            confirmButton = {
                Button(
                    onClick = {
                        repository.deleteItem(target.id)
                        pendingDeleteItem = null
                        if (route is ScreenRoute.Detail) {
                            route = ScreenRoute.Home
                        }
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = AppColors.CriticalRed)
                ) {
                    Text("删除")
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingDeleteItem = null }) {
                    Text("取消")
                }
            }
        )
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
                            color = accentColor
                        )
                    }
                }
            },
            confirmButton = {
                Button(
                    enabled = downloadProgress == null && !rel.apkDownloadUrl.isNullOrBlank(),
                    colors = ButtonDefaults.buttonColors(containerColor = accentColor),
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

    if (showFormDialog) {
        SubscriptionFormDialog(
            initial = editingItem,
            primaryColor = accentColor,
            onDismiss = { showFormDialog = false },
            onSave = { name, url, ua, web, resetDay ->
                val target = editingItem
                if (target == null) {
                    repository.addItem(name, url, ua, web, resetDay)
                } else {
                    repository.updateItem(target.id, name, url, ua, web, resetDay)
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
    canMoveUp: Boolean,
    canMoveDown: Boolean,
    onOpenDetail: () -> Unit,
    onSetPrimary: () -> Unit,
    onMoveUp: () -> Unit,
    onMoveDown: () -> Unit,
    onCopyUrl: () -> Unit,
    onOpenWebsite: () -> Unit,
    onRefresh: () -> Unit,
    onEdit: () -> Unit,
    onRequestDelete: () -> Unit
) {
    val statusColor = AppColors.statusColor(item.statusLevel, primaryColor)
    val animatedProgress by animateFloatAsState(
        targetValue = item.usageRatio ?: 0f,
        animationSpec = spring(dampingRatio = 0.85f, stiffness = 350f),
        label = "card_progress"
    )
    var menuExpanded by remember { mutableStateOf(false) }

    Surface(
        onClick = onOpenDetail,
        shape = RoundedCornerShape(26.dp),
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 1.5.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            // 顶部：星标 + 机场名 + 百分比胶囊 + ⋮ 折叠菜单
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
                    fontSize = 15.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                when {
                    isRefreshing -> CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 2.dp,
                        color = primaryColor
                    )
                    item.isUnlimitedTraffic -> StatusPill("不限流", statusColor)
                    item.usageRatio != null -> StatusPill("${(item.usageRatio!! * 100).roundToInt()}%", statusColor)
                }

                Spacer(Modifier.width(4.dp))

                Box {
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .clickable { menuExpanded = true },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.MoreVert,
                            contentDescription = "更多操作",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(18.dp)
                        )
                    }

                    DropdownMenu(
                        expanded = menuExpanded,
                        onDismissRequest = { menuExpanded = false }
                    ) {
                        DropdownMenuItem(
                            text = { Text(if (isPrimary) "已是主机场" else "设为主机场") },
                            leadingIcon = {
                                Icon(
                                    if (isPrimary) Icons.Rounded.Star else Icons.Rounded.StarOutline,
                                    contentDescription = null,
                                    tint = if (isPrimary) primaryColor else MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            },
                            onClick = {
                                menuExpanded = false
                                onSetPrimary()
                            }
                        )
                        if (canMoveUp) {
                            DropdownMenuItem(
                                text = { Text("上移") },
                                leadingIcon = { Icon(Icons.Rounded.ArrowUpward, contentDescription = null) },
                                onClick = {
                                    menuExpanded = false
                                    onMoveUp()
                                }
                            )
                        }
                        if (canMoveDown) {
                            DropdownMenuItem(
                                text = { Text("下移") },
                                leadingIcon = { Icon(Icons.Rounded.ArrowDownward, contentDescription = null) },
                                onClick = {
                                    menuExpanded = false
                                    onMoveDown()
                                }
                            )
                        }
                        DropdownMenuItem(
                            text = { Text("复制订阅链接") },
                            leadingIcon = { Icon(Icons.Rounded.Link, contentDescription = null) },
                            onClick = {
                                menuExpanded = false
                                onCopyUrl()
                            }
                        )
                        if (!item.websiteUrl.isNullOrBlank()) {
                            DropdownMenuItem(
                                text = { Text("打开官网") },
                                leadingIcon = { Icon(Icons.Rounded.OpenInBrowser, contentDescription = null) },
                                onClick = {
                                    menuExpanded = false
                                    onOpenWebsite()
                                }
                            )
                        }
                        DropdownMenuItem(
                            text = { Text("刷新流量") },
                            leadingIcon = { Icon(Icons.Rounded.Refresh, contentDescription = null) },
                            onClick = {
                                menuExpanded = false
                                onRefresh()
                            }
                        )
                        DropdownMenuItem(
                            text = { Text("编辑订阅") },
                            leadingIcon = { Icon(Icons.Rounded.Edit, contentDescription = null) },
                            onClick = {
                                menuExpanded = false
                                onEdit()
                            }
                        )
                        HorizontalDivider()
                        DropdownMenuItem(
                            text = { Text("删除", color = AppColors.CriticalRed) },
                            leadingIcon = {
                                Icon(Icons.Rounded.DeleteOutline, contentDescription = null, tint = AppColors.CriticalRed)
                            },
                            onClick = {
                                menuExpanded = false
                                onRequestDelete()
                            }
                        )
                    }
                }
            }

            Spacer(Modifier.height(10.dp))

            if (item.lastError != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant)
                        .padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Rounded.WarningAmber,
                        contentDescription = null,
                        tint = AppColors.WarningAmber,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        text = item.lastError,
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            } else {
                // 方案 B：FlClash 嵌套圆角双小块（左：剩余流量 / 右：今日昨日消耗）
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    NestedMetricTile(
                        label = if (item.isUnlimitedTraffic) "已用流量" else "剩余流量",
                        value = if (item.isUnlimitedTraffic) ByteFormatter.format(item.usedBytes) else ByteFormatter.format(item.remainingBytes),
                        subText = if (item.isUnlimitedTraffic) "不限流量" else "总 ${ByteFormatter.format(item.totalBytes)}",
                        modifier = Modifier.weight(1f)
                    )
                    NestedMetricTile(
                        label = "今日消耗",
                        value = ByteFormatter.format(item.todayUsedBytes),
                        valueColor = statusColor,
                        subText = "昨日 ${ByteFormatter.format(item.yesterdayUsedBytesAccurate)}",
                        modifier = Modifier.weight(1f)
                    )
                }

                if (!item.isUnlimitedTraffic) {
                    Spacer(Modifier.height(10.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(6.dp)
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
                }
            }

            Spacer(Modifier.height(10.dp))

            // 干净的最后一行：完整到期时间 + 更新时间（所有操作均已收进右上角 ⋮ 和全屏详情页）
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = buildString {
                        append(item.expireDateText)
                        item.daysUntilReset()?.let { d ->
                            append(if (d == 0) " · 今日重置" else " · 距重置 $d 天")
                        }
                    },
                    fontSize = 11.5.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                val rel = ByteFormatter.relativeTime(item.lastUpdatedMillis)
                if (rel.isNotEmpty()) {
                    Spacer(Modifier.width(8.dp))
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

@Composable
private fun SubscriptionFormDialog(
    initial: SubscriptionItem?,
    primaryColor: Color,
    onDismiss: () -> Unit,
    onSave: (String, String, String, String?, Int?) -> Unit
) {
    var name by remember { mutableStateOf(initial?.name ?: "") }
    var url by remember { mutableStateOf(initial?.url ?: "") }
    var ua by remember { mutableStateOf(initial?.userAgent ?: "clash.meta") }
    var websiteUrl by remember { mutableStateOf(initial?.websiteUrl ?: "") }
    var resetDayText by remember { mutableStateOf(initial?.resetDay?.toString() ?: "") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (initial == null) "添加订阅" else "编辑订阅", fontWeight = FontWeight.SemiBold) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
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
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    UserAgentPresets.all.forEach { preset ->
                        FilterChip(
                            selected = ua.equals(preset, ignoreCase = true),
                            onClick = { ua = preset },
                            label = { Text(preset, fontSize = 11.sp) }
                        )
                    }
                }
                OutlinedTextField(
                    value = websiteUrl,
                    onValueChange = { websiteUrl = it },
                    label = { Text("官网 / 续费链接（可选）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = resetDayText,
                    onValueChange = { resetDayText = it.filter { c -> c.isDigit() }.take(2) },
                    label = { Text("每月流量重置日（1-31，可选）") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    val resetDay = resetDayText.toIntOrNull()?.takeIf { it in 1..31 }
                    onSave(name, url, ua, websiteUrl.trim().takeIf { it.isNotEmpty() }, resetDay)
                },
                enabled = name.isNotBlank() && url.isNotBlank(),
                colors = ButtonDefaults.buttonColors(containerColor = primaryColor)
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
