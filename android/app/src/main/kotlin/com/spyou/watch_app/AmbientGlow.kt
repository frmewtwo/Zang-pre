package com.spyou.watch_app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.drawable.Drawable
import kotlin.math.roundToInt

const val LANDSCAPE_AMBIENT_INTERVAL_MS = 800L
const val LANDSCAPE_AMBIENT_LOW_RAM_INTERVAL_MS = 2_000L
const val LANDSCAPE_AMBIENT_FADE_MS = 650L
const val LANDSCAPE_SAMPLE_WIDTH = 24
const val LANDSCAPE_SAMPLE_HEIGHT = 14

/** Four edge-matched mood colors for full-bleed landscape ambient mode. */
data class AmbientEdgeColors(
    val left: Int = Color.BLACK,
    val right: Int = Color.BLACK,
    val top: Int = Color.BLACK,
    val bottom: Int = Color.BLACK,
)

/** Sampling interval in landscape: 800ms on normal devices, 2000ms on low-RAM. */
fun landscapeAmbientIntervalMs(isLowRamDevice: Boolean): Long =
    if (isLowRamDevice) LANDSCAPE_AMBIENT_LOW_RAM_INTERVAL_MS else LANDSCAPE_AMBIENT_INTERVAL_MS

private fun boostMoodColor(avgR: Int, avgG: Int, avgB: Int): Int {
    val l = (avgR + avgG + avgB) / 3
    fun boost(v: Int) = (l + (v - l) * 1.5).roundToInt() + 22
    val tr = boost(avgR).coerceIn(0, 255)
    val tg = boost(avgG).coerceIn(0, 255)
    val tb = boost(avgB).coerceIn(0, 255)
    return (0xFF shl 24) or (tr shl 16) or (tg shl 8) or tb
}

private fun sampleRegionMoodColor(
    pixels: IntArray,
    stride: Int,
    xStart: Int,
    xEnd: Int,
    yStart: Int,
    yEnd: Int,
): Int {
    var r = 0L
    var g = 0L
    var b = 0L
    var n = 0L
    for (y in yStart until yEnd) {
        val rowOffset = y * stride
        for (x in xStart until xEnd) {
            val px = pixels[rowOffset + x]
            if (((px ushr 24) and 0xFF) < 128) continue
            r += (px shr 16) and 0xFF
            g += (px shr 8) and 0xFF
            b += px and 0xFF
            n++
        }
    }
    if (n == 0L) return Color.BLACK
    return boostMoodColor((r / n).toInt(), (g / n).toInt(), (b / n).toInt())
}

/**
 * The frame's average color, pushed warm and lifted — same formula as the
 * Flutter player's ambientGlowColor (watch_page_info.dart): this is a mood
 * glow, not a blurred photo of the frame. [top] is the boosted color;
 * [bottom] is its darker twin (0.55x) — same pairing mpv's radial glow uses.
 */
fun ambientGlowColor(bmp: Bitmap): Pair<Int, Int> {
    if (bmp.width <= 0 || bmp.height <= 0) return Color.BLACK to Color.BLACK
    val pixels = IntArray(bmp.width * bmp.height)
    bmp.getPixels(pixels, 0, bmp.width, 0, 0, bmp.width, bmp.height)
    return ambientGlowColors(pixels)
}

/** Pure part of [ambientGlowColor], unit-testable without a Bitmap. */
fun ambientGlowColors(pixels: IntArray): Pair<Int, Int> {
    var r = 0L
    var g = 0L
    var b = 0L
    var n = 0L
    for (px in pixels) {
        if (((px ushr 24) and 0xFF) < 128) continue
        r += (px shr 16) and 0xFF
        g += (px shr 8) and 0xFF
        b += px and 0xFF
        n++
    }
    if (n == 0L) return 0xFF000000.toInt() to 0xFF000000.toInt()
    val top = boostMoodColor((r / n).toInt(), (g / n).toInt(), (b / n).toInt())
    val tr = (top shr 16) and 0xFF
    val tg = (top shr 8) and 0xFF
    val tb = top and 0xFF
    fun rgb(r0: Int, g0: Int, b0: Int) = (0xFF shl 24) or (r0 shl 16) or (g0 shl 8) or b0
    return top to rgb(
        (tr * 0.55).roundToInt(),
        (tg * 0.55).roundToInt(),
        (tb * 0.55).roundToInt(),
    )
}

/**
 * Samples the left, right, top, and bottom border strips from a single tiny
 * bitmap (optionally reusing [pixelBuffer] and reading only [cropRect]) so
 * landscape pillarbox and letterbox bars match the adjacent scene with zero
 * per-tick allocations.
 */
