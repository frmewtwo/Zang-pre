package com.spyou.watch_app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.drawable.Drawable
import kotlin.math.roundToInt

/** Four edge-matched mood colors for full-bleed landscape ambient mode. */
data class AmbientEdgeColors(
    val left: Int = Color.BLACK,
    val right: Int = Color.BLACK,
    val top: Int = Color.BLACK,
    val bottom: Int = Color.BLACK,
)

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
    width: Int,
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
        val rowOffset = y * width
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
 * frame so landscape pillarbox and letterbox bars match the adjacent scene.
 */
fun ambientEdgeGlowColor(bmp: Bitmap): AmbientEdgeColors {
    if (bmp.width <= 0 || bmp.height <= 0) return AmbientEdgeColors()
    val pixels = IntArray(bmp.width * bmp.height)
    bmp.getPixels(pixels, 0, bmp.width, 0, 0, bmp.width, bmp.height)
    return ambientEdgeGlowColors(pixels, bmp.width, bmp.height)
}

/** Pure part of [ambientEdgeGlowColor], unit-testable without a Bitmap. */
fun ambientEdgeGlowColors(pixels: IntArray, width: Int, height: Int): AmbientEdgeColors {
    if (width <= 0 || height <= 0 || pixels.size < width * height) {
        return AmbientEdgeColors()
    }
    val stripW = (width * 0.28).roundToInt().coerceIn(1, width)
    val stripH = (height * 0.28).roundToInt().coerceIn(1, height)
    return AmbientEdgeColors(
        left = sampleRegionMoodColor(pixels, width, 0, stripW, 0, height),
        right = sampleRegionMoodColor(pixels, width, width - stripW, width, 0, height),
        top = sampleRegionMoodColor(pixels, width, 0, width, 0, stripH),
        bottom = sampleRegionMoodColor(pixels, width, 0, width, height - stripH, height),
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
 * Full-bleed Instagram-style multi-zone ambient glow for landscape fullscreen.
 * Anchors four wide elliptical radial glows along the left, right, top, and
 * bottom video edges over a subtle horizontal wash and `#08080A` base,
 * filling 100% of pillarbox/letterbox bars with zero GPU blur passes.
 */
class LandscapeAmbientDrawable : Drawable() {
    private val bgPaint = Paint().apply { color = Color.rgb(8, 8, 10) }
    private val basePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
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
            withAlpha(color, 160),
            withAlpha(color, 140),
            withAlpha(color, 26),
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
        basePaint.shader = LinearGradient(
            bounds.left.toFloat(),
            bounds.centerY().toFloat(),
            bounds.right.toFloat(),
            bounds.centerY().toFloat(),
            withAlpha(currentColors.left, 38),
            withAlpha(currentColors.right, 38),
            Shader.TileMode.CLAMP,
        )
        placeRadial(leftShader, 0.18f, 0.50f, 0.27f, 0.92f)
        placeRadial(rightShader, 0.82f, 0.50f, 0.27f, 0.92f)
        placeRadial(topShader, 0.50f, 0.18f, 0.92f, 0.27f)
        placeRadial(bottomShader, 0.50f, 0.82f, 0.92f, 0.27f)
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
        canvas.drawRect(bounds, basePaint)
        canvas.drawRect(bounds, leftPaint)
        canvas.drawRect(bounds, rightPaint)
        canvas.drawRect(bounds, topPaint)
        canvas.drawRect(bounds, bottomPaint)
    }

    override fun setAlpha(alpha: Int) {
        basePaint.alpha = alpha
        leftPaint.alpha = alpha
        rightPaint.alpha = alpha
        topPaint.alpha = alpha
        bottomPaint.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        basePaint.colorFilter = colorFilter
        leftPaint.colorFilter = colorFilter
        rightPaint.colorFilter = colorFilter
        topPaint.colorFilter = colorFilter
        bottomPaint.colorFilter = colorFilter
        invalidateSelf()
    }

    @Deprecated("Deprecated in Java")
    override fun getOpacity(): Int = PixelFormat.OPAQUE
}
