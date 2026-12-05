package ch.lkmc.pageworn.playback

import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.CommandButton
import androidx.test.core.app.ApplicationProvider
import ch.lkmc.pageworn.PagewornApp
import ch.lkmc.pageworn.core.skip.SkipDirection
import ch.lkmc.pageworn.core.skip.SkipLength
import ch.lkmc.pageworn.core.skip.SkipLengths
import com.google.common.truth.Truth.assertThat
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The session's skips, and the buttons it offers for them, follow the lengths chosen in Settings. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SkipLengthsTest {
    private val app = ApplicationProvider.getApplicationContext<PagewornApp>()

    @Test
    fun thePlayerSkipsByTheChosenLengthsAndTellsItsListenersWhenTheyChange() {
        var lengths = SkipLengths()
        val exo = ExoPlayer.Builder(app).build()
        val player = BookPlayer(exo) { lengths }
        val heard = mutableListOf<String>()
        player.addListener(object : Player.Listener {
            override fun onSeekBackIncrementChanged(seekBackIncrementMs: Long) { heard += "back $seekBackIncrementMs" }
            override fun onSeekForwardIncrementChanged(seekForwardIncrementMs: Long) { heard += "forward $seekForwardIncrementMs" }
        })
        try {
            assertThat(player.seekBackIncrement).isEqualTo(15_000)
            assertThat(player.seekForwardIncrement).isEqualTo(30_000)

            lengths = SkipLengths(back = SkipLength.FIVE, forward = SkipLength.SIXTY)
            player.skipLengthsChanged()

            assertThat(player.seekBackIncrement).isEqualTo(5_000)
            assertThat(player.seekForwardIncrement).isEqualTo(60_000)
            assertThat(heard).containsExactly("back 5000", "forward 60000").inOrder()
        } finally {
            player.release()
        }
    }

    @Test
    fun theSessionButtonsNameAndDrawTheChosenLengths() {
        val callback = BookSessionCallback(app.packageName, app.container, { error("not needed") }, BookItems(app))
        try {
            val defaults = callback.mediaButtonPreferences(forCar = false)
            assertThat(defaults.map { it.displayName.toString() }).containsExactly("Back 15 seconds", "Forward 30 seconds").inOrder()
            assertThat(defaults.map { it.icon }).containsExactly(CommandButton.ICON_SKIP_BACK_15, CommandButton.ICON_SKIP_FORWARD_30).inOrder()

            app.container.settings.setSkipLength(SkipDirection.BACK, SkipLength.TEN)
            app.container.settings.setSkipLength(SkipDirection.FORWARD, SkipLength.FORTY_FIVE)

            // The car keeps its chapter commands after the two skips.
            val chosen = callback.mediaButtonPreferences(forCar = true)
            assertThat(chosen.map { it.displayName.toString() })
                .containsExactly("Back 10 seconds", "Forward 45 seconds", "Previous chapter", "Next chapter").inOrder()
            // Media3 has no 45 s icon: a plain forward arrow, with the length in its name.
            assertThat(chosen.take(2).map { it.icon }).containsExactly(CommandButton.ICON_SKIP_BACK_10, CommandButton.ICON_SKIP_FORWARD).inOrder()
        } finally {
            callback.release()
        }
    }
}
