package ch.lkmc.pageworn.ui.player

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.InputModeManager
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.core.BookKey
import ch.lkmc.pageworn.core.skip.SkipDirection
import ch.lkmc.pageworn.core.skip.SkipLengths
import ch.lkmc.pageworn.core.skip.label
import ch.lkmc.pageworn.core.timeline.BookTimeline
import ch.lkmc.pageworn.core.timeline.ChapterOrigin
import ch.lkmc.pageworn.core.timeline.ChapterSpan
import ch.lkmc.pageworn.data.SleepSettings
import ch.lkmc.pageworn.playback.EditionPlan
import ch.lkmc.pageworn.playback.LivePlayback
import ch.lkmc.pageworn.playback.SleepState
import ch.lkmc.pageworn.ui.model.PlayerUiState
import ch.lkmc.pageworn.ui.state.PlayerStates
import ch.lkmc.pageworn.ui.theme.LocalHighContrast
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertWithMessage
import java.io.File
import kotlin.math.roundToInt
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * The foot of the player's page: the page ends in round corners and its edges on the cloth of
 * the binding, the keys stand on that cloth, and the utilities are stamped in gilt on it. The gilt labels and
 * the pale sleep countdown keep the contrast the specification asks of text over a textured
 * ground, measured on the drawn composite rather than on the palette.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
