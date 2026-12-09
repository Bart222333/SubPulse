package com.subpulse.android

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

enum class ThemePreset(
    val key: String,
    val label: String,
    val argb: Long
) {
    FOREST_GREEN("forest_green", "森林绿", 0xFF4E9A7E),
    OCEAN_BLUE("ocean_blue", "静谧蓝", 0xFF3D7A9E),
    WARM_TERRACOTTA("warm_terracotta", "暖陶橙", 0xFFC87A4B),
    DUSK_PURPLE("dusk_purple", "暮山紫", 0xFF7B689E),
    SLATE_GRAY("slate_gray", "石墨灰", 0xFF5A6570);

    val color: Color get() = Color(argb)
    val colorInt: Int get() = argb.toInt()

    companion object {
        fun fromKey(key: String?): ThemePreset {
            return entries.firstOrNull { it.key == key } ?: FOREST_GREEN
        }
    }
}

object AppColors {
    val ForestGreen = Color(0xFF4E9A7E)
    val WarningAmber = Color(0xFFD9932A)
    val CriticalRed = Color(0xFFD64F4F)
    val MutedGray = Color(0xFF8E8E93)

    fun statusColor(level: TrafficStatusLevel, primary: Color = ForestGreen): Color = when (level) {
        TrafficStatusLevel.NORMAL -> primary
        TrafficStatusLevel.WARNING -> WarningAmber
        TrafficStatusLevel.CRITICAL -> CriticalRed
        TrafficStatusLevel.UNKNOWN -> MutedGray
    }
}

@Composable
fun SubPulseTheme(
    themePreset: ThemePreset = ThemePreset.FOREST_GREEN,
    content: @Composable () -> Unit
) {
    val primary = themePreset.color
    val colors = if (isSystemInDarkTheme()) {
        darkColorScheme(
            primary = primary,
            onPrimary = Color.White,
            background = Color(0xFF111312),
            surface = Color(0xFF1C1F1E),
            surfaceVariant = Color(0xFF262A28),
            onBackground = Color(0xFFF2F2F7),
            onSurface = Color(0xFFF2F2F7),
            onSurfaceVariant = Color(0xFFAEAEB2)
        )
    } else {
        lightColorScheme(
            primary = primary,
            onPrimary = Color.White,
            background = Color(0xFFF5F6F5),
            surface = Color.White,
            surfaceVariant = Color(0xFFECEFED),
            onBackground = Color(0xFF1C1C1E),
            onSurface = Color(0xFF1C1C1E),
            onSurfaceVariant = Color(0xFF636366)
        )
    }
    MaterialTheme(
        colorScheme = colors,
        content = content
    )
}
