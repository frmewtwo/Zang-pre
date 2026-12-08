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
    private val tint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x59212B39 }
    private val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f
    }

    override fun onBoundsChange(bounds: Rect) {
        shape.set(bounds)
        shape.inset(.5f, .5f)
        if (shape.isEmpty) return
        rim.shader = LinearGradient(
            shape.left, shape.top, shape.right, shape.bottom,
            intArrayOf(0x66FFFFFF, 0x29FFFFFF, 0x47FFFFFF),
            null, Shader.TileMode.CLAMP,
        )
    }

    override fun draw(canvas: Canvas) {
        if (shape.isEmpty) return
        val radius = shape.height() / 2f
        canvas.drawRoundRect(shape, radius, radius, tint)
        canvas.drawRoundRect(shape, radius, radius, rim)
    }

    override fun setAlpha(alpha: Int) {
        tint.alpha = alpha * 0x59 / 255
        rim.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(filter: ColorFilter?) {
        tint.colorFilter = filter
        rim.colorFilter = filter
        invalidateSelf()
    }

    @Deprecated("Deprecated by Android")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
