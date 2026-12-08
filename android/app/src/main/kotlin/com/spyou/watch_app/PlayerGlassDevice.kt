package com.spyou.watch_app

import android.app.ActivityManager
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build

internal enum class PlayerGlassStyle {
    OFF, LITE, LIVE_BLUR
}

internal data class PlayerGlassDevice(
    val api: Int,
    val isLowRam: Boolean,
    val totalRamBytes: Long,
    val isTv: Boolean,
) {
    fun resolve(requested: String?): PlayerGlassStyle = when (requested) {
        "lite" -> PlayerGlassStyle.LITE
        "auto", "liveBlur" -> if (
            api >= 31 && !isLowRam && totalRamBytes >= 6L * 1024 * 1024 * 1024 && !isTv
        ) PlayerGlassStyle.LIVE_BLUR else PlayerGlassStyle.LITE
        else -> PlayerGlassStyle.OFF
    }

    fun asMap(): Map<String, Any> = mapOf(
        "api" to api,
        "isLowRam" to isLowRam,
        "totalRamBytes" to totalRamBytes,
        "isTv" to isTv,
    )

    companion object {
        fun read(context: Context): PlayerGlassDevice {
            val activity = context.getSystemService(ActivityManager::class.java)
            val memory = ActivityManager.MemoryInfo()
            activity?.getMemoryInfo(memory)
            val tv = context.getSystemService(UiModeManager::class.java)
                ?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                context.packageManager.hasSystemFeature("android.software.leanback_only")
            return PlayerGlassDevice(Build.VERSION.SDK_INT, activity?.isLowRamDevice != false, memory.totalMem, tv)
        }
    }
}
