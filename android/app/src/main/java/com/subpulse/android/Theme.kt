package com.subpulse.android

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

object AppColors {
    // 森林绿主色 #4e9a7e
    val ForestGreen = Color(0xFF4E9A7E)
    val WarningAmber = Color(0xFFD9932A)
    val CriticalRed = Color(0xFFD64F4F)
    val MutedGray = Color(0xFF8E8E93)

    fun statusColor(level: TrafficStatusLevel): Color = when (level) {
        TrafficStatusLevel.NORMAL -> ForestGreen
        TrafficStatusLevel.WARNING -> WarningAmber
        TrafficStatusLevel.CRITICAL -> CriticalRed
        TrafficStatusLevel.UNKNOWN -> MutedGray
    }
}

private val LightColors = lightColorScheme(
    primary = AppColors.ForestGreen,
    onPrimary = Color.White,
    background = Color(0xFFF5F6F5),
    surface = Color.White,
    surfaceVariant = Color(0xFFECEFED),
    onBackground = Color(0xFF1C1C1E),
    onSurface = Color(0xFF1C1C1E),
    onSurfaceVariant = Color(0xFF636366)
)

private val DarkColors = darkColorScheme(
    primary = AppColors.ForestGreen,
    onPrimary = Color.White,
    background = Color(0xFF111312),
    surface = Color(0xFF1C1F1E),
    surfaceVariant = Color(0xFF262A28),
    onBackground = Color(0xFFF2F2F7),
    onSurface = Color(0xFFF2F2F7),
    onSurfaceVariant = Color(0xFFAEAEB2)
)

@Composable
fun SubPulseTheme(content: @Composable () -> Unit) {
    val colors = if (isSystemInDarkTheme()) DarkColors else LightColors
    MaterialTheme(
        colorScheme = colors,
        content = content
    )
}
