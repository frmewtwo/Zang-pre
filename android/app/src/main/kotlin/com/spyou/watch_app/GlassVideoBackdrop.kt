package com.spyou.watch_app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RenderEffect
import android.graphics.RenderNode
import android.graphics.Shader
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.PixelCopy
import android.view.Surface
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import androidx.annotation.RequiresApi

/** Shares one downsampled, GPU-blurred frame across the visible glass surfaces. */
@RequiresApi(31)
internal class GlassVideoBackdrop(
    private val controls: ViewGroup,
    private val source: () -> View?,
    private val canSample: () -> Boolean,
) {
    // Keep PixelCopy completions independent of activity callback cleanup.
    private val handler = Handler(Looper.getMainLooper())
    private val node = RenderNode("Player glass")
    private val videoLocation = IntArray(2)
    private val targetLocation = IntArray(2)
    private val textureTransform = Matrix()
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private var videoWidth = 0
    private var videoHeight = 0
    private var displayed: Bitmap? = null
    private var spare: Bitmap? = null
    private var copying = false
    private var active = false
    private var generation = 0
    private var failed = false
    private val tick = Runnable { capture() }

    fun sync() {
        if (failed || !canSample() || !controls.isHardwareAccelerated) {
            stop()
        } else if (!active) {
            active = true
            handler.post(tick)
        }
    }

    fun stop() {
        if (!active && displayed == null && spare == null) return
        active = false
        generation++
        handler.removeCallbacks(tick)
        node.discardDisplayList()
        displayed?.recycle()
        spare?.recycle()
        displayed = null
        spare = null
        invalidateGlass(controls)
        // The in-flight bitmap is owned by PixelCopy until its callback.
    }

    fun draw(view: View, canvas: Canvas, clip: Path) {
        val frame = displayed ?: return
        view.getLocationInWindow(targetLocation)
        val save = canvas.save()
        canvas.clipPath(clip)
        canvas.translate(
            (videoLocation[0] - targetLocation[0]).toFloat(),
            (videoLocation[1] - targetLocation[1]).toFloat(),
        )
        canvas.scale(videoWidth.toFloat() / frame.width, videoHeight.toFloat() / frame.height)
        canvas.drawRenderNode(node)
        canvas.restoreToCount(save)
    }

    private fun capture() {
        if (!active || !canSample()) {
            stop()
            return
        }
        if (copying) return
        val view = source()
        if (view == null || view.width <= 0 || view.height <= 0) {
            stop()
            return
        }
        val texture = (view as? TextureView)?.surfaceTexture
        if (view is TextureView && (texture == null || !view.getTransform(textureTransform).isIdentity)) {
            stop()
            return
        }
        val width = view.width
        val height = view.height
        val scale = 192f / maxOf(width, height)
        val sampleWidth = (width * scale).toInt().coerceIn(1, width)
        val sampleHeight = (height * scale).toInt().coerceIn(1, height)
        val frame = spare?.takeIf { it.width == sampleWidth && it.height == sampleHeight }
            ?: Bitmap.createBitmap(sampleWidth, sampleHeight, Bitmap.Config.ARGB_8888).also {
                spare?.recycle()
            }
        spare = null
        frame.density = Bitmap.DENSITY_NONE
        val started = SystemClock.uptimeMillis()
        val requestGeneration = generation
        val surface = texture?.let(::Surface)
        copying = true
        val completion = PixelCopy.OnPixelCopyFinishedListener { result ->
            surface?.release()
            copying = false
            if (!active || requestGeneration != generation || !canSample()) {
                frame.recycle()
                if (active && canSample()) handler.post(tick) else stop()
            } else if (source() !== view) {
                frame.recycle()
                handler.postDelayed(tick, INTERVAL_MS)
            } else if (result == PixelCopy.SUCCESS) {
                publish(frame, view, width, height)
                handler.postAtTime(tick, started + INTERVAL_MS)
            } else {
                frame.recycle()
                if (result == PixelCopy.ERROR_SOURCE_NO_DATA || result == PixelCopy.ERROR_TIMEOUT) {
                    handler.postDelayed(tick, INTERVAL_MS)
                } else {
                    failed = true
                    stop()
                }
            }
        }
        try {
            when {
                surface != null -> PixelCopy.request(surface, frame, completion, handler)
                view is SurfaceView -> PixelCopy.request(view, frame, completion, handler)
                else -> completion.onPixelCopyFinished(PixelCopy.ERROR_SOURCE_INVALID)
            }
        } catch (_: RuntimeException) {
            completion.onPixelCopyFinished(PixelCopy.ERROR_SOURCE_INVALID)
        }
    }

    private fun publish(frame: Bitmap, view: View, width: Int, height: Int) {
        if (videoWidth != width || videoHeight != height) {
            node.setPosition(0, 0, frame.width, frame.height)
            val radius = (12f * view.resources.displayMetrics.density * frame.width / width)
                .coerceAtLeast(0.5f)
            node.setRenderEffect(RenderEffect.createBlurEffect(radius, radius, Shader.TileMode.CLAMP))
        }
        videoWidth = width
        videoHeight = height
        view.getLocationInWindow(videoLocation)
        val canvas = node.beginRecording()
        canvas.drawBitmap(frame, 0f, 0f, paint)
        node.endRecording()
        spare = displayed
        displayed = frame
        invalidateGlass(controls)
    }

    private fun invalidateGlass(view: View) {
        if (view.background is GlassPillDrawable) view.invalidate()
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) invalidateGlass(view.getChildAt(i))
        }
    }

    private companion object {
        const val INTERVAL_MS = 84L
    }
}
