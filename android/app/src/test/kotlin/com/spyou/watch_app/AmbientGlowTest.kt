package com.spyou.watch_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AmbientGlowTest {
    @Test
    fun `white frame glows white with a darker lower half`() {
        val (top, bottom) = ambientGlowColors(IntArray(16) { 0xFFFFFFFF.toInt() })
        assertEquals(0xFFFFFFFF.toInt(), top)
        assertEquals(140, (bottom shr 16) and 0xFF)
    }

    @Test
    fun `black frame stays a near-black lift`() {
        val (top, bottom) = ambientGlowColors(IntArray(16) { 0xFF000000.toInt() })
        assertEquals(22, top and 0xFF)
        assertEquals(12, bottom and 0xFF)
    }

    @Test
    fun `average of black and white lands in the middle`() {
        val pixels = IntArray(8) { 0xFF000000.toInt() } + IntArray(8) { 0xFFFFFFFF.toInt() }
        val (top, _) = ambientGlowColors(pixels)
        assertEquals(149, top and 0xFF)
    }

    @Test
    fun `4 by 3 video in a 16 by 9 view crops the side bars`() {
        val (x, y, w, h) = videoSampleRect(32, 18, 4, 3)
        assertEquals(4, x)
        assertEquals(0, y)
        assertEquals(24, w)
        assertEquals(18, h)
    }

    @Test
    fun `wide video crops top and bottom bars`() {
        val (x, y, w, h) = videoSampleRect(32, 18, 21, 9)
        assertEquals(0, x)
        assertEquals(2, y)
        assertEquals(32, w)
        assertEquals(14, h)
    }

    @Test
    fun `landscape ambient runs only when all guardrails hold`() {
        assertTrue(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = true,
                watchPage = false,
                inPip = false,
                docked = false,
                resizeModeFit = true,
                resumed = true,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = false,
                isLandscape = true,
                watchPage = false,
                inPip = false,
                docked = false,
                resizeModeFit = true,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = false,
                watchPage = false,
                inPip = false,
                docked = false,
                resizeModeFit = true,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = true,
                watchPage = true,
                inPip = false,
                docked = false,
                resizeModeFit = true,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = true,
                watchPage = false,
                inPip = true,
                docked = false,
                resizeModeFit = true,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = true,
                watchPage = false,
                inPip = false,
                docked = true,
                resizeModeFit = true,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = true,
                watchPage = false,
                inPip = false,
                docked = false,
                resizeModeFit = false,
            ),
        )
        assertFalse(
            shouldRunLandscapeAmbient(
                ambientEnabled = true,
                isLandscape = true,
                watchPage = false,
                inPip = false,
                docked = false,
                resizeModeFit = true,
                resumed = false,
            ),
        )
    }

    @Test
    fun `edge sampling isolates left, right, top, and bottom zones independently`() {
        // 4x4 frame: left col pure red, right col pure blue, middle cols pure green.
        val pixels = IntArray(16)
        val red = 0xFFC83232.toInt()
        val blue = 0xFF3232C8.toInt()
        val green = 0xFF32C832.toInt()
        for (y in 0 until 4) {
            pixels[y * 4 + 0] = red
            pixels[y * 4 + 1] = green
            pixels[y * 4 + 2] = green
            pixels[y * 4 + 3] = blue
        }
        val edges = ambientEdgeGlowColors(pixels, 4, 4)
        // Left strip samples col 0 (red-dominant), right strip samples col 3 (blue-dominant).
        assertTrue(((edges.left shr 16) and 0xFF) > (edges.left and 0xFF))
        assertTrue((edges.right and 0xFF) > ((edges.right shr 16) and 0xFF))
        // Top and bottom strips span all 4 cols (green-dominant).
        assertTrue(((edges.top shr 8) and 0xFF) > ((edges.top shr 16) and 0xFF))
        assertEquals(edges.top, edges.bottom)
        assertTrue(ambientEdgeLuminance(edges) >= 28)

        val empty = ambientEdgeGlowColors(IntArray(0), 0, 0)
        assertEquals(0xFF000000.toInt(), empty.left)
        assertEquals(0xFF000000.toInt(), empty.right)
        assertEquals(0xFF000000.toInt(), empty.top)
        assertEquals(0xFF000000.toInt(), empty.bottom)
    }

    @Test
    fun `landscape sampling cadence, crop rect, and flicker smoothing behave as tuned`() {
        assertEquals(800L, landscapeAmbientIntervalMs(isLowRamDevice = false))
        assertEquals(2_000L, landscapeAmbientIntervalMs(isLowRamDevice = true))
        assertEquals(650L, LANDSCAPE_AMBIENT_FADE_MS)
        assertEquals(24, LANDSCAPE_SAMPLE_WIDTH)
        assertEquals(14, LANDSCAPE_SAMPLE_HEIGHT)

        // 24x14 frame with black pillarbox bars on cols 0..3 and 20..23;
        // cropRect excludes those bars so left/right pick up the inner picture.
        val pixels = IntArray(24 * 14) { 0xFF000000.toInt() }
        for (y in 0 until 14) {
            for (x in 4 until 20) {
                pixels[y * 24 + x] = if (x < 12) 0xFFD03030.toInt() else 0xFF3030D0.toInt()
            }
        }
        val cropped = ambientEdgeGlowColors(pixels, 24, 14, cropX = 4, cropY = 0, cropW = 16, cropH = 14)
        assertTrue(((cropped.left shr 16) and 0xFF) > (cropped.left and 0xFF))
        assertTrue((cropped.right and 0xFF) > ((cropped.right shr 16) and 0xFF))

        val prev = AmbientEdgeColors(
            left = 0xFF000000.toInt(),
            right = 0xFF000000.toInt(),
            top = 0xFF000000.toInt(),
            bottom = 0xFF000000.toInt(),
        )
        val target = AmbientEdgeColors(
            left = 0xFFFF0000.toInt(),
            right = 0xFF00FF00.toInt(),
            top = 0xFF0000FF.toInt(),
            bottom = 0xFFFFFFFF.toInt(),
        )
        val smoothed = smoothAmbientEdgeColors(prev, target, factor = 0.5f)
        assertEquals(128, (smoothed.left shr 16) and 0xFF)
        assertEquals(128, (smoothed.right shr 8) and 0xFF)
        assertEquals(128, smoothed.top and 0xFF)
    }
}
