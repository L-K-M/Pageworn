package ch.lkmc.pageworn.ui.player

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import ch.lkmc.pageworn.core.BookKey
import ch.lkmc.pageworn.core.timeline.BookTimeline
import ch.lkmc.pageworn.core.timeline.ChapterOrigin
import ch.lkmc.pageworn.core.timeline.ChapterSpan
import ch.lkmc.pageworn.playback.EditionPlan
import ch.lkmc.pageworn.playback.LivePlayback
import ch.lkmc.pageworn.ui.model.PlayerUiState
import ch.lkmc.pageworn.ui.state.PlayerStates
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertThat
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * The player's page: the cover takes the height the rest leaves, so a long title shrinks the art
 * before the deck of keys leaves the window, and large type scrolls to the deck.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
// Text measures as it does on a phone only with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PlayerLayoutTest {
    @get:Rule
    val compose = createComposeRule()

    private val shown = mutableStateOf(player("Small Hours"))

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun aPhoneShowsALargeCoverWithTheWholeDeckInView() {
        show(LONG_TITLE)

        assertThat(coverSide()).isGreaterThan(200.dp)
        val collapse = compose.onNodeWithContentDescription("Collapse player").getUnclippedBoundsInRoot()
        assertThat(compose.onNodeWithTag(PLAYER_COVER_TAG, useUnmergedTree = true).getUnclippedBoundsInRoot().top).isAtLeast(collapse.bottom)
        assertDeckInView()
    }

    @Test
    @Config(qualifiers = "w360dp-h720dp-xhdpi")
    fun aLongerTitleTakesItsLinesFromTheCover() {
        show("Small Hours")
        val short = coverSide()

        show(LONG_TITLE)

        assertThat(coverSide()).isLessThan(short)
        assertDeckInView()
    }

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun theCollapseMarkStandsOnTheScalesLeftEdge() = assertCollapseMarkOnScales()

    @Test
    @Config(qualifiers = "w731dp-h758dp-xhdpi")
    fun theCollapseMarkStandsOnTheScalesLeftEdgeInAWideWindow() = assertCollapseMarkOnScales()

    @Test
    @Config(qualifiers = "w411dp-h914dp-xxhdpi")
    fun largeTypeKeepsTheSmallestCoverAndScrollsToTheDeck() {
        fontScale = 2f
        show(LONG_TITLE)

        assertThat(coverSide().value).isWithin(PIXEL).of(112f)
        compose.onNode(hasText("Sleep") and hasClickAction()).performScrollTo().assertIsDisplayed()
    }

    private var composed = false
    private var fontScale = 1f

    private fun show(title: String) {
        shown.value = player(title)
        if (!composed) {
            composed = true
            compose.setContent {
                // The test's activity is already running, so the type size comes in with the density.
                CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                    PagewornTheme { PlayerScreen(shown.value, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}) }
                }
            }
        }
        compose.waitForIdle()
    }

    private fun coverSide(): Dp = compose.onNodeWithTag(PLAYER_COVER_TAG, useUnmergedTree = true).getUnclippedBoundsInRoot().width

    /** The mark's left edge and the left end of the bars and their times are one line. */
    private fun assertCollapseMarkOnScales() {
        show(LONG_TITLE)

        val mark = compose.onNodeWithContentDescription("Collapse player", useUnmergedTree = true).getUnclippedBoundsInRoot()
        val elapsed = compose.onNode(hasText("0:00")).getUnclippedBoundsInRoot()
        assertThat(mark.left.value).isWithin(PIXEL).of(elapsed.left.value)
    }

    private fun assertDeckInView() {
        val bottom = compose.onRoot().getUnclippedBoundsInRoot().bottom
        for (utility in listOf("Speed", "Chapters", "Sleep")) {
            assertThat(compose.onNode(hasText(utility) and hasClickAction()).getUnclippedBoundsInRoot().bottom).isAtMost(bottom)
        }
    }

    private fun player(title: String): PlayerUiState {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val plan = EditionPlan(
            BookKey("profile", "item"), "gen", "fingerprint", title, "Elin Ward", null,
            listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters),
        )
        return PlayerStates.player(plan, null, null, LivePlayback())
    }

    private companion object {
        const val MINUTE = 60_000L
        /** Bounds come back from pixels, so a size in dp is good to within one. */
        const val PIXEL = 0.5f
        const val LONG_TITLE = "The Lighthouse Keeper's Almanac of Small Weathers and Long Evenings"
    }
}
