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
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

class SubscriptionRepository(context: Context) {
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

    private val _refreshingIds = MutableStateFlow<Set<String>>(emptySet())
    val refreshingIds: StateFlow<Set<String>> = _refreshingIds.asStateFlow()

    private val _isRefreshingAll = MutableStateFlow(false)
    val isRefreshingAll: StateFlow<Boolean> = _isRefreshingAll.asStateFlow()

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

    fun addItem(name: String, url: String, userAgent: String) {
        val item = SubscriptionItem(
            name = name.trim(),
            url = url.trim(),
            userAgent = userAgent.trim().ifEmpty { "clash.meta" }
        )
        _items.value = _items.value + item
        if (_primaryId.value == null) {
            _primaryId.value = item.id
            prefs.edit().putString(KEY_PRIMARY_ID, item.id).apply()
        }
        save()
        refreshItem(item.id)
    }

    fun updateItem(id: String, name: String, url: String, userAgent: String) {
        _items.value = _items.value.map {
            if (it.id == id) {
                it.copy(
                    name = name.trim(),
                    url = url.trim(),
                    userAgent = userAgent.trim().ifEmpty { "clash.meta" }
                )
            } else it
        }
        save()
        refreshItem(id)
    }

    fun deleteItem(id: String) {
        _items.value = _items.value.filterNot { it.id == id }
        if (_primaryId.value == id) {
            val nextId = _items.value.firstOrNull()?.id
            _primaryId.value = nextId
            prefs.edit().putString(KEY_PRIMARY_ID, nextId).apply()
        }
        save()
    }

    fun refreshItem(id: String) {
        val target = _items.value.firstOrNull { it.id == id } ?: return
        scope.launch {
            _refreshingIds.value = _refreshingIds.value + id
            val result = SubscriptionFetcher.fetchTraffic(target.url, target.userAgent)
            val now = System.currentTimeMillis()
            _items.value = _items.value.map { item ->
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
            _refreshingIds.value = _refreshingIds.value - id
            save()
        }
    }

    fun refreshAll() {
        val currentIds = _items.value.map { it.id }
        if (currentIds.isEmpty()) return
        scope.launch {
            _isRefreshingAll.value = true
            refreshAllSuspend()
            _isRefreshingAll.value = false
        }
    }

    suspend fun refreshAllSuspend() = coroutineScope {
        val currentIds = _items.value.map { it.id }
        if (currentIds.isEmpty()) return@coroutineScope
        currentIds.map { id ->
            async(Dispatchers.IO) {
                val target = _items.value.firstOrNull { it.id == id } ?: return@async
                _refreshingIds.value = _refreshingIds.value + id
                val result = SubscriptionFetcher.fetchTraffic(target.url, target.userAgent)
                val now = System.currentTimeMillis()
                _items.value = _items.value.map { item ->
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
                _refreshingIds.value = _refreshingIds.value - id
            }
        }.awaitAll()
        save()
    }

    /** 导出与 macOS / iOS 端互通的 JSON */
    fun exportJson(): String {
        val arr = JSONArray()
        _items.value.forEach { item ->
            arr.put(JSONObject().apply {
                put("name", item.name)
                put("url", item.url)
                put("userAgent", item.userAgent)
            })
        }
        return JSONObject().apply {
            put("version", 1)
            put("subscriptions", arr)
        }.toString(2)
    }

    /** 导入与 macOS / iOS 端互通的 JSON，返回新增条数 */
    fun importJson(jsonText: String): Result<Int> {
        return try {
            val root = JSONObject(jsonText)
            val arr = root.getJSONArray("subscriptions")
            val existingUrls = _items.value.map { it.url }.toMutableSet()
            val toAdd = mutableListOf<SubscriptionItem>()
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                val url = obj.optString("url", "").trim()
                if (url.isEmpty() || existingUrls.contains(url)) continue
                val name = obj.optString("name", "未命名机场").trim().ifEmpty { "未命名机场" }
                val ua = obj.optString("userAgent", "clash.meta").trim().ifEmpty { "clash.meta" }
                toAdd.add(SubscriptionItem(name = name, url = url, userAgent = ua))
                existingUrls.add(url)
            }
            if (toAdd.isNotEmpty()) {
                _items.value = _items.value + toAdd
                if (_primaryId.value == null) {
                    _primaryId.value = _items.value.firstOrNull()?.id
                    prefs.edit().putString(KEY_PRIMARY_ID, _primaryId.value).apply()
                }
                save()
                refreshAll()
            }
            Result.success(toAdd.size)
        } catch (e: Exception) {
            Result.failure(IllegalArgumentException("JSON 格式不正确，无法导入"))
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
            })
        }
        prefs.edit().putString(KEY_SUBSCRIPTIONS, arr.toString()).apply()
        SubPulseWidgetProvider.requestUpdate(appContext)
    }

    private fun load() {
        _themePreset.value = ThemePreset.fromKey(prefs.getString(KEY_THEME_PRESET, null))
        _widgetOpacity.value = prefs.getInt(KEY_WIDGET_OPACITY, 22).coerceIn(0, 100)
        _widgetDarkStyle.value = prefs.getBoolean(KEY_WIDGET_DARK_STYLE, true)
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
                list.add(
                    SubscriptionItem(
                        id = o.optString("id"),
                        name = o.optString("name"),
                        url = o.optString("url"),
                        userAgent = o.optString("userAgent", "clash.meta"),
                        uploadBytes = if (o.has("uploadBytes")) o.getLong("uploadBytes") else null,
                        downloadBytes = if (o.has("downloadBytes")) o.getLong("downloadBytes") else null,
                        totalBytes = if (o.has("totalBytes")) o.getLong("totalBytes") else null,
                        expireTimestamp = if (o.has("expireTimestamp")) o.getLong("expireTimestamp") else null,
                        lastUpdatedMillis = if (o.has("lastUpdatedMillis")) o.getLong("lastUpdatedMillis") else null,
                        lastError = if (o.has("lastError")) o.optString("lastError") else null,
                        usageDateKey = if (o.has("usageDateKey")) o.optString("usageDateKey") else null,
                        todayStartUsedBytes = if (o.has("todayStartUsedBytes")) o.getLong("todayStartUsedBytes") else null,
                        yesterdayUsedBytes = if (o.has("yesterdayUsedBytes")) o.getLong("yesterdayUsedBytes") else null,
                        lastKnownUsedBytes = if (o.has("lastKnownUsedBytes")) o.getLong("lastKnownUsedBytes") else null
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
    }
}
