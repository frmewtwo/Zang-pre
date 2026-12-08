package com.spyou.watch_app

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewStub
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.media3.ui.PlayerView
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class PhonePlayerGlassLayoutTest {
    @Test
    @Config(qualifiers = "land")
    fun glassRetainsPlayerBindingInLandscape() = verifyStructure()

    @Test
    @Config(qualifiers = "ldrtl-port")
    fun glassRetainsPlayerBindingInPortraitRtl() = verifyStructure()

    @Test
    @Config(manifest = Config.NONE, qualifiers = "land")
    fun boundDocksStayCompactAfterOrientationLayout() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val intent = Intent(context, PhonePlayerActivity::class.java)
            .putExtra(PhonePlayerIntent.EXTRA_URL, "file:///dev/null")
            .putExtra(PhonePlayerIntent.EXTRA_PLAYER_UI_STYLE, "glass_dock")
        val controller = Robolectric.buildActivity(PhonePlayerActivity::class.java, intent).create()
        val activity = controller.get()
        try {
            val top = activity.findViewById<LinearLayout>(R.id.top_bar)
            val transport = activity.findViewById<LinearLayout>(R.id.transport_row)
            val timer = activity.findViewById<TextView>(R.id.time_chip)
            val wrap = LinearLayout.LayoutParams.WRAP_CONTENT
            val density = activity.resources.displayMetrics.density
            fun dp(value: Int) = (value * density + 0.5f).toInt()

            val verify = {
                assertEquals(2, top.childCount)
                assertEquals(Gravity.END or Gravity.CENTER_VERTICAL, top.gravity)
                assertEquals(wrap, top.getChildAt(0).layoutParams.width)
                assertEquals(wrap, top.getChildAt(0).layoutParams.height)
                assertEquals(R.id.btn_back, top.getChildAt(1).id)
                assertEquals(dp(8), (top.getChildAt(1).layoutParams as LinearLayout.LayoutParams).marginStart)

                val params = transport.layoutParams as FrameLayout.LayoutParams
                assertEquals(wrap, params.width)
                assertEquals(wrap, params.height)
                assertEquals(Gravity.CENTER, params.gravity)
                val discs = (0 until transport.childCount)
                    .map(transport::getChildAt).filter { it.visibility == View.VISIBLE }
                assertEquals(listOf(dp(52), dp(60), dp(52)), discs.map { it.layoutParams.width })
                assertEquals(listOf(dp(52), dp(60), dp(52)), discs.map { it.layoutParams.height })
                assertEquals(dp(14), timer.paddingStart)
                assertEquals(dp(10), timer.paddingTop)
                assertEquals(View.GONE, activity.findViewById<View>(R.id.quick_actions).visibility)
            }

            verify()
            activity.onConfigurationChanged(Configuration(activity.resources.configuration))
            verify()
        } finally {
            controller.destroy()
        }
    }

    private fun verifyStructure() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = LayoutInflater.from(context).inflate(R.layout.phone_player_glass, null)
        assertTrue(root.findViewById<View>(R.id.player_view) is PlayerView)
        assertTrue(root.findViewById<View>(R.id.player_root) is FrameLayout)
        assertTrue(root.findViewById<View>(R.id.seek) is WavySeekBar)
        assertTrue(root.findViewById<View>(R.id.watch_info_stub) is ViewStub)
        for (id in listOf(R.id.controls, R.id.time_chip, R.id.btn_back, R.id.btn_more,
            R.id.btn_previous, R.id.btn_next, R.id.btn_play, R.id.loading, R.id.quick_actions)) {
            assertNotNull(root.findViewById<View>(id))
        }
    }
}