fun ambientEdgeGlowColor(
    bmp: Bitmap,
    pixelBuffer: IntArray? = null,
    cropRect: IntArray? = null,
): AmbientEdgeColors {
    if (bmp.width <= 0 || bmp.height <= 0) return AmbientEdgeColors()
    val needed = bmp.width * bmp.height
    val pixels = if (pixelBuffer != null && pixelBuffer.size >= needed) {
        pixelBuffer
    } else {
        IntArray(needed)
    }
    bmp.getPixels(pixels, 0, bmp.width, 0, 0, bmp.width, bmp.height)
    val cx = cropRect?.getOrNull(0) ?: 0
    val cy = cropRect?.getOrNull(1) ?: 0
    val cw = cropRect?.getOrNull(2) ?: bmp.width
    val ch = cropRect?.getOrNull(3) ?: bmp.height
    return ambientEdgeGlowColors(pixels, bmp.width, bmp.height, cx, cy, cw, ch)
}

/** Pure part of [ambientEdgeGlowColor], unit-testable without a Bitmap. */
fun ambientEdgeGlowColors(
    pixels: IntArray,
    width: Int,
    height: Int,
    cropX: Int = 0,
    cropY: Int = 0,
    cropW: Int = width,
    cropH: Int = height,
): AmbientEdgeColors {
    if (width <= 0 || height <= 0 || pixels.size < width * height) {
        return AmbientEdgeColors()
    }
    val x0 = cropX.coerceIn(0, width - 1)
    val y0 = cropY.coerceIn(0, height - 1)
    val x1 = (cropX + cropW).coerceIn(x0 + 1, width)
    val y1 = (cropY + cropH).coerceIn(y0 + 1, height)
    val rw = x1 - x0
    val rh = y1 - y0
    val stripW = (rw * 0.28).roundToInt().coerceIn(1, rw)
    val stripH = (rh * 0.28).roundToInt().coerceIn(1, rh)
    return AmbientEdgeColors(
        left = sampleRegionMoodColor(pixels, width, x0, x0 + stripW, y0, y1),
        right = sampleRegionMoodColor(pixels, width, x1 - stripW, x1, y0, y1),
        top = sampleRegionMoodColor(pixels, width, x0, x1, y0, y0 + stripH),
        bottom = sampleRegionMoodColor(pixels, width, x0, x1, y1 - stripH, y1),
    )
}

/** Gently smooths rapid micro-flicker across edge color updates. */
fun smoothAmbientEdgeColors(
    previous: AmbientEdgeColors,
    target: AmbientEdgeColors,
    factor: Float = 0.72f,
): AmbientEdgeColors {
    val t = factor.coerceIn(0f, 1f)
    fun lerpChannel(from: Int, to: Int): Int {
        val r0 = (from shr 16) and 0xFF
        val g0 = (from shr 8) and 0xFF
        val b0 = from and 0xFF
        val r1 = (to shr 16) and 0xFF
        val g1 = (to shr 8) and 0xFF
        val b1 = to and 0xFF
        val r = (r0 + (r1 - r0) * t).roundToInt().coerceIn(0, 255)
        val g = (g0 + (g1 - g0) * t).roundToInt().coerceIn(0, 255)
        val b = (b0 + (b1 - b0) * t).roundToInt().coerceIn(0, 255)
        return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
    }
    return AmbientEdgeColors(
        left = lerpChannel(previous.left, target.left),
        right = lerpChannel(previous.right, target.right),
        top = lerpChannel(previous.top, target.top),
        bottom = lerpChannel(previous.bottom, target.bottom),
    )
}

/** Average RGB channel luminance (0..255) across all four sampled edges. */
fun ambientEdgeLuminance(colors: AmbientEdgeColors): Int {
    fun lum(c: Int) = (((c shr 16) and 0xFF) + ((c shr 8) and 0xFF) + (c and 0xFF)) / 3
    return (lum(colors.left) + lum(colors.right) + lum(colors.top) + lum(colors.bottom)) / 4
}

/** Centered crop of a full-view sample that excludes letterbox/pillarbox
 * bars, so the glow averages the picture and not the black around it. */
fun videoSampleRect(viewW: Int, viewH: Int, videoW: Int, videoH: Int): IntArray {
    if (viewW <= 0 || viewH <= 0 || videoW <= 0 || videoH <= 0) {
        return intArrayOf(0, 0, viewW, viewH)
    }
    val scale = minOf(viewW.toDouble() / videoW, viewH.toDouble() / videoH)
    val w = (videoW * scale).roundToInt().coerceIn(1, viewW)
    val h = (videoH * scale).roundToInt().coerceIn(1, viewH)
    return intArrayOf((viewW - w) / 2, (viewH - h) / 2, w, h)
}

/** [color] with its own RGB kept, alpha replaced by [alpha] (0-255). */
fun withAlpha(color: Int, alpha: Int): Int =
    Color.argb(alpha, Color.red(color), Color.green(color), Color.blue(color))

