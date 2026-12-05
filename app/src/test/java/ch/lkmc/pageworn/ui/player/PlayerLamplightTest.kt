package ch.lkmc.pageworn.ui.player

import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.Dp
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
import kotlin.math.roundToInt
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * The pool of lamplight behind the cover: it lights the paper around the art, reaches across the
 * content column in a wide window, and has faded back into the page before the page's own edges
 * and above and below the cover, where the page would clip it.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
// The paper's texture and the gradient only draw with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PlayerLamplightTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun theLightLiesBehindTheCoverOnAPhone() = assertPool(far = null)

    @Test
    @Config(qualifiers = "w731dp-h758dp-xhdpi")
    fun theLightReachesAcrossTheColumnInAWideWindow() = assertPool(far = FAR)

    /**
     * Renders the player and reads the paper beside the cover, and [far] dp beyond it in a wide
     * window, against the page's own paper at its far edge.
     */
    private fun assertPool(far: Dp?) {
        compose.setContent { PagewornTheme { PlayerScreen(player(), {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}) } }
        compose.waitForIdle()

        val page = compose.onRoot().captureToImage().toPixelMap()
        val cover = compose.onNodeWithTag(PLAYER_COVER_TAG, useUnmergedTree = true).getUnclippedBoundsInRoot()
        val side = cover.right - cover.left
        val middle = cover.top + side / 2
        val density = compose.density.density
        // The paper's grain moves single pixels about, so each reading averages a small block.
        fun at(x: Dp, y: Dp): Float {
            val px = (x.value * density).roundToInt()
            val py = (y.value * density).roundToInt()
            var sum = 0f
            var count = 0
            for (dx in -BLOCK..BLOCK) for (dy in -BLOCK..BLOCK) {
                sum += page[(px + dx).coerceIn(0, page.width - 1), (py + dy).coerceIn(0, page.height - 1)].luminance()
                count++
            }
            return sum / count
        }
        // The page's own paper, at its far edge: the light never reaches it.
        val plain = at(1.dp, middle)

        for ((name, x) in listOf("left" to cover.left - BESIDE, "right" to cover.right + BESIDE)) {
            assertWithMessage("paper $BESIDE dp $name of the cover").that(at(x, middle) - plain).isGreaterThan(LIT)
        }
        if (far != null) {
            for ((name, x) in listOf("left" to cover.left - far, "right" to cover.right + far)) {
                assertWithMessage("paper $far dp $name of the cover").that(at(x, middle) - plain).isGreaterThan(FAR_LIT)
            }
        }
        // Above the cover's own shadow, and under its ribbon, where the title has not begun.
        val centre = cover.left + side / 2
        for ((name, x, y) in listOf(
            Triple("above", centre, cover.top - ABOVE),
            Triple("below", cover.left + side * 0.4f, cover.bottom + BELOW),
        )) {
            assertWithMessage("paper $name the cover").that(abs(at(x, y) - plain)).isLessThan(PLAIN)
        }
        for ((name, x) in listOf("left" to 1.dp, "right" to cover.left + cover.right - 1.dp)) {
            assertWithMessage("paper at the page's $name edge").that(abs(at(x, middle) - plain)).isLessThan(PLAIN)
        }
    }

    private fun player(): PlayerUiState {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val plan = EditionPlan(
            BookKey("profile", "item"), "gen", "fingerprint", "Small Hours", "Elin Ward", null,
            listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters),
        )
        return PlayerStates.player(plan, null, null, LivePlayback())
    }

    private companion object {
        const val MINUTE = 60_000L
        /** How far outside the art the light must show, clear of its shadow, and how far a wide window carries it. */
        val BESIDE = 30.dp
        val FAR = 100.dp
        /** Above the cover's own shadow, and under its box before the title's first line. */
        val ABOVE = 20.dp
        val BELOW = 6.dp
        /** Half the block each reading averages, in pixels. */
        const val BLOCK = 3
        /** The paper's grain moves a block's luminance by about half of this. */
        const val PLAIN = 0.025f
        /** The light beside the cover, and at [FAR] in a wide window, as a share of the paper's luminance. */
        const val LIT = 0.02f
        const val FAR_LIT = 0.015f
    }
}
