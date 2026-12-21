package ch.lkmc.pageworn.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.core.BookKey
import ch.lkmc.pageworn.core.timeline.BookTimeline
import ch.lkmc.pageworn.core.timeline.ChapterOrigin
import ch.lkmc.pageworn.core.timeline.ChapterSpan
import ch.lkmc.pageworn.playback.EditionPlan
import ch.lkmc.pageworn.playback.LivePlayback
import ch.lkmc.pageworn.ui.model.PlayerUiState
import ch.lkmc.pageworn.ui.state.PlayerStates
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
 * The chapter's dragger is transparent: a line through the position, standing clear of the bar
 * above and below it, is all that shows where the position is.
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

        assertWithMessage("the line above the bar").that(bar.above(FILLED_AT)).isLessThan(bar.paper - INKED)
        assertWithMessage("the line below the bar").that(bar.below(FILLED_AT)).isLessThan(bar.paper - INKED)
    }

    @Test
    fun nothingButTheLineShowsAroundIt() {
        val bar = show()

        assertWithMessage("clear paper beside the line, above the bar").that(abs(bar.above(FILLED_AT, BESIDE) - bar.paper)).isLessThan(PLAIN)
        assertWithMessage("clear paper beside the line, below the bar").that(abs(bar.below(FILLED_AT, BESIDE) - bar.paper)).isLessThan(PLAIN)
    }

    /** The chapter bar at 15 of chapter 2's 25 minutes, on flat paper so only the bar varies. */
    private fun show(): Bar {
        compose.setContent {
            PagewornTheme {
                Box(Modifier.background(PagewornTheme.colors.paper).padding(horizontal = 20.dp)) {
                    PlayerScrubbers(player(), onSeekTo = {})
                }
            }
        }
        val matcher = SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress) and hasContentDescription("Chapter position")
        return Bar(compose.onNode(matcher).captureToImage().toPixelMap())
    }

    /** The bar inside a capture of its slider: its two ends on the centre line and its paper. */
    private class Bar(val pixels: PixelMap) {
        val y = pixels.height / 2
        val paper = pixels[0, y].luminance()
        private val inked = (0 until pixels.width).filter { abs(pixels[it, y].luminance() - paper) > PLAIN }
        private val start = inked.first()
        private val length = inked.last() - inked.first()

        private fun x(fraction: Float, beside: Float = 0f) = start + (length * fraction).toInt() + beside.toInt()

        /** The paper above the bar, [CLEAR] of it, at [fraction] along the bar and [beside] pixels over. */
        fun above(fraction: Float, beside: Float = 0f): Float = pixels[x(fraction, beside), y - CLEAR].luminance()

        /** The paper below the bar, [CLEAR] of it, at [fraction] along the bar and [beside] pixels over. */
        fun below(fraction: Float, beside: Float = 0f): Float = pixels[x(fraction, beside), y + CLEAR].luminance()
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
        /** Pixels clear of the bar on either side of its centre line; the line is 32 dp tall. */
        const val CLEAR = 24
        /** Far enough along to clear the line, close enough to stay on the bar's own column. */
        const val BESIDE = 20f
        const val PLAIN = 0.02f
        /** How much darker than the paper the ink of the line is. */
        const val INKED = 0.2f
    }
}
