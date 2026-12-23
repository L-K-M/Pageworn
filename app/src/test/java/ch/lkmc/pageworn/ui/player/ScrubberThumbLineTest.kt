package ch.lkmc.pageworn.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.core.BookKey
import ch.lkmc.pageworn.core.timeline.BookTimeline
import ch.lkmc.pageworn.core.timeline.ChapterOrigin
import ch.lkmc.pageworn.core.timeline.ChapterSpan
import ch.lkmc.pageworn.playback.EditionPlan
import ch.lkmc.pageworn.playback.LivePlayback
import ch.lkmc.pageworn.ui.model.PlayerUiState
import ch.lkmc.pageworn.ui.state.PlayerStates
import ch.lkmc.pageworn.ui.theme.LocalHighContrast
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertWithMessage
import java.io.File
import kotlin.math.abs
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * The rim and the hairline are visible, with the ribbon and groove readable through the glass. In
 * hand the glass is larger and rimmed in the accent, and as clear.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w360dp-h800dp-xxhdpi")
// The line and the bar only draw with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ScrubberThumbLineTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun theLineStandsAboveAndBelowTheChapterBar() {
        val bar = show()

        assertWithMessage("the line above the bar").that(bar.line(-1)).isLessThan(bar.paper - INKED)
        assertWithMessage("the line below the bar").that(bar.line(1)).isLessThan(bar.paper - INKED)
    }

    @Test
    fun glassHasARimAndShowsTheTrackOnBothSidesOfTheLine() {
        val bar = show()

        bar.assertRim()
        bar.assertClearTrack()
    }

    @Test
    fun highContrastKeepsTheRimAndClearCentre() {
        val bar = show(highContrast = true)

        bar.assertRim()
        bar.assertClearTrack()
    }

    @Test
    fun theGlassLiftsWhileAFingerHoldsItAndSettlesAfterwards() {
        show().assertAtRest()

        // At once, without waiting for a move or to rule out a tap.
        compose.mainClock.autoAdvance = false
        touch { down(it) }
        repeat(LIFT_FRAMES) {
            compose.waitForIdle()
            compose.mainClock.advanceTimeByFrame()
        }
        capture().assertInHand()

        compose.mainClock.autoAdvance = true
        touch { up() }
        capture().assertAtRest()
    }

    @Test
    fun highContrastLiftsTheGlassToo() {
        show(highContrast = true).assertAtRest()

        touch { down(it) }

        capture().assertInHand()
    }

    @Test
    fun aDragThatBeganOnTheBarLiftsTheGlass() {
        show()

        // Past the touch slop the thumb follows from where the finger landed, here back to its place.
        touch {
            down(it - Offset(100.dp.toPx(), 0f))
            moveBy(Offset(50.dp.toPx() + viewConfiguration.touchSlop, 0f))
            moveBy(Offset(50.dp.toPx(), 0f))
        }

        capture().assertInHand()
    }

    /** The chapter bar at 15 of chapter 2's 25 minutes, on flat paper so only the bar varies. */
    private fun show(highContrast: Boolean = false): Bar {
        compose.setContent {
            PagewornTheme {
                Box(Modifier.background(PagewornTheme.colors.paper).padding(horizontal = 20.dp)) {
                    CompositionLocalProvider(LocalHighContrast provides highContrast) {
                        PlayerScrubbers(player(), onSeekTo = {})
                    }
                }
            }
        }
        return capture()
    }

    private fun slider() = compose.onNode(SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress) and hasContentDescription("Chapter position"))

    private fun capture() = Bar(slider().captureToImage().toPixelMap(), compose.density.density)

    /** Sends touches to the chapter bar. The block receives the centre of its thumb. */
    private fun touch(block: TouchInjectionScope.(Offset) -> Unit) {
        val thumb = compose.onNodeWithTag("chapterScrubberThumb", useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
        val centre = thumb.center - slider().fetchSemanticsNode().boundsInRoot.topLeft
        slider().performTouchInput { block(centre) }
    }

    /** The bar inside a capture of its slider: its two ends on the centre line and its paper. */
    private class Bar(val pixels: PixelMap, val density: Float) {
        val y = pixels.height / 2
        val paper = pixels[0, y].luminance()
        private val inked = (0 until pixels.width).filter { abs(pixels[it, y].luminance() - paper) > PLAIN }
        private val start = inked.first()
        private val length = inked.last() - inked.first()

        private val centre = start + (length * FILLED_AT).toInt()

        fun assertAtRest() {
            assertRim()
            assertWithMessage("paper around the resting glass").that(above(HELD_RIM).minOf { it.luminance() }).isGreaterThan(paper - PLAIN)
        }

        fun assertInHand() {
            val rim = above(HELD_RIM)
            assertWithMessage("the lifted rim").that(rim.minOf { it.luminance() }).isLessThan(paper - INKED)
            assertWithMessage("the accent in the lifted rim").that(rim.maxOf { it.red - it.blue }).isGreaterThan(OXBLOOD)
            assertClearTrack()
        }

        /** The pixels on the upper diagonal, clear of the shadow, at these distances from the playhead in dp. */
        private fun above(distances: IntRange): List<Color> =
            ((distances.first * density / DIAGONAL).toInt()..(distances.last * density / DIAGONAL).toInt()).map { pixels[centre + it, y - it] }

        fun assertRim() {
            // Sample each diagonal 20–23 dp from the playhead, clear of the track and line.
            for (dx in listOf(-1, 1)) for (dy in listOf(-1, 1)) {
                val rim = ((14 * density).toInt()..(16 * density).toInt()).minOf { step ->
                    pixels[centre + dx * step, y + dy * step].luminance()
                }
                assertWithMessage("rim in quadrant $dx, $dy").that(rim).isLessThan(paper - INKED)
            }
        }

        fun assertClearTrack() {
            val beside = (8 * density).toInt()
            val ribbon = pixels[centre - beside, y]
            val groove = pixels[centre + beside, y].luminance()
            assertWithMessage("oxblood ribbon inside the rim").that(ribbon.red - ribbon.blue).isGreaterThan(0.15f)
            assertWithMessage("groove distinct from ribbon").that(groove).isGreaterThan(ribbon.luminance() + INKED)
            assertWithMessage("groove distinct from paper").that(groove).isLessThan(paper - 0.1f)
        }

        fun line(direction: Int) = pixels[centre, y + direction * (8 * density).toInt()].luminance()
    }

    private fun player(): PlayerUiState {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val key = BookKey("profile", "item")
        val plan = EditionPlan(key, "gen", "fingerprint", "The Night Orchard", "Elin Ward", null, listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters))
        return PlayerStates.player(plan, null, null, LivePlayback(key = key, plan = plan, positionMs = 40 * MINUTE))
    }

    private companion object {
        const val MINUTE = 60_000L
        /** Where the position stands along chapter 2: 15 of its 25 minutes. */
        const val FILLED_AT = 0.6f
        const val PLAIN = 0.02f
        /** How much darker than the paper the ink of the line is. */
        const val INKED = 0.2f
        /** Outside the resting glass, which reaches 22 dp, and across the rim of the lifted one. */
        val HELD_RIM = 25..29
        const val DIAGONAL = 1.4142f
        /** About 120 ms of frames. The lift takes 80 ms and a few frames to start. */
        const val LIFT_FRAMES = 8
        /** Red over blue of the accent (#833828) is about 0.36; the ink's is under 0.1. */
        const val OXBLOOD = 0.25f
    }
}
