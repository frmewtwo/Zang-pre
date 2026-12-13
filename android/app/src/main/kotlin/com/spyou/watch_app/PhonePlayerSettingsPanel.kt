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
import android.widget.EditText
import android.widget.SeekBar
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
    private val glass: (View) -> View,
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
        val badge: String? = null,
    )

    data class Section(
        val title: String?,
        val rows: List<Row> = emptyList(),
        val actions: List<Row> = emptyList(),
        val editor: (() -> View)? = null,
    )

    data class Slider(
        val title: String,
        val value: Int,
        val min: Int,
        val max: Int,
        val onChange: (Int) -> Unit,
        val label: (Int) -> String = { "$it%" },
    )

    data class Preview(val position: Int, val size: Float, val text: Int, val background: Int, val edge: Int, val width: Float)

    private val host = activity.findViewById<FrameLayout>(android.R.id.content)
    private val overlay = FrameLayout(activity)
    private val card = LinearLayout(activity)
    private val scroll = ScrollView(activity)
    private val content = LinearLayout(activity)
    private val body = FrameLayout(activity)
    private val title = label(17f, Color.WHITE, bold = true)
    private val navigation = ImageView(activity)
    private val pages = ArrayDeque<() -> Section>()
    private val scrollPositions = ArrayDeque<Int>()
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
    private val centered = intent.getStringExtra(PhonePlayerIntent.EXTRA_PLAYER_SETTINGS_SIDE) == "center"
    private val landscape get() = activity.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE

    init {
        overlay.setBackgroundColor(alpha(Color.BLACK, .32f))
        overlay.setOnClickListener { dismiss() }
        card.orientation = LinearLayout.VERTICAL
        card.isClickable = true
        card.background = shape(background, 24)
        card.clipToOutline = true
        overlay.addView(card, FrameLayout.LayoutParams(0, 0))

        val header = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(8), dp(12), dp(6))
        }
        title.setTextColor(foregroundColor)
        header.addView(title, LinearLayout.LayoutParams(0, WRAP, 1f))
        navigation.apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            setPadding(dp(9), dp(9), dp(9), dp(9))
            imageTintList = ColorStateList.valueOf(accent)
            background = RippleDrawable(
                ColorStateList.valueOf(alpha(accent, .22f)),
                shape(ColorUtils.blendARGB(group, accent, .12f), 24),
                null,
            )
            setOnClickListener { back() }
        }
        navigation.layoutParams = FrameLayout.LayoutParams(dp(48), dp(48))
        header.addView(glass(navigation), LinearLayout.LayoutParams(dp(48), dp(48)))
        card.addView(header)
        content.orientation = LinearLayout.VERTICAL
        scroll.isFillViewport = false
        scroll.clipToPadding = false
        scroll.overScrollMode = View.OVER_SCROLL_NEVER
        scroll.addView(content)
        body.addView(scroll, FrameLayout.LayoutParams(MATCH, MATCH))
        card.addView(body, LinearLayout.LayoutParams(MATCH, 0, 1f))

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
            card.translationX = offsetX()
            card.translationY = offsetY()
            animate(0f, 0f, 1f)
        }
    }

    private fun animationsEnabled() = if (Build.VERSION.SDK_INT >= 26) {
        ValueAnimator.areAnimatorsEnabled()
    } else {
        Settings.Global.getFloat(activity.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) != 0f
    }

    private fun offsetX() = if (landscape && !centered) dp(if (left) -28 else 28).toFloat() else 0f
    private fun offsetY() = dp(if (landscape) (if (centered) 16 else 0) else 28).toFloat()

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
            animate(offsetX(), offsetY(), 0f, remove)
        } else {
            card.animate().cancel()
            remove.run()
        }
    }

    fun back() {
        if (closing) return
        if (pages.isEmpty()) dismiss() else {
            pages.removeLast()
            render(position = scrollPositions.removeLastOrNull() ?: 0)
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
        val bottomInset = maxOf(insets.bottom, windowInsets?.getInsets(WindowInsetsCompat.Type.ime())?.bottom ?: 0)
        val availableHeight = (height - insets.top - bottomInset - 2 * pad).coerceAtLeast(0)
        val panelWidth = when {
            !landscape -> availableWidth
            centered -> (width * .48f).roundToInt().coerceIn(dp(304), dp(420)).coerceAtMost(availableWidth)
            else -> (width * .42f).roundToInt().coerceIn(dp(304), dp(420)).coerceAtMost(availableWidth)
        }
        val panelHeight = when {
            !landscape -> minOf(availableHeight, (height * .86f).roundToInt())
            centered -> (availableHeight * .86f).roundToInt()
            else -> availableHeight
        }
        val gravity = when {
            !landscape -> Gravity.BOTTOM or Gravity.LEFT
            centered -> Gravity.CENTER
            else -> Gravity.TOP or (if (left) Gravity.LEFT else Gravity.RIGHT)
        }
        val params = card.layoutParams as FrameLayout.LayoutParams
        val l = if (landscape && centered) (insets.left - insets.right) / 2 else insets.left + pad
        val t = if (landscape && centered) (insets.top - bottomInset) / 2 else insets.top + pad
        val r = if (landscape && centered) 0 else insets.right + pad
        val b = if (landscape && centered) 0 else bottomInset + pad
        if (params.width == panelWidth && params.height == panelHeight && params.gravity == gravity &&
            params.leftMargin == l && params.topMargin == t && params.rightMargin == r && params.bottomMargin == b
        ) return
        card.background = shape(background, 24).apply {
            if (!landscape) {
                val top = dp(24).toFloat()
                cornerRadii = floatArrayOf(top, top, top, top, 0f, 0f, 0f, 0f)
            }
        }
        card.layoutParams = FrameLayout.LayoutParams(panelWidth, panelHeight, gravity).apply {
            setMargins(l, t, r, b)
        }
    }

    private fun render(keepPosition: Boolean = false, position: Int = if (keepPosition) scroll.scrollY else 0) {
        val page = pages.lastOrNull()?.invoke()
        title.text = page?.title ?: "Player settings"
        navigation.setImageResource(if (page == null) R.drawable.phone_player_close else R.drawable.phone_player_glass_back)
        navigation.contentDescription = if (page == null) "Close" else activity.getString(R.string.phone_player_desc_back)
        content.removeAllViews()
        content.setPadding(dp(16), dp(8), dp(16), dp(20))
        page?.editor?.invoke()?.let(content::addView)
        val actions = page?.actions.orEmpty()
        if (actions.isNotEmpty()) {
            val bar = LinearLayout(activity).apply {
                gravity = Gravity.START
                setPadding(0, 0, 0, dp(12))
            }
            for (action in actions) {
                val button = actionButton(action.title) { activate(action) }
                bar.addView(button, LinearLayout.LayoutParams(0, WRAP, 1f).apply {
                    marginEnd = dp(8)
                })
            }
            content.addView(bar)
        }
        for (section in page?.let { listOf(it.copy(title = null)) } ?: root()) {
            if (section.rows.isEmpty()) continue
            section.title?.let(::header)
            val rows = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                background = shape(group, 20, border)
                clipToOutline = true
            }
            section.rows.forEachIndexed { index, item ->
                if (index > 0) rows.addView(View(activity).apply {
                    setBackgroundColor(alpha(foregroundColor, if (amoled) .07f else .08f))
                }, LinearLayout.LayoutParams(MATCH, dp(1)).apply {
                    marginStart = dp(if (section.title == null) 12 else 58)
                })
                rows.addView(row(item, section.title != null && index == 0))
            }
            content.addView(rows, LinearLayout.LayoutParams(MATCH, WRAP).apply {
                bottomMargin = dp(12)
            })
        }
        scroll.post { scroll.scrollTo(0, position) }
    }

    private fun actionButton(text: String, action: () -> Unit): View {
        val button = label(14f, accent, bold = true).apply {
            this.text = text
            gravity = Gravity.CENTER
            minHeight = dp(48)
            setPadding(dp(8), dp(8), dp(8), dp(8))
            background = shape(ColorUtils.blendARGB(group, accent, .12f), 24)
            setOnClickListener { action() }
        }
        button.layoutParams = FrameLayout.LayoutParams(MATCH, WRAP)
        return glass(button)
    }

    private fun header(name: String, parent: LinearLayout = content) {
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(4), dp(12), dp(4), dp(12))
        }
        row.addView(View(activity).apply { background = shape(accent, 2) }, LinearLayout.LayoutParams(dp(3), dp(14)))
        row.addView(label(13f, foregroundColor, bold = true).apply {
            text = name
            setPaddingRelative(dp(8), 0, 0, 0)
        })
        parent.addView(row)
    }

    private fun row(item: Row, lead: Boolean): View {
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(66)
            isSelected = item.checked == true
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }
        item.icon?.let { icon ->
            row.addView(ImageView(activity).apply {
                setImageResource(icon)
                imageTintList = ColorStateList.valueOf(if (lead) accent else foregroundColor)
                background = shape(if (lead) alpha(accent, .16f) else neutralTile, 10)
                setPadding(dp(8), dp(8), dp(8), dp(8))
            }, LinearLayout.LayoutParams(dp(34), dp(34)).apply { marginEnd = dp(12) })
        }
        val texts = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        texts.addView(label(14f, foregroundColor, bold = true).apply { text = item.title })
        (item.liveDetail?.invoke() ?: item.detail)?.let { detail ->
            texts.addView(label(12f, alpha(foregroundColor, .65f)).apply {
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
        item.badge?.let { badge ->
            texts.addView(label(11f, accent, bold = true).apply {
                text = badge
                background = shape(ColorUtils.blendARGB(group, accent, .15f), 12)
                setPadding(dp(8), dp(3), dp(8), dp(3))
            }, LinearLayout.LayoutParams(WRAP, WRAP).apply { topMargin = dp(4) })
        }
        row.addView(texts, LinearLayout.LayoutParams(0, WRAP, 1f))

        val click = { activate(item) }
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

    private fun activate(item: Row) {
        when {
            item.page != null -> {
                scrollPositions.addLast(scroll.scrollY)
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

    fun subtitleEditor(preview: () -> Preview, sliders: List<Slider>, reset: () -> Unit): View {
        val editor = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        val previewBox = FrameLayout(activity).apply {
            background = shape(neutralTile, 16)
            clipToOutline = true
        }
        val sample = label(20f, foregroundColor, bold = true).apply {
            text = "The quick brown fox"
            gravity = Gravity.CENTER
            setPadding(dp(4), 0, dp(4), 0)
        }
        previewBox.addView(sample, FrameLayout.LayoutParams(WRAP, WRAP, Gravity.CENTER_HORIZONTAL))
        fun paint() {
            val style = preview()
            sample.textSize = 16f * style.size.coerceIn(.5f, 2f)
            sample.setTextColor(style.text)
            sample.setBackgroundColor(style.background)
            sample.setShadowLayer(style.width, 0f, 1f, style.edge)
            // Keep the line inside the preview, including at 0% and 100%.
            sample.post {
                sample.translationY = (previewBox.height - sample.height).coerceAtLeast(0) * style.position / 100f
            }
        }
        header("Preview", editor)
        editor.addView(previewBox, LinearLayout.LayoutParams(MATCH, dp(88)).apply { bottomMargin = dp(10) })
        paint()
        fun addControls(title: String, settings: List<Slider>) {
            header(title, editor)
            val controls = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                background = shape(group, 20, border)
                setPadding(dp(12), dp(8), dp(12), dp(6))
            }
            for (slider in settings) {
                val name = label(14f, foregroundColor, bold = true).apply { text = slider.title }
                val valueLabel = label(13f, accent, bold = true).apply { text = slider.label(slider.value) }
                controls.addView(LinearLayout(activity).apply {
                    addView(name, LinearLayout.LayoutParams(0, WRAP, 1f))
                    addView(valueLabel)
                })
                controls.addView(SeekBar(activity).apply {
                    contentDescription = slider.title
                    max = slider.max - slider.min
                    progress = (slider.value - slider.min).coerceIn(0, max)
                    progressTintList = ColorStateList.valueOf(accent)
                    thumbTintList = ColorStateList.valueOf(accent)
                    setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                        override fun onStartTrackingTouch(view: SeekBar) = Unit
                        override fun onStopTrackingTouch(view: SeekBar) = Unit
                        override fun onProgressChanged(view: SeekBar, progress: Int, fromUser: Boolean) {
                            if (!fromUser) return
                            val value = progress + slider.min
                            valueLabel.text = slider.label(value)
                            slider.onChange(value)
                            paint()
                        }
                    })
                }, LinearLayout.LayoutParams(MATCH, dp(48)))
            }
            editor.addView(controls)
        }
        addControls("Text & placement", sliders.take(2).reversed())
        addControls("Appearance", sliders.drop(2))
        editor.addView(actionButton("Reset to default") {
            reset()
            refresh()
        }, LinearLayout.LayoutParams(MATCH, WRAP).apply { topMargin = dp(16) })
        return editor
    }

    fun searchField(query: String, search: (String) -> Unit): View = LinearLayout(activity).apply {
        gravity = Gravity.CENTER_VERTICAL
        val field = EditText(activity).apply {
            setSingleLine(true)
            setText(query)
            setTextColor(foregroundColor)
            setHintTextColor(alpha(foregroundColor, .65f))
            hint = "Search subtitles"
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH
            setOnEditorActionListener { _, action, _ ->
                if (action != android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH) false
                else { search(text.toString()); true }
            }
        }
        addView(field, LinearLayout.LayoutParams(0, WRAP, 1f))
        addView(label(14f, accent, bold = true).apply {
            text = "Search"
            setPadding(dp(12), dp(12), dp(12), dp(12))
            setOnClickListener { search(field.text.toString()) }
        })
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
