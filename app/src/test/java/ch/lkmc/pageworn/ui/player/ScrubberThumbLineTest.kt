package ch.lkmc.pageworn.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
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

/** The rim and the hairline are visible, with the ribbon and groove readable through the glass. */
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
        val matcher = SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress) and hasContentDescription("Chapter position")
        return Bar(compose.onNode(matcher).captureToImage().toPixelMap(), compose.density.density)
    }

    /** The bar inside a capture of its slider: its two ends on the centre line and its paper. */
    private class Bar(val pixels: PixelMap, val density: Float) {
        val y = pixels.height / 2
        val paper = pixels[0, y].luminance()
        private val inked = (0 until pixels.width).filter { abs(pixels[it, y].luminance() - paper) > PLAIN }
        private val start = inked.first()
        private val length = inked.last() - inked.first()

        private val centre = start + (length * FILLED_AT).toInt()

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
    }
}