/** Pure guard controlling whether landscape fullscreen ambient glow is active. */
fun shouldRunLandscapeAmbient(
    ambientEnabled: Boolean,
    isLandscape: Boolean,
    watchPage: Boolean,
    inPip: Boolean,
    docked: Boolean,
    resizeModeFit: Boolean,
    resumed: Boolean = true,
): Boolean =
    ambientEnabled &&
        isLandscape &&
        !watchPage &&
        !inPip &&
        !docked &&
        resizeModeFit &&
        resumed

/**
 * Soft wave-like multi-zone ambient glow for landscape fullscreen.
 * Anchors overlapping elliptical radial glows along the left, right, top, and
 * bottom video edges peaking at ~48% alpha near the video border and
 * feathering organically into `#040406` toward the outer bezel and corners,
 * with zero uniform linear slab and zero GPU blur passes.
 */
class LandscapeAmbientDrawable : Drawable() {
    private val bgPaint = Paint().apply { color = Color.rgb(4, 4, 6) }
    private val leftPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
    private val rightPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
    private val topPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
    private val bottomPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)

    private val shaderMatrix = Matrix()
    private var leftShader: RadialGradient? = null
    private var rightShader: RadialGradient? = null
    private var topShader: RadialGradient? = null
    private var bottomShader: RadialGradient? = null

    var currentColors: AmbientEdgeColors = AmbientEdgeColors()
        private set

    val currentTopColor: Int
        get() = currentColors.top

    val currentBottomColor: Int
        get() = currentColors.bottom

    fun setEdgeColors(colors: AmbientEdgeColors) {
        currentColors = colors
        updateShaders()
        invalidateSelf()
    }

    fun setColors(top: Int, bottom: Int) {
        setEdgeColors(AmbientEdgeColors(left = top, right = top, top = top, bottom = bottom))
    }

    private fun edgeGradient(color: Int): RadialGradient = RadialGradient(
        0f,
        0f,
        1f,
        intArrayOf(
            withAlpha(color, 124),
            withAlpha(color, 108),
            withAlpha(color, 38),
            withAlpha(color, 0),
        ),
        floatArrayOf(0f, 0.32f, 0.68f, 1f),
        Shader.TileMode.CLAMP,
    )

    private fun updateShaders() {
        leftShader = edgeGradient(currentColors.left).also { leftPaint.shader = it }
        rightShader = edgeGradient(currentColors.right).also { rightPaint.shader = it }
        topShader = edgeGradient(currentColors.top).also { topPaint.shader = it }
        bottomShader = edgeGradient(currentColors.bottom).also { bottomPaint.shader = it }
        updateGeometry()
    }

    private fun placeRadial(
        target: RadialGradient?,
        cxFraction: Float,
        cyFraction: Float,
        rxFraction: Float,
        ryFraction: Float,
    ) {
        val g = target ?: return
        val w = bounds.width().toFloat()
        val h = bounds.height().toFloat()
        if (w <= 0f || h <= 0f) return
        shaderMatrix.reset()
        shaderMatrix.setScale(w * rxFraction, h * ryFraction)
        shaderMatrix.postTranslate(bounds.left + w * cxFraction, bounds.top + h * cyFraction)
        g.setLocalMatrix(shaderMatrix)
    }

    private fun updateGeometry() {
        if (bounds.width() <= 0 || bounds.height() <= 0) return
        placeRadial(leftShader, 0.155f, 0.50f, 0.205f, 0.64f)
        placeRadial(rightShader, 0.845f, 0.50f, 0.205f, 0.64f)
        placeRadial(topShader, 0.50f, 0.155f, 0.64f, 0.205f)
        placeRadial(bottomShader, 0.50f, 0.845f, 0.64f, 0.205f)
    }

    override fun onBoundsChange(bounds: Rect) {
        super.onBoundsChange(bounds)
        updateGeometry()
        invalidateSelf()
    }

    override fun draw(canvas: Canvas) {
        if (bounds.isEmpty) return
        if (leftShader == null) updateShaders()
        canvas.drawRect(bounds, bgPaint)
        canvas.drawRect(bounds, leftPaint)
        canvas.drawRect(bounds, rightPaint)
        canvas.drawRect(bounds, topPaint)
        canvas.drawRect(bounds, bottomPaint)
    }

    override fun setAlpha(alpha: Int) {
        leftPaint.alpha = alpha
        rightPaint.alpha = alpha
        topPaint.alpha = alpha
        bottomPaint.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        leftPaint.colorFilter = colorFilter
        rightPaint.colorFilter = colorFilter
        topPaint.colorFilter = colorFilter
        bottomPaint.colorFilter = colorFilter
        invalidateSelf()
    }

    @Deprecated("Deprecated in Java")
    override fun getOpacity(): Int = PixelFormat.OPAQUE
}
