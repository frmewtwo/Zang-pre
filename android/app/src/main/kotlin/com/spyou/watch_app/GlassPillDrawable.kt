package com.spyou.watch_app

import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Drawable

internal class GlassPillDrawable : Drawable() {
    private val shape = RectF()
    private val bevel = RectF()
    private val tint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val sheen = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f
    }
    private var liteTint: Shader? = null
    private var liveTint: Shader? = null
    var live = false
        set(value) {
            if (field == value) return
            field = value
            tint.shader = if (value) liveTint else liteTint
            invalidateSelf()
        }

    override fun onBoundsChange(bounds: Rect) {
        shape.set(bounds)
        bevel.set(shape)
        bevel.inset(.5f, .5f)
        if (shape.isEmpty || bevel.isEmpty) return
        fun vertical(top: Int, bottom: Int, end: Float = shape.bottom) =
            LinearGradient(0f, shape.top, 0f, end, top, bottom, Shader.TileMode.CLAMP)
        liveTint = vertical(0x88121215.toInt(), 0xA40A0A0D.toInt())
        liteTint = vertical(0xB517171B.toInt(), 0xCC0C0C0F.toInt())
        tint.shader = if (live) liveTint else liteTint
        sheen.shader = vertical(0x16FFFFFF, 0x00FFFFFF, shape.top + shape.height() * .30f)
        rim.shader = LinearGradient(
            bevel.left, bevel.top, bevel.right, bevel.bottom,
            intArrayOf(0x7AFFFFFF, 0x1EFFFFFF, 0x18FFFFFF, 0x52FFFFFF),
            floatArrayOf(0f, .45f, .65f, 1f), Shader.TileMode.CLAMP,
        )
    }

    override fun draw(canvas: Canvas) {
        if (bevel.isEmpty) return
        val radius = shape.height() / 2f
        canvas.drawRoundRect(shape, radius, radius, tint)
        canvas.drawRoundRect(shape, radius, radius, sheen)
        val bevelRadius = bevel.height() / 2f
        canvas.drawRoundRect(bevel, bevelRadius, bevelRadius, rim)
    }

    override fun getOutline(outline: android.graphics.Outline) {
        if (!bounds.isEmpty) {
            outline.setRoundRect(bounds, bounds.height() / 2f)
            outline.alpha = 1f
        }
    }

    override fun setAlpha(alpha: Int) {
        tint.alpha = alpha
        sheen.alpha = alpha
        rim.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(filter: ColorFilter?) {
        tint.colorFilter = filter
        sheen.colorFilter = filter
        rim.colorFilter = filter
        invalidateSelf()
    }

    @Deprecated("Deprecated by Android")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
