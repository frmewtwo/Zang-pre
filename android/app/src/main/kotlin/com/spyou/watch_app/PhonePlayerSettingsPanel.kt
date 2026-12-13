package com.spyou.watch_app

import android.animation.ValueAnimator
import android.app.Activity
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.provider.Settings
import android.text.TextUtils
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.google.android.material.materialswitch.MaterialSwitch
import kotlin.math.roundToInt

internal class PhonePlayerSettingsPanel(
    private val activity: Activity,
    private val respectNotch: () -> Boolean,
    private val root: () -> List<Section>,
    private val onDismiss: () -> Unit,
) {
    data class Row(
        val title: String,
        val detail: String? = null,
        val icon: Int? = null,
        val checked: Boolean? = null,
        val toggle: Boolean? = null,
        val page: (() -> Section)? = null,
        val exit: Boolean = false,
        val action: (() -> Unit)? = null,
        val liveDetail: (() -> String)? = null,
    )

    data class Section(val title: String?, val rows: List<Row>)

    private val host = activity.findViewById<FrameLayout>(android.R.id.content)
    private val overlay = FrameLayout(activity)
    private val card = LinearLayout(activity)
    private val scroll = ScrollView(activity)
    private val content = LinearLayout(activity)
    private val title = label(20f, Color.WHITE, bold = true)
    private val navigation = label(28f, Color.WHITE)
    private val pages = ArrayDeque<() -> Section>()
    private var closing = false

    private val intent = activity.intent
    private val amoled = intent.getBooleanExtra(PhonePlayerIntent.EXTRA_PLAYER_AMOLED, false)
    private val background = if (amoled) Color.BLACK else
        intent.getIntExtra(PhonePlayerIntent.EXTRA_PLAYER_THEME_BG, activity.getColor(R.color.launch_bg))
    private val foregroundColor = if (amoled) Color.WHITE else intent.getIntExtra(
        PhonePlayerIntent.EXTRA_PLAYER_THEME_FOREGROUND,
        if (ColorUtils.calculateLuminance(background) > .45) Color.BLACK else Color.WHITE,
    )
    private val group = if (amoled) 0xff121218.toInt() else intent.getIntExtra(
        PhonePlayerIntent.EXTRA_PLAYER_THEME_SURFACE, ColorUtils.blendARGB(background, foregroundColor, .06f),
    )
    private val neutralTile = if (amoled) 0xff22222a.toInt() else intent.getIntExtra(
        PhonePlayerIntent.EXTRA_PLAYER_THEME_SURFACE2, ColorUtils.blendARGB(group, foregroundColor, .08f),
    )
    private val border = if (amoled) 0xff22222c.toInt() else alpha(foregroundColor, .10f)
    private val accent = intent.getIntExtra(PhonePlayerIntent.EXTRA_ACCENT, activity.getColor(R.color.phone_player_accent))
    private val left = intent.getStringExtra(PhonePlayerIntent.EXTRA_PLAYER_SETTINGS_SIDE) == "left"
    private val landscape get() = activity.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE

    init {
        overlay.setBackgroundColor(alpha(Color.BLACK, .32f))
        overlay.setOnClickListener { dismiss() }
        card.orientation = LinearLayout.VERTICAL
        card.isClickable = true
        card.background = shape(background, 26, alpha(foregroundColor, .10f))
        card.clipToOutline = true
        overlay.addView(card, FrameLayout.LayoutParams(0, 0))

        val header = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(8), dp(12), dp(6))
        }
        title.setTextColor(foregroundColor)
        header.addView(title, LinearLayout.LayoutParams(0, WRAP, 1f))
        navigation.apply {
            gravity = Gravity.CENTER
            setTextColor(accent)
            background = RippleDrawable(
                ColorStateList.valueOf(alpha(accent, .22f)),
                shape(alpha(accent, .12f), 21, alpha(accent, .28f)),
                null,
            )
            setOnClickListener { back() }
        }
        header.addView(navigation, LinearLayout.LayoutParams(dp(42), dp(42)))
        card.addView(header)
        content.orientation = LinearLayout.VERTICAL
        content.setPadding(dp(12), 0, dp(12), dp(12))
        scroll.isFillViewport = false
        scroll.addView(content)
        card.addView(scroll, LinearLayout.LayoutParams(MATCH, 0, 1f))

        ViewCompat.setOnApplyWindowInsetsListener(overlay) { _, insets ->
            layout(insets)
            insets
        }
        overlay.addOnLayoutChangeListener { _, l, t, r, b, oldL, oldT, oldR, oldB ->
            if (r - l != oldR - oldL || b - t != oldB - oldT) updateInsets()
        }
    }

    fun show(initial: (() -> Section)? = null) {
        initial?.let(pages::addLast)
        render()
        host.addView(overlay, FrameLayout.LayoutParams(MATCH, MATCH))
        updateInsets()
        ViewCompat.requestApplyInsets(overlay)
        navigation.requestFocus()
        if (animationsEnabled()) {
            card.alpha = 0f
            if (landscape) card.translationX = offset() else card.translationY = offset()
            animate(0f, 0f, 1f)
        }
    }

    private fun animationsEnabled() = if (Build.VERSION.SDK_INT >= 26) {
        ValueAnimator.areAnimatorsEnabled()
    } else {
        Settings.Global.getFloat(activity.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) != 0f
    }

    private fun offset() = dp(if (landscape && left) -28 else 28).toFloat()

    private fun animate(x: Float, y: Float, opacity: Float, end: Runnable? = null) {
        card.animate().translationX(x).translationY(y).alpha(opacity).setDuration(180)
            .setInterpolator(DecelerateInterpolator()).withLayer().withEndAction(end).start()
    }

    fun dismiss(animate: Boolean = true, after: (() -> Unit)? = null) {
        if (closing && animate) return
        closing = true
        val remove = Runnable {
            host.removeView(overlay)
            onDismiss()
            after?.invoke()
        }
        if (animate && animationsEnabled()) {
            animate(if (landscape) offset() else 0f, if (landscape) 0f else offset(), 0f, remove)
        } else {
            card.animate().cancel()
            remove.run()
        }
    }

    fun back() {
        if (closing) return
        if (pages.isEmpty()) dismiss() else {
            pages.removeLast()
            render()
        }
    }

    fun refresh() {
        if (!closing) render(keepPosition = true)
    }

    fun updateInsets() = layout(ViewCompat.getRootWindowInsets(host))

    private fun layout(windowInsets: WindowInsetsCompat?) {
        var type = WindowInsetsCompat.Type.systemBars()
        if (respectNotch()) type = type or WindowInsetsCompat.Type.displayCutout()
        val insets = windowInsets?.getInsets(type) ?: Insets.NONE
        val width = (overlay.width.takeIf { it > 0 } ?: host.width)
        val height = (overlay.height.takeIf { it > 0 } ?: host.height)
        val pad = dp(12)
        val availableWidth = (width - insets.left - insets.right - 2 * pad).coerceAtLeast(0)
        val availableHeight = (height - insets.top - insets.bottom - 2 * pad).coerceAtLeast(0)
        val panelWidth = if (landscape) minOf(
            (width * .44f).roundToInt().coerceIn(dp(320), dp(420)), availableWidth,
        ) else availableWidth
        val panelHeight = if (landscape) availableHeight else minOf(availableHeight, (height * .72f).roundToInt())
        val gravity = if (landscape) Gravity.TOP or (if (left) Gravity.LEFT else Gravity.RIGHT)
            else Gravity.BOTTOM or Gravity.LEFT
        val params = card.layoutParams as FrameLayout.LayoutParams
        val l = insets.left + pad
        val t = insets.top + pad
        val r = insets.right + pad
        val b = insets.bottom + pad
        if (params.width == panelWidth && params.height == panelHeight && params.gravity == gravity &&
            params.leftMargin == l && params.topMargin == t && params.rightMargin == r && params.bottomMargin == b
        ) return
        card.layoutParams = FrameLayout.LayoutParams(panelWidth, panelHeight, gravity).apply {
            setMargins(l, t, r, b)
        }
    }

    private fun render(keepPosition: Boolean = false) {
        val position = if (keepPosition) scroll.scrollY else 0
        val page = pages.lastOrNull()?.invoke()
        title.text = page?.title ?: "Player settings"
        navigation.text = if (page == null) "×" else "‹"
        navigation.contentDescription = if (page == null) "Close" else activity.getString(R.string.phone_player_desc_back)
        content.removeAllViews()
        for (section in page?.let { listOf(it.copy(title = null)) } ?: root()) {
            section.title?.let(::header)
            val rows = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                background = shape(group, 22, border)
                clipToOutline = true
            }
            section.rows.forEachIndexed { index, item ->
                if (index > 0) rows.addView(View(activity).apply {
                    setBackgroundColor(alpha(foregroundColor, if (amoled) .07f else .08f))
                }, LinearLayout.LayoutParams(MATCH, dp(1)).apply {
                    marginStart = dp(if (section.title == null) 12 else 64)
                })
                rows.addView(row(item, section.title != null && index == 0))
            }
            content.addView(rows)
        }
        scroll.post { scroll.scrollTo(0, position) }
    }

    private fun header(name: String) {
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(4), dp(12), dp(4), dp(8))
        }
        row.addView(View(activity).apply { background = shape(accent, 2) }, LinearLayout.LayoutParams(dp(3), dp(16)))
        row.addView(label(14f, foregroundColor, bold = true).apply {
            text = name
            setPaddingRelative(dp(8), 0, 0, 0)
        })
        content.addView(row)
    }

    private fun row(item: Row, lead: Boolean): View {
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(60)
            isSelected = item.checked == true
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }
        item.icon?.let { icon ->
            row.addView(ImageView(activity).apply {
                setImageResource(icon)
                imageTintList = ColorStateList.valueOf(if (lead) accent else foregroundColor)
                background = shape(if (lead) alpha(accent, .16f) else neutralTile, 12)
                setPadding(dp(10), dp(10), dp(10), dp(10))
            }, LinearLayout.LayoutParams(dp(40), dp(40)).apply { marginEnd = dp(12) })
        }
        val texts = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        texts.addView(label(15f, foregroundColor, bold = true).apply { text = item.title })
        (item.liveDetail?.invoke() ?: item.detail)?.let { detail ->
            texts.addView(label(12.5f, alpha(foregroundColor, .65f)).apply {
                text = detail
                val liveDetail = item.liveDetail
                if (liveDetail != null) {
                    val update = object : Runnable {
                        override fun run() {
                            if (!isAttachedToWindow || closing) return
                            val next = liveDetail()
                            if (text.toString() != next) text = next
                            postDelayed(this, 1000)
                        }
                    }
                    addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
                        override fun onViewAttachedToWindow(view: View) { postDelayed(update, 1000) }
                        override fun onViewDetachedFromWindow(view: View) { removeCallbacks(update) }
                    })
                }
            })
        }
        row.addView(texts, LinearLayout.LayoutParams(0, WRAP, 1f))

        val click = {
            when {
                item.page != null -> {
                    pages.addLast(item.page)
                    render()
                }
                item.exit -> dismiss(after = item.action)
                else -> {
                    item.action?.invoke()
                    refresh()
                }
            }
        }
        if (item.toggle != null) {
            val switchContext = ContextThemeWrapper(
                activity, com.google.android.material.R.style.Theme_Material3_Dark_NoActionBar,
            )
            row.addView(MaterialSwitch(switchContext).apply {
                contentDescription = item.title
                isChecked = item.toggle
                thumbTintList = switchTint(foregroundColor, foregroundColor)
                trackTintList = switchTint(accent, alpha(foregroundColor, .26f))
                setOnCheckedChangeListener { _, _ -> click() }
            })
        } else {
            val indicator = if (item.checked == true) "✓" else if (item.checked == null &&
                (item.page != null || item.action != null)
            ) "›" else null
            indicator?.let {
                row.addView(label(22f, if (item.checked == true) accent else alpha(foregroundColor, .55f)).apply {
                    text = it
                    setPaddingRelative(dp(8), 0, 0, 0)
                })
            }
        }
        if (item.page != null || item.action != null) {
            row.background = RippleDrawable(ColorStateList.valueOf(alpha(accent, .18f)), null, shape(Color.WHITE, 0))
            row.isFocusable = true
            row.setOnClickListener { click() }
        }
        return row
    }

    private fun switchTint(checked: Int, normal: Int) = ColorStateList(
        arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(checked, normal),
    )

    private fun label(size: Float, color: Int, bold: Boolean = false) = TextView(activity).apply {
        textSize = size
        setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
        maxLines = 2
        ellipsize = TextUtils.TruncateAt.END
    }

    private fun shape(fill: Int, radius: Int, stroke: Int? = null) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = dp(radius).toFloat()
        stroke?.let { setStroke(dp(1), it) }
    }

    private fun dp(value: Int) = (value * activity.resources.displayMetrics.density).roundToInt()
    private fun alpha(color: Int, fraction: Float) = ColorUtils.setAlphaComponent(color, (fraction * 255).roundToInt())

    private companion object {
        const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
        const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT
    }
}
