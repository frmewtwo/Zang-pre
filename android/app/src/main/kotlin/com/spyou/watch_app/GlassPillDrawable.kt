package com.spyou.watch_app

import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Drawable

internal class GlassPillDrawable(
    private val circle: Boolean = false,
    private val drawBackdrop: ((Canvas, Path) -> Unit)? = null,
) : Drawable() {
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f
    }
    private val shape = RectF()
    private val rimBounds = RectF()
    private val clip = Path()
    private var radius = 0f

    override fun onBoundsChange(bounds: Rect) {
        shape.set(bounds)
        radius = minOf(shape.width(), shape.height()) / 2f
        rimBounds.set(shape)
        rimBounds.inset(0.5f, 0.5f)
        clip.rewind()
        if (circle) clip.addOval(shape, Path.Direction.CW)
        else clip.addRoundRect(shape, radius, radius, Path.Direction.CW)
        if (shape.isEmpty) return
        fill.shader = LinearGradient(
            0f, shape.top, 0f, shape.bottom,
            0xB818181C.toInt(), 0xD10D0D10.toInt(), Shader.TileMode.CLAMP,
        )
        rim.shader = LinearGradient(
            0f, shape.top, 0f, shape.bottom,
            intArrayOf(0x52FFFFFF, 0x1FFFFFFF, 0x2EFFFFFF),
            floatArrayOf(0f, 0.5f, 1f), Shader.TileMode.CLAMP,
        )
    }

    override fun draw(canvas: Canvas) {
        if (shape.isEmpty) return
        if (canvas.isHardwareAccelerated) drawBackdrop?.invoke(canvas, clip)
        canvas.drawPath(clip, fill)
        if (circle) canvas.drawOval(rimBounds, rim)
        else canvas.drawRoundRect(rimBounds, radius - 0.5f, radius - 0.5f, rim)
    }

    override fun setAlpha(alpha: Int) {
        fill.alpha = alpha
        rim.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(filter: ColorFilter?) {
        fill.colorFilter = filter
        rim.colorFilter = filter
        invalidateSelf()
    }

    @Deprecated("Deprecated in Drawable")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
