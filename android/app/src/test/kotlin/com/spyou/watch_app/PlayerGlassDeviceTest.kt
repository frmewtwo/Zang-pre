package com.spyou.watch_app

import org.junit.Assert.assertEquals
import org.junit.Test

class PlayerGlassDeviceTest {
    @Test
    fun onlyCapablePhoneDevicesUseLiveBlur() {
        val capable = PlayerGlassDevice(31, false, 6L * 1024 * 1024 * 1024, false)
        for (mode in listOf("auto", "liveBlur")) {
            assertEquals(PlayerGlassStyle.LIVE_BLUR, capable.resolve(mode))
            assertEquals(PlayerGlassStyle.LITE, capable.copy(api = 30).resolve(mode))
            assertEquals(PlayerGlassStyle.LITE, capable.copy(isLowRam = true).resolve(mode))
            assertEquals(PlayerGlassStyle.LITE, capable.copy(totalRamBytes = capable.totalRamBytes - 1).resolve(mode))
            assertEquals(PlayerGlassStyle.LITE, capable.copy(isTv = true).resolve(mode))
        }
        assertEquals(PlayerGlassStyle.OFF, capable.resolve(null))
        assertEquals(PlayerGlassStyle.OFF, capable.resolve("off"))
        assertEquals(PlayerGlassStyle.LITE, capable.resolve("lite"))
    }
}
