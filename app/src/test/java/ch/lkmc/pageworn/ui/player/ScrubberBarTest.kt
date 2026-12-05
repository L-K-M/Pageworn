package ch.lkmc.pageworn.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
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
import ch.lkmc.pageworn.ui.theme.LocalHighContrast
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertWithMessage
import java.io.File
import kotlin.math.abs
import kotlin.math.sqrt
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * The scales are grooves pressed into the paper, shaded along their upper wall, and the chapter's
 * is filled with a length of the woven oxblood ribbon. High contrast draws both flat.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w360dp-h800dp-xxhdpi")
// The ribbon's strip and the groove's shading only draw with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ScrubberBarTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun theChapterBarIsFilledWithTheWovenRibbon() {
        val bar = show(highContrast = false)

        val fill = bar.centreLine(FILLED_FROM, FILLED_TO)
        assertWithMessage("the fill is oxblood").that(fill.map { it.red - it.blue }.average()).isGreaterThan(OXBLOOD_WARMTH)
        assertWithMessage("the fill is dark against the paper").that(fill.map { it.luminance() }.average()).isLessThan(DARK_FILL)
        assertWithMessage("the ribs of the weave along the fill").that(spread(fill)).isGreaterThan(WOVEN)
    }

    @Test
    fun theGrooveIsShadedAlongItsUpperWall() {
        val bar = show(highContrast = false)

        val (upper, lower) = bar.walls(UNFILLED_AT)
        assertWithMessage("the groove under the paper's level").that(lower).isLessThan(bar.paper)
        assertWithMessage("the upper wall, in shadow, against the lower").that(lower - upper).isGreaterThan(SHADED)
    }

    @Test
    fun highContrastFillsTheChapterBarFlatAndDropsTheShadow() {
        val bar = show(highContrast = true)

        val fill = bar.centreLine(FILLED_FROM, FILLED_TO)
        assertWithMessage("a flat fill").that(spread(fill)).isLessThan(FLAT)
        val (upper, lower) = bar.walls(UNFILLED_AT)
        assertWithMessage("a groove without its shadow").that(abs(lower - upper).toDouble()).isLessThan(FLAT)
    }

    /** The chapter bar at 15 of chapter 2's 25 minutes, on flat paper so only the bar varies. */
    private fun show(highContrast: Boolean): Bar {
        compose.setContent {
            PagewornTheme {
                CompositionLocalProvider(LocalHighContrast provides highContrast) {
                    Box(Modifier.background(PagewornTheme.colors.paper).padding(horizontal = 20.dp)) {
                        PlayerScrubbers(player(), onSeekTo = {})
                    }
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

        private fun x(fraction: Float) = start + (length * fraction).toInt()

        fun centreLine(from: Float, to: Float): List<Color> = (x(from) until x(to)).map { pixels[it, y] }

        /** The groove's luminance one pixel inside its upper and its lower edge, at [fraction] along it. */
        fun walls(fraction: Float): Pair<Float, Float> {
            val column = x(fraction)
            val rows = (0 until pixels.height).filter { abs(pixels[column, it].luminance() - paper) > PLAIN }
            return pixels[column, rows.first() + 1].luminance() to pixels[column, rows.last() - 1].luminance()
        }
    }

    private fun spread(colors: List<Color>): Double {
        val values = colors.map { it.luminance().toDouble() }
        val mean = values.average()
        return sqrt(values.sumOf { (it - mean) * (it - mean) } / values.size)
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
        /** Clear of the bar's round start and of the thumb at 60% of the chapter. */
        const val FILLED_FROM = 0.1f
        const val FILLED_TO = 0.45f
        /** Clear of the thumb, and of the remaining time that rises into the slider under the bar's end. */
        const val UNFILLED_AT = 0.75f
        const val PLAIN = 0.02f
        /** Red over blue of the oxblood ribbon (#7A2E23) is about 0.34; paper's is under 0.1. */
        const val OXBLOOD_WARMTH = 0.25
        const val DARK_FILL = 0.12
        /** The standard deviation of luminance along the fill: the weave's ribs, or none. */
        const val WOVEN = 0.008
        const val FLAT = 0.002
        /** How much darker the shaded upper wall is than the lower. */
        const val SHADED = 0.03f
    }
}