// The paper's grain, the cloth and the edges only draw with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PlayerBindingTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun theKeysAndTheUtilitiesStandOnTheClothUnderThePagesRoundFoot() {
        show()

        val page = compose.onRoot().captureToImage().toPixelMap()
        val back = compose.onNodeWithContentDescription(SkipDirection.BACK.label(SkipLengths().back)).getUnclippedBoundsInRoot()
        val speed = compose.onNode(hasText("Speed") and hasClickAction()).getUnclippedBoundsInRoot()
        // Beside the skip key, where its shadow does not fall, and in the corner of the Speed utility.
        assertWithMessage("cloth beside the keys").that(brightness(page, back.left - BESIDE, back.top + 2.dp)).isLessThan(CLOTH)
        assertWithMessage("cloth under the utilities").that(brightness(page, speed.left + CORNER, speed.top + CORNER)).isLessThan(CLOTH)

        // Walking up from the keys, the cloth ends at the page's edges: higher at the side of the
        // window than in its middle, where the page's round corner lets the cloth show around it.
        fun clothUp(x: Dp): Int {
            var rise = 0
            while (rise < RISE_MOST && brightness(page, x, back.top - (rise + 1).dp) < EDGE) rise++
            return rise
        }
        // Between the back key and the taller Play key, clear of both.
        val middle = clothUp(back.right + BETWEEN_KEYS)
        val side = clothUp(SIDE)
        assertWithMessage("dp of cloth above the keys before the page's edges").that(middle).isIn(KEYS_CLEAR_LEAST..KEYS_CLEAR_MOST)
        assertWithMessage("dp the cloth reaches higher at the page's corner").that(side - middle).isAtLeast(CORNER_RISE)
    }

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun theGiltLabelsAndTheCountdownKeepTheirContrastOnTheCloth() {
        show(sleep = true)

        val page = compose.onRoot().captureToImage().toPixelMap()
        for (label in listOf("Speed", "Chapters", "Sleep", COUNTDOWN)) {
            val text = compose.onNode(hasText(label), useUnmergedTree = true).getUnclippedBoundsInRoot()
            // The cloth as it is drawn beside the label, and the label's own strokes at their lightest.
            val cloth = brightness(page, text.left - BESIDE, text.top + 2.dp)
            val ink = lightness(page, text)
            assertWithMessage("the cloth under $label").that(cloth).isLessThan(CLOTH)
            assertWithMessage("contrast of $label on the cloth").that(contrast(ink, cloth)).isAtLeast(AA_CONTRAST)
        }
    }

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun theUtilitiesAreStampedInGoldAndInPaleInkInHighContrast() {
        show()
        val gilt = strokes(compose.onRoot().captureToImage().toPixelMap())
        assertWithMessage("red over blue of the gilt labels").that(gilt.red - gilt.blue).isGreaterThan(GOLD_WARMTH)

        highContrast = true
        compose.waitForIdle()
        val ink = strokes(compose.onRoot().captureToImage().toPixelMap())
        assertWithMessage("red over blue of the labels in high contrast").that(ink.red - ink.blue).isLessThan(PALE_WARMTH)
        assertWithMessage("the labels' ink in high contrast").that(ink.luminance()).isGreaterThan(gilt.luminance())
    }

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun aFocusedUtilityIsRingedInPaleInkOnTheCloth() {
        // As with a keyboard or a d-pad: in touch mode a button takes no focus.
        show(keyboard = true)
        val speed = compose.onNode(hasText("Speed") and hasClickAction())
        val bounds = speed.getUnclippedBoundsInRoot()
        // Midway along the utility's upper edge, where its ring runs and nothing else is drawn.
        fun edge() = brightness(compose.onRoot().captureToImage().toPixelMap(), (bounds.left + bounds.right) / 2, bounds.top + RING_INSET)
        val cloth = edge()
        assertWithMessage("cloth at the utility's edge before focus").that(cloth).isLessThan(CLOTH)

        speed.requestFocus()
        compose.waitForIdle()
        speed.assertIsFocused()

        assertWithMessage("contrast of the focus ring on the cloth").that(contrast(edge(), cloth)).isAtLeast(FOCUS_CONTRAST)
    }

    /** Read as the page composes, so a test can turn high contrast on under a page it has shown. */
    private var highContrast by mutableStateOf(false)

    private fun show(sleep: Boolean = false, keyboard: Boolean = false) {
        compose.setContent {
            PagewornTheme {
                val input = if (keyboard) KeyboardInput else LocalInputModeManager.current
                CompositionLocalProvider(LocalHighContrast provides highContrast, LocalInputModeManager provides input) {
                    PlayerScreen(player(sleep), {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {})
                }
            }
        }
        compose.waitForIdle()
    }

    /** The mean colour of the cores of the three utilities' label strokes. */
    private fun strokes(page: PixelMap): Color {
        val cores = listOf("Speed", "Chapters", "Sleep").flatMap { label -> cores(page, compose.onNode(hasText(label), useUnmergedTree = true).getUnclippedBoundsInRoot()) }
        return Color(cores.map { it.red }.average().toFloat(), cores.map { it.green }.average().toFloat(), cores.map { it.blue }.average().toFloat())
    }

    private fun cores(page: PixelMap, bounds: DpRect): List<Color> {
        val density = compose.density.density
        val pixels = buildList {
            for (x in (bounds.left.value * density).roundToInt()..(bounds.right.value * density).roundToInt()) {
                for (y in (bounds.top.value * density).roundToInt()..(bounds.bottom.value * density).roundToInt()) add(page[x, y])
            }
        }.sortedBy { it.luminance() }
        return pixels.drop((pixels.size * (1 - STROKE_SHARE)).roundToInt().coerceAtMost(pixels.lastIndex))
    }

    /** The mean luminance of a small block, so that the grain of a surface stays out of the reading. */
    private fun brightness(page: PixelMap, x: Dp, y: Dp): Float {
        val density = compose.density.density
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

    /** The lightest pixels of the text in [bounds]: its strokes at full ink, without the antialiased edge. */
    private fun lightness(page: PixelMap, bounds: DpRect): Float {
        val density = compose.density.density
        val from = (bounds.left.value * density).roundToInt().coerceIn(0, page.width - 1)
        val to = (bounds.right.value * density).roundToInt().coerceIn(0, page.width - 1)
        val top = (bounds.top.value * density).roundToInt().coerceIn(0, page.height - 1)
        val bottom = (bounds.bottom.value * density).roundToInt().coerceIn(0, page.height - 1)
        val strokes = buildList {
            for (x in from..to) for (y in top..bottom) add(page[x, y].luminance())
        }.sorted()
        val cores = strokes.drop((strokes.size * (1 - STROKE_SHARE)).roundToInt().coerceAtMost(strokes.lastIndex))
        return cores.average().toFloat()
    }

    private fun contrast(ink: Float, ground: Float): Float = (maxOf(ink, ground) + LUMINANCE_OFFSET) / (minOf(ink, ground) + LUMINANCE_OFFSET)

    private fun player(sleep: Boolean): PlayerUiState {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val plan = EditionPlan(
            BookKey("profile", "item"), "gen", "fingerprint", "Small Hours", "Elin Ward", null,
            listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters),
        )
        val live = if (sleep) LivePlayback(key = plan.key, sleep = SleepState.Timed(30, 0), sleepRemainingMs = 17 * MINUTE + 23_000) else LivePlayback()
        return PlayerStates.player(plan, null, null, live, SleepSettings())
    }

    /** Keyboard or d-pad input, under which buttons take focus. */
    @OptIn(ExperimentalComposeUiApi::class)
    private object KeyboardInput : InputModeManager {
        override val inputMode = InputMode.Keyboard

        override fun requestInputMode(inputMode: InputMode) = inputMode == InputMode.Keyboard
    }

    private companion object {
        const val MINUTE = 60_000L
        const val COUNTDOWN = "17:23"
        /** Half the block each reading averages, in pixels. */
        const val BLOCK = 3
        /** How far beside a key or a label a reading stands, and how far into a utility's corner. */
        val BESIDE = 6.dp
        val CORNER = 2.dp
        /** Luminance of the cloth with its grain, and above it of the page's edges at their darkest. */
        const val CLOTH = 0.08f
        const val EDGE = 0.3f
        /** The page's edges stand this far above the top of the back key's target, in dp. */
        const val KEYS_CLEAR_LEAST = 6
        const val KEYS_CLEAR_MOST = 48
        val BETWEEN_KEYS = 12.dp
        const val RISE_MOST = 80
        /** Near the window's side, the page's 24 dp corner has turned about 14 dp up from its foot. */
        val SIDE = 2.dp
        const val CORNER_RISE = 10
        /** The share of a label's pixels counted as the cores of its strokes rather than their antialiased edge. */
        const val STROKE_SHARE = 0.03f
        const val LUMINANCE_OFFSET = 0.05f
        /** The least contrast of normal text (docs/02-interface.md, Accessibility and acceptance). */
        const val AA_CONTRAST = 4.5f
        /** The least contrast of a focus indicator, from the same section. */
        const val FOCUS_CONTRAST = 3f
        /** Inside the 2 dp focus ring, so the reading's block falls mostly on it. */
        val RING_INSET = 1.dp
        /** Red over blue of the gilt (#DDBB7C) is about 0.38, of the pale ink (#F3EBD9) under 0.1. */
        const val GOLD_WARMTH = 0.25f
        const val PALE_WARMTH = 0.12f
    }
}
