package com.subpulse.android

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

class SubscriptionRepository private constructor(context: Context) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("subpulse_prefs", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val _items = MutableStateFlow<List<SubscriptionItem>>(emptyList())
    val items: StateFlow<List<SubscriptionItem>> = _items.asStateFlow()

    private val _primaryId = MutableStateFlow<String?>(null)
    val primaryId: StateFlow<String?> = _primaryId.asStateFlow()

    private val _themePreset = MutableStateFlow(ThemePreset.FOREST_GREEN)
    val themePreset: StateFlow<ThemePreset> = _themePreset.asStateFlow()

    private val _widgetOpacity = MutableStateFlow(22)
    val widgetOpacity: StateFlow<Int> = _widgetOpacity.asStateFlow()

    private val _widgetDarkStyle = MutableStateFlow(true)
    val widgetDarkStyle: StateFlow<Boolean> = _widgetDarkStyle.asStateFlow()

    private val _webDAVConfig = MutableStateFlow(WebDAVConfig())
    val webDAVConfig: StateFlow<WebDAVConfig> = _webDAVConfig.asStateFlow()

    private val _isSyncingWebDAV = MutableStateFlow(false)
    val isSyncingWebDAV: StateFlow<Boolean> = _isSyncingWebDAV.asStateFlow()

    private val _webDAVStatus = MutableStateFlow<String?>(null)
    val webDAVStatus: StateFlow<String?> = _webDAVStatus.asStateFlow()

    private val _refreshingIds = MutableStateFlow<Set<String>>(emptySet())
    val refreshingIds: StateFlow<Set<String>> = _refreshingIds.asStateFlow()

    private val _isRefreshingAll = MutableStateFlow(false)
    val isRefreshingAll: StateFlow<Boolean> = _isRefreshingAll.asStateFlow()

    private val _apiState = MutableStateFlow(ApiUsageState())
    val apiState: StateFlow<ApiUsageState> = _apiState.asStateFlow()

    private val _isRefreshingApi = MutableStateFlow(false)
    val isRefreshingApi: StateFlow<Boolean> = _isRefreshingApi.asStateFlow()

    init {
        load()
    }

    fun reloadFromDisk() {
        load()
    }

    fun getPrimaryItem(): SubscriptionItem? {
        val list = _items.value
        if (list.isEmpty()) return null
        val pid = _primaryId.value
        return list.firstOrNull { it.id == pid } ?: list.first()
    }

    fun setPrimary(id: String) {
        _primaryId.value = id
        prefs.edit().putString(KEY_PRIMARY_ID, id).apply()
        SubPulseWidgetProvider.requestUpdate(appContext)
        triggerAutoWebDAVPush()
    }

    fun setThemePreset(preset: ThemePreset) {
        _themePreset.value = preset
        prefs.edit().putString(KEY_THEME_PRESET, preset.key).apply()
        SubPulseWidgetProvider.requestUpdate(appContext)
    }

    fun setWidgetOpacity(percent: Int) {
        val clamped = percent.coerceIn(0, 100)
        _widgetOpacity.value = clamped
        prefs.edit().putInt(KEY_WIDGET_OPACITY, clamped).apply()
        SubPulseWidgetProvider.requestUpdate(appContext)
    }

    fun setWidgetDarkStyle(isDark: Boolean) {
        _widgetDarkStyle.value = isDark
        prefs.edit().putBoolean(KEY_WIDGET_DARK_STYLE, isDark).apply()
        SubPulseWidgetProvider.requestUpdate(appContext)
    }

    fun updateWebDAVConfig(config: WebDAVConfig) {
        _webDAVConfig.value = config
        val obj = JSONObject().apply {
            put("enabled", config.enabled)
            put("serverUrl", config.serverUrl)
            put("username", config.username)
            put("password", config.password)
            put("remotePath", config.remotePath)
            put("encryptionPassphrase", config.encryptionPassphrase)
            put("autoSync", config.autoSync)
        }
        prefs.edit().putString(KEY_WEBDAV_CONFIG, obj.toString()).apply()
    }

    fun addItem(
        name: String,
        url: String,
        userAgent: String,
        websiteUrl: String? = null,
        resetDay: Int? = null
    ) {
        val item = SubscriptionItem(
            name = name.trim().ifEmpty { "未命名机场" },
            url = url.trim(),
            userAgent = userAgent.trim().ifEmpty { "clash.meta" },
            websiteUrl = websiteUrl?.trim()?.takeIf { it.isNotEmpty() },
            resetDay = resetDay?.takeIf { it in 1..31 }
        )
        _items.update { it + item }
        if (_primaryId.value == null) {
            _primaryId.value = item.id
            prefs.edit().putString(KEY_PRIMARY_ID, item.id).apply()
        }
        save()
        triggerAutoWebDAVPush()
        refreshItem(item.id)
    }

    fun updateItem(
        id: String,
        name: String,
        url: String,
        userAgent: String,
        websiteUrl: String? = null,
        resetDay: Int? = null
    ) {
        val cleanUrl = url.trim()
        _items.update { list ->
            list.map { item ->
                if (item.id == id) {
                    val base = if (item.url != cleanUrl) item.resetTrafficHistoryForURLChange() else item
                    base.copy(
                        name = name.trim().ifEmpty { "未命名机场" },
                        url = cleanUrl,
                        userAgent = userAgent.trim().ifEmpty { "clash.meta" },
                        websiteUrl = websiteUrl?.trim()?.takeIf { it.isNotEmpty() },
                        resetDay = resetDay?.takeIf { it in 1..31 }
                    )
                } else item
            }
        }
        save()
        triggerAutoWebDAVPush()
        refreshItem(id)
    }

    fun deleteItem(id: String) {
        _items.update { list -> list.filterNot { it.id == id } }
        if (_primaryId.value == id) {
            val nextId = _items.value.firstOrNull()?.id
            _primaryId.value = nextId
            prefs.edit().putString(KEY_PRIMARY_ID, nextId).apply()
        }
        save()
        triggerAutoWebDAVPush()
    }

    fun moveItemUp(id: String) {
        _items.update { list ->
            val idx = list.indexOfFirst { it.id == id }
            if (idx <= 0) return@update list
            val mutable = list.toMutableList()
            val item = mutable.removeAt(idx)
            mutable.add(idx - 1, item)
            mutable
        }
        save()
        triggerAutoWebDAVPush()
    }

    fun moveItemDown(id: String) {
        _items.update { list ->
            val idx = list.indexOfFirst { it.id == id }
            if (idx < 0 || idx >= list.lastIndex) return@update list
            val mutable = list.toMutableList()
            val item = mutable.removeAt(idx)
            mutable.add(idx + 1, item)
            mutable
        }
        save()
        triggerAutoWebDAVPush()
    }

    fun refreshItem(id: String) {
        val target = _items.value.firstOrNull { it.id == id } ?: return
        scope.launch {
            _refreshingIds.update { it + id }
            val result = SubscriptionFetcher.fetchTraffic(target.url, target.userAgent)
            val now = System.currentTimeMillis()
            _items.update { list ->
                list.map { item ->
                    if (item.id != id) return@map item
                    result.fold(
                        onSuccess = { info -> item.withRefreshedTraffic(info, now) },
                        onFailure = { err ->
                            item.copy(
                                lastUpdatedMillis = now,
                                lastError = err.message ?: "刷新失败"
                            )
                        }
                    )
                }
            }
            _refreshingIds.update { it - id }
            save()
        }
    }

    fun refreshAll() {
        if (_items.value.isEmpty() && !_apiState.value.hasAnyKey) return
        scope.launch {
            _isRefreshingAll.value = true
            try {
                refreshAllSuspend()
            } finally {
                _isRefreshingAll.value = false
            }
        }
    }

    suspend fun refreshAllSuspend() = coroutineScope {
        val currentIds = _items.value.map { it.id }
        if (currentIds.isEmpty() && !_apiState.value.hasAnyKey) return@coroutineScope
        val apiJob = async(Dispatchers.IO) { refreshApiUsageSuspend() }
        currentIds.map { id ->
            async(Dispatchers.IO) {
                val target = _items.value.firstOrNull { it.id == id } ?: return@async
                _refreshingIds.update { it + id }
                try {
                    val result = SubscriptionFetcher.fetchTraffic(target.url, target.userAgent)
                    val now = System.currentTimeMillis()
                    // 使用原子 update 避免多订阅并发写 StateFlow 互相覆盖
                    _items.update { list ->
                        list.map { item ->
                            if (item.id != id) return@map item
                            result.fold(
                                onSuccess = { info -> item.withRefreshedTraffic(info, now) },
                                onFailure = { err ->
                                    item.copy(
                                        lastUpdatedMillis = now,
                                        lastError = err.message ?: "刷新失败"
                                    )
                                }
                            )
                        }
                    }
                } finally {
                    _refreshingIds.update { it - id }
                }
            }
        }.awaitAll()
        apiJob.await()
        save()
    }

    // MARK: - API 用量模块（Wokey / DeepSeek）

    fun updateApiKeys(wokeyKey: String, deepseekKey: String): Boolean {
        val (next, changed) = _apiState.value.withUpdatedApiKeys(wokeyKey, deepseekKey)
        if (!changed) return false
        _apiState.value = next
        saveApiState()
        triggerAutoWebDAVPush()
        refreshApiUsage()
        return true
    }

    fun refreshApiUsage() {
        scope.launch { refreshApiUsageSuspend() }
    }

    suspend fun refreshApiUsageSuspend() {
        if (!_apiState.value.hasAnyKey || _isRefreshingApi.value) return
        _isRefreshingApi.value = true
        try {
            for (provider in ApiProvider.entries) {
                val key = _apiState.value.apiKey(provider)
                if (key.isEmpty()) continue
                val now = System.currentTimeMillis()
                val current = _apiState.value.snapshot(provider)
                val nextSnapshot = when (provider) {
                    ApiProvider.WOKEY -> ApiUsageFetcher.fetchWokey(key).fold(
                        onSuccess = { result ->
                            current.copy(
                                currency = ApiProvider.WOKEY.currency,
                                totalUsed = result.usage?.totalUsd ?: current.totalUsed,
                                requestCount = result.usage?.requestCount ?: current.requestCount,
                                inputTokens = result.usage?.inputTokens ?: current.inputTokens,
                                outputTokens = result.usage?.outputTokens ?: current.outputTokens,
                                todayUsed = result.keyUsage?.todayUsed ?: current.todayUsed,
                                weeklyUsed = result.keyUsage?.weeklyUsed ?: current.weeklyUsed,
                                monthlyUsed = result.keyUsage?.monthlyUsed ?: current.monthlyUsed
                            ).withAppliedBalance(result.balance.availableUsd, now)
                        },
                        // 刷新失败保留上次数据，仅记录错误状态
                        onFailure = { err ->
                            current.copy(lastUpdatedMillis = now, lastError = err.message ?: "刷新失败")
                        }
                    )
                    ApiProvider.DEEPSEEK -> ApiUsageFetcher.fetchDeepSeek(key).fold(
                        onSuccess = { info ->
                            current.copy(
                                currency = info.currency,
                                isAvailable = info.isAvailable
                            ).withAppliedBalance(info.totalBalance, now)
                        },
                        onFailure = { err ->
                            current.copy(lastUpdatedMillis = now, lastError = err.message ?: "刷新失败")
                        }
                    )
                }
                _apiState.update { it.withSnapshot(provider, nextSnapshot) }
                saveApiState()
            }
        } finally {
            _isRefreshingApi.value = false
        }
    }

    private fun saveApiState() {
        val state = _apiState.value
        fun snapshotJson(snap: ApiUsageSnapshot): JSONObject = JSONObject().apply {
            snap.balance?.let { put("balance", it) }
            put("currency", snap.currency)
            snap.isAvailable?.let { put("isAvailable", it) }
            snap.totalUsed?.let { put("totalUsed", it) }
            snap.requestCount?.let { put("requestCount", it) }
            snap.inputTokens?.let { put("inputTokens", it) }
            snap.outputTokens?.let { put("outputTokens", it) }
            snap.todayUsed?.let { put("todayUsed", it) }
            snap.weeklyUsed?.let { put("weeklyUsed", it) }
            snap.monthlyUsed?.let { put("monthlyUsed", it) }
            snap.lastUpdatedMillis?.let { put("lastUpdatedMillis", it) }
            snap.lastError?.let { put("lastError", it) }
            if (snap.dailySpendHistory.isNotEmpty()) {
                val histObj = JSONObject()
                snap.dailySpendHistory.forEach { (k, v) -> histObj.put(k, v) }
                put("dailySpendHistory", histObj)
            }
            snap.lastKnownBalance?.let { put("lastKnownBalance", it) }
            snap.lastBalanceDateKey?.let { put("lastBalanceDateKey", it) }
        }
        val obj = JSONObject().apply {
            put("wokeyApiKey", state.wokeyApiKey)
            put("deepseekApiKey", state.deepseekApiKey)
            put("wokey", snapshotJson(state.wokey))
            put("deepseek", snapshotJson(state.deepseek))
        }
        prefs.edit().putString(KEY_API_STATE, obj.toString()).apply()
    }

    private fun loadApiState() {
        val raw = prefs.getString(KEY_API_STATE, null) ?: return
        runCatching {
            fun parseSnapshot(obj: JSONObject?, fallbackCurrency: String): ApiUsageSnapshot {
                if (obj == null) return ApiUsageSnapshot(currency = fallbackCurrency)
                fun optDouble(key: String): Double? =
                    if (obj.has(key) && !obj.isNull(key)) obj.optDouble(key) else null
                fun optLong(key: String): Long? =
                    if (obj.has(key) && !obj.isNull(key)) obj.optLong(key) else null
                val history = mutableMapOf<String, Double>()
                obj.optJSONObject("dailySpendHistory")?.let { hObj ->
                    val keys = hObj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        history[k] = hObj.optDouble(k, 0.0)
                    }
                }
                return ApiUsageSnapshot(
                    balance = optDouble("balance"),
                    currency = obj.optString("currency", fallbackCurrency),
                    isAvailable = if (obj.has("isAvailable") && !obj.isNull("isAvailable")) obj.optBoolean("isAvailable") else null,
                    totalUsed = optDouble("totalUsed"),
                    requestCount = optLong("requestCount"),
                    inputTokens = optLong("inputTokens"),
                    outputTokens = optLong("outputTokens"),
                    todayUsed = optDouble("todayUsed"),
                    weeklyUsed = optDouble("weeklyUsed"),
                    monthlyUsed = optDouble("monthlyUsed"),
                    lastUpdatedMillis = optLong("lastUpdatedMillis"),
                    lastError = if (obj.has("lastError") && !obj.isNull("lastError")) obj.optString("lastError") else null,
                    dailySpendHistory = history,
                    lastKnownBalance = optDouble("lastKnownBalance"),
                    lastBalanceDateKey = if (obj.has("lastBalanceDateKey") && !obj.isNull("lastBalanceDateKey")) obj.optString("lastBalanceDateKey") else null
                )
            }
            val root = JSONObject(raw)
            _apiState.value = ApiUsageState(
                wokeyApiKey = root.optString("wokeyApiKey", ""),
                deepseekApiKey = root.optString("deepseekApiKey", ""),
                wokey = parseSnapshot(root.optJSONObject("wokey"), ApiProvider.WOKEY.currency),
                deepseek = parseSnapshot(root.optJSONObject("deepseek"), ApiProvider.DEEPSEEK.currency)
            )
        }
    }

    // MARK: - 剪贴板 / WebDAV JSON v2 同步

    fun exportJson(): String {
        val primaryUrl = getPrimaryItem()?.url
        val arr = JSONArray()
        _items.value.forEach { item ->
            arr.put(JSONObject().apply {
                put("name", item.name)
                put("url", item.url)
                put("userAgent", item.userAgent)
                item.websiteUrl?.let { put("websiteURL", it) }
                item.resetDay?.let { put("resetDay", it) }
            })
        }
        return JSONObject().apply {
            put("version", 2)
            put("updatedAt", System.currentTimeMillis() / 1000L)
            if (primaryUrl != null) put("primaryUrl", primaryUrl)
            put("subscriptions", arr)
            // v1.6：API 用量模块 key（旧版本忽略未知字段，向后兼容）
            if (_apiState.value.wokeyApiKey.isNotEmpty()) put("wokeyApiKey", _apiState.value.wokeyApiKey)
            if (_apiState.value.deepseekApiKey.isNotEmpty()) put("deepseekApiKey", _apiState.value.deepseekApiKey)
        }.toString(2)
    }

    fun importJson(jsonText: String, replaceOrder: Boolean = false): Result<Pair<Int, Int>> {
        return try {
            val root = JSONObject(jsonText)
            val arr = root.getJSONArray("subscriptions")
            val primaryUrl = if (root.has("primaryUrl") && !root.isNull("primaryUrl")) root.optString("primaryUrl") else null

            val byUrl = _items.value.associateBy { it.url }.toMutableMap()
            val orderedUrls = mutableListOf<String>()
            var added = 0
            var updated = 0

            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                val url = obj.optString("url", "").trim()
                if (url.isEmpty()) continue
                orderedUrls.add(url)
                val name = obj.optString("name", "未命名机场").trim().ifEmpty { "未命名机场" }
                val ua = obj.optString("userAgent", "clash.meta").trim().ifEmpty { "clash.meta" }
                val web = if (obj.has("websiteURL") && !obj.isNull("websiteURL")) obj.optString("websiteURL").trim().takeIf { it.isNotEmpty() } else null
                val resetDay = if (obj.has("resetDay") && !obj.isNull("resetDay")) obj.optInt("resetDay").takeIf { it in 1..31 } else null

                val existing = byUrl[url]
                if (existing != null) {
                    var changed = false
                    var next = existing
                    if (existing.name != name) { next = next.copy(name = name); changed = true }
                    if (existing.userAgent != ua) { next = next.copy(userAgent = ua); changed = true }
                    if (web != null && existing.websiteUrl != web) { next = next.copy(websiteUrl = web); changed = true }
                    if (resetDay != null && existing.resetDay != resetDay) { next = next.copy(resetDay = resetDay); changed = true }
                    byUrl[url] = next
                    if (changed) updated++
                } else {
                    byUrl[url] = SubscriptionItem(
                        name = name,
                        url = url,
                        userAgent = ua,
                        websiteUrl = web,
                        resetDay = resetDay
                    )
                    added++
                }
            }

            val currentList = _items.value
            val nextList = if (replaceOrder) {
                val seen = mutableSetOf<String>()
                val merged = mutableListOf<SubscriptionItem>()
                orderedUrls.forEach { u ->
                    if (seen.add(u)) byUrl[u]?.let { merged.add(it) }
                }
                currentList.forEach { item ->
                    if (seen.add(item.url)) byUrl[item.url]?.let { merged.add(it) }
                }
                merged
            } else {
                val existingSet = currentList.map { it.url }.toSet()
                val merged = currentList.mapNotNull { byUrl[it.url] }.toMutableList()
                orderedUrls.forEach { u ->
                    if (!existingSet.contains(u)) byUrl[u]?.let { merged.add(it) }
                }
                merged
            }

            _items.value = nextList

            // 同步 API key（远端为空时不覆盖本地已有 key）
            val remoteWokey = if (root.has("wokeyApiKey") && !root.isNull("wokeyApiKey")) {
                root.optString("wokeyApiKey").trim()
            } else ""
            val remoteDeepseek = if (root.has("deepseekApiKey") && !root.isNull("deepseekApiKey")) {
                root.optString("deepseekApiKey").trim()
            } else ""
            var apiKeysChanged = false
            if (remoteWokey.isNotEmpty() || remoteDeepseek.isNotEmpty()) {
                val (nextApiState, changed) = _apiState.value.withUpdatedApiKeys(
                    wokeyKey = remoteWokey.ifEmpty { _apiState.value.wokeyApiKey },
                    deepseekKey = remoteDeepseek.ifEmpty { _apiState.value.deepseekApiKey }
                )
                if (changed) {
                    _apiState.value = nextApiState
                    saveApiState()
                    apiKeysChanged = true
                    updated++
                }
            }

            if (primaryUrl != null) {
                val matched = nextList.firstOrNull { it.url == primaryUrl }
                if (matched != null) {
                    _primaryId.value = matched.id
                    prefs.edit().putString(KEY_PRIMARY_ID, matched.id).apply()
                }
            } else if (_primaryId.value == null) {
                _primaryId.value = nextList.firstOrNull()?.id
                prefs.edit().putString(KEY_PRIMARY_ID, _primaryId.value).apply()
            }

            if (added > 0 || updated > 0 || replaceOrder) {
                save()
                if (added > 0 || apiKeysChanged) refreshAll()
            }
            Result.success(added to updated)
        } catch (e: Exception) {
            Result.failure(IllegalArgumentException("JSON 格式不正确，无法导入"))
        }
    }

    // MARK: - WebDAV 同步操作

    fun testWebDAV(onDone: (String) -> Unit = {}) {
        val cfg = _webDAVConfig.value
        scope.launch {
            _isSyncingWebDAV.value = true
            _webDAVStatus.value = "正在测试连接…"
            val res = WebDAVClient.testConnection(cfg)
            val msg = res.fold(
                onSuccess = { "连接成功" },
                onFailure = { it.message ?: "连接失败" }
            )
            _webDAVStatus.value = msg
            _isSyncingWebDAV.value = false
            onDone(msg)
        }
    }

    fun syncPushWebDAV(silent: Boolean = false, onDone: (String) -> Unit = {}) {
        val cfg = _webDAVConfig.value
        if (!cfg.isConfigured) {
            if (!silent) {
                _webDAVStatus.value = "请先开启并填写 WebDAV 地址"
                onDone("请先开启并填写 WebDAV 地址")
            }
            return
        }
        scope.launch {
            _isSyncingWebDAV.value = true
            if (!silent) _webDAVStatus.value = "正在上传配置…"
            val res = WebDAVClient.uploadJson(exportJson(), cfg)
            val msg = res.fold(
                onSuccess = { "已上传配置到 WebDAV" },
                onFailure = { it.message ?: "上传失败" }
            )
            _webDAVStatus.value = msg
            _isSyncingWebDAV.value = false
            if (!silent) onDone(msg)
        }
    }

    fun syncPullWebDAV(onDone: (String) -> Unit = {}) {
        val cfg = _webDAVConfig.value
        if (!cfg.isConfigured) {
            _webDAVStatus.value = "请先开启并填写 WebDAV 地址"
            onDone("请先开启并填写 WebDAV 地址")
            return
        }
        scope.launch {
            _isSyncingWebDAV.value = true
            _webDAVStatus.value = "正在从 WebDAV 拉取…"
            val res = WebDAVClient.downloadJson(cfg)
            val msg = res.fold(
                onSuccess = { jsonText ->
                    if (jsonText == null) {
                        "远端尚无配置文件，可先点击上传"
                    } else {
                        importJson(jsonText, replaceOrder = true).fold(
                            onSuccess = { (added, updated) -> "已拉取同步（新增 $added / 更新 $updated）" },
                            onFailure = { it.message ?: "解析远端配置失败" }
                        )
                    }
                },
                onFailure = { it.message ?: "拉取失败" }
            )
            _webDAVStatus.value = msg
            _isSyncingWebDAV.value = false
            onDone(msg)
        }
    }

    private fun triggerAutoWebDAVPush() {
        val cfg = _webDAVConfig.value
        if (cfg.isConfigured && cfg.autoSync) {
            syncPushWebDAV(silent = true)
        }
    }

    private fun save() {
        val arr = JSONArray()
        _items.value.forEach { item ->
            arr.put(JSONObject().apply {
                put("id", item.id)
                put("name", item.name)
                put("url", item.url)
                put("userAgent", item.userAgent)
                item.websiteUrl?.let { put("websiteUrl", it) }
                item.resetDay?.let { put("resetDay", it) }
                item.uploadBytes?.let { put("uploadBytes", it) }
                item.downloadBytes?.let { put("downloadBytes", it) }
                item.totalBytes?.let { put("totalBytes", it) }
                item.expireTimestamp?.let { put("expireTimestamp", it) }
                item.lastUpdatedMillis?.let { put("lastUpdatedMillis", it) }
                item.lastError?.let { put("lastError", it) }
                item.usageDateKey?.let { put("usageDateKey", it) }
                item.todayStartUsedBytes?.let { put("todayStartUsedBytes", it) }
                item.yesterdayUsedBytes?.let { put("yesterdayUsedBytes", it) }
                item.lastKnownUsedBytes?.let { put("lastKnownUsedBytes", it) }
                if (item.dailyUsageHistory.isNotEmpty()) {
                    val histObj = JSONObject()
                    item.dailyUsageHistory.forEach { (k, v) -> histObj.put(k, v) }
                    put("dailyUsageHistory", histObj)
                }
            })
        }
        prefs.edit().putString(KEY_SUBSCRIPTIONS, arr.toString()).apply()
        SubPulseWidgetProvider.requestUpdate(appContext)
    }

    private fun load() {
        loadApiState()
        _themePreset.value = ThemePreset.fromKey(prefs.getString(KEY_THEME_PRESET, null))
        _widgetOpacity.value = prefs.getInt(KEY_WIDGET_OPACITY, 22).coerceIn(0, 100)
        _widgetDarkStyle.value = prefs.getBoolean(KEY_WIDGET_DARK_STYLE, true)

        prefs.getString(KEY_WEBDAV_CONFIG, null)?.let { davRaw ->
            runCatching {
                val obj = JSONObject(davRaw)
                _webDAVConfig.value = WebDAVConfig(
                    enabled = obj.optBoolean("enabled", false),
                    serverUrl = obj.optString("serverUrl", ""),
                    username = obj.optString("username", ""),
                    password = obj.optString("password", ""),
                    remotePath = obj.optString("remotePath", "SubPulse/sync.json"),
                    encryptionPassphrase = obj.optString("encryptionPassphrase", ""),
                    autoSync = obj.optBoolean("autoSync", true)
                )
            }
        }

        val raw = prefs.getString(KEY_SUBSCRIPTIONS, null)
        if (raw.isNullOrBlank()) {
            _items.value = emptyList()
            _primaryId.value = null
            return
        }
        try {
            val arr = JSONArray(raw)
            val list = mutableListOf<SubscriptionItem>()
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val usageDateKey = if (o.has("usageDateKey")) o.optString("usageDateKey") else null
                val todayStart = if (o.has("todayStartUsedBytes")) o.getLong("todayStartUsedBytes") else null
                val yesterday = if (o.has("yesterdayUsedBytes")) o.getLong("yesterdayUsedBytes") else null
                val lastKnown = if (o.has("lastKnownUsedBytes")) o.getLong("lastKnownUsedBytes") else null

                val history = mutableMapOf<String, Long>()
                if (o.has("dailyUsageHistory")) {
                    val hObj = o.getJSONObject("dailyUsageHistory")
                    val keys = hObj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        history[k] = hObj.optLong(k, 0L)
                    }
                } else if (usageDateKey != null) {
                    // 从 v1.3 标量字段平滑迁移
                    if (todayStart != null && lastKnown != null) {
                        history[usageDateKey] = maxOf(0L, lastKnown - todayStart)
                    }
                    if (yesterday != null) {
                        DailyUsageHelper.previousDayKey(usageDateKey)?.let { prev ->
                            history[prev] = maxOf(0L, yesterday)
                        }
                    }
                }

                list.add(
                    SubscriptionItem(
                        id = o.optString("id"),
                        name = o.optString("name"),
                        url = o.optString("url"),
                        userAgent = o.optString("userAgent", "clash.meta"),
                        websiteUrl = if (o.has("websiteUrl") && !o.isNull("websiteUrl")) o.optString("websiteUrl") else null,
                        resetDay = if (o.has("resetDay") && !o.isNull("resetDay")) o.optInt("resetDay") else null,
                        uploadBytes = if (o.has("uploadBytes")) o.getLong("uploadBytes") else null,
                        downloadBytes = if (o.has("downloadBytes")) o.getLong("downloadBytes") else null,
                        totalBytes = if (o.has("totalBytes")) o.getLong("totalBytes") else null,
                        expireTimestamp = if (o.has("expireTimestamp")) o.getLong("expireTimestamp") else null,
                        lastUpdatedMillis = if (o.has("lastUpdatedMillis")) o.getLong("lastUpdatedMillis") else null,
                        lastError = if (o.has("lastError")) o.optString("lastError") else null,
                        usageDateKey = usageDateKey,
                        todayStartUsedBytes = todayStart,
                        yesterdayUsedBytes = yesterday,
                        lastKnownUsedBytes = lastKnown,
                        dailyUsageHistory = history
                    )
                )
            }
            _items.value = list
            val savedPrimary = prefs.getString(KEY_PRIMARY_ID, null)
            _primaryId.value = if (savedPrimary != null && list.any { it.id == savedPrimary }) {
                savedPrimary
            } else {
                list.firstOrNull()?.id
            }
        } catch (_: Exception) {
            _items.value = emptyList()
        }
    }

    companion object {
        const val KEY_SUBSCRIPTIONS = "subscriptions_json"
        const val KEY_PRIMARY_ID = "primary_subscription_id"
        const val KEY_THEME_PRESET = "theme_preset"
        const val KEY_WIDGET_OPACITY = "widget_opacity"
        const val KEY_WIDGET_DARK_STYLE = "widget_dark_style"
        const val KEY_WEBDAV_CONFIG = "webdav_config_json"
        const val KEY_API_STATE = "api_usage_state_json"

        @Volatile
        private var INSTANCE: SubscriptionRepository? = null

        fun getInstance(context: Context): SubscriptionRepository {
            return INSTANCE ?: synchronized(this) {
                INSTANCE ?: SubscriptionRepository(context).also { INSTANCE = it }
            }
        }
    }
}
