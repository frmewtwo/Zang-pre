package com.spyou.watch_app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.RenderEffect
import android.graphics.Shader
import android.os.Build
import android.os.Handler
import android.os.SystemClock
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import kotlin.math.roundToInt

/** Samples only the existing playback texture. Each effect view shows the
 * portion aligned behind its dock, with controls drawn above the effect. */
internal class GlassVideoBackdrop(
    private val handler: Handler,
    private val texture: () -> TextureView?,
    private val eligible: () -> Boolean,
    private val surfaces: () -> List<FrameLayout>,
) {
    private var bitmap: Bitmap? = null
    private var lastCapture = -250L
    private val layers = mutableMapOf<FrameLayout, Layer>()
    private val videoLocation = IntArray(2)
    private val capture = Runnable { captureFrame() }

    fun refresh() {
        handler.removeCallbacks(capture)
        if (Build.VERSION.SDK_INT < 31 || !eligible()) {
            stop()
            return
        }
        handler.postDelayed(capture, (250L - (SystemClock.uptimeMillis() - lastCapture)).coerceAtLeast(0L))
    }

    fun stop() {
        handler.removeCallbacks(capture)
        for ((host, layer) in layers) host.removeView(layer)
        layers.clear()
        bitmap?.recycle()
        bitmap = null
    }

    private fun captureFrame() {
        if (Build.VERSION.SDK_INT < 31 || !eligible()) {
            stop()
            return
        }
        val view = texture()?.takeIf { it.isAvailable && it.width > 0 && it.height > 0 }
        if (view == null) {
            stop()
            return
        }
        lastCapture = SystemClock.uptimeMillis()
        val scale = minOf(1f, 320f / maxOf(view.width, view.height))
        val width = (view.width * scale).roundToInt().coerceAtLeast(1)
        val height = (view.height * scale).roundToInt().coerceAtLeast(1)
        if (bitmap?.width != width || bitmap?.height != height) {
            stop()
            bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        }
        val buffer = checkNotNull(bitmap)
        if (runCatching { view.getBitmap(buffer) }.getOrNull() == null) {
            stop()
            return
        }
        view.getLocationOnScreen(videoLocation)
        val hosts = surfaces().filter { it.isShown }
        for (host in layers.keys.toList()) {
            if (host !in hosts) layers.remove(host)?.let(host::removeView)
        }
        for (host in hosts) {
            val layer = layers.getOrPut(host) {
                Layer(host).also {
                    host.addView(it, 0, FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT,
                    ))
                    it.setRenderEffect(RenderEffect.createBlurEffect(12f, 12f, Shader.TileMode.CLAMP))
                }
            }
            layer.update(view, videoLocation)
        }
        refresh()
    }

    private inner class Layer(host: FrameLayout) : View(host.context) {
        private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
        private val destination = RectF()
        private val location = IntArray(2)

        init {
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
            outlineProvider = object : android.view.ViewOutlineProvider() {
                override fun getOutline(view: View, outline: android.graphics.Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, view.height / 2f)
                }
            }
            clipToOutline = true
            alpha = 0.7f
        }

        fun update(texture: TextureView, origin: IntArray) {
            getLocationOnScreen(location)
            val x = (origin[0] - location[0]).toFloat()
            val y = (origin[1] - location[1]).toFloat()
            destination.set(x, y, x + texture.width, y + texture.height)
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            bitmap?.let { canvas.drawBitmap(it, null, destination, paint) }
        }
    }
}
