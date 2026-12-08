package com.spyou.watch_app

import android.content.Context
import android.view.LayoutInflater
import android.view.View
import android.view.ViewStub
import android.widget.FrameLayout
import androidx.media3.ui.PlayerView
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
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
