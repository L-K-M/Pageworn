package ch.lkmc.pageworn.ui.player

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.core.BookKey
import ch.lkmc.pageworn.core.timeline.BookTimeline
import ch.lkmc.pageworn.core.timeline.ChapterOrigin
import ch.lkmc.pageworn.core.timeline.ChapterSpan
import ch.lkmc.pageworn.playback.EditionPlan
import ch.lkmc.pageworn.playback.LivePlayback
import ch.lkmc.pageworn.ui.state.PlayerStates
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertThat
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A drag on either scale offers the place it left, and the offer takes the position back. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w360dp-h800dp-xhdpi")
class ScrubberUndoTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun aChapterDragOffersThePlaceItLeft() {
        val seeks = mutableListOf<Long>()
        show(seeks)

        drag("Chapter position")
        compose.onNodeWithContentDescription("Undo position change").assertExists().performClick()

        assertThat(seeks).hasSize(2)
        assertThat(seeks.first()).isNotEqualTo(PLACE)
        assertThat(seeks.last()).isEqualTo(PLACE)
    }

    @Test
    fun aBookDragOffersThePlaceItLeft() {
        val seeks = mutableListOf<Long>()
        show(seeks)

        drag("Book position")
        compose.onNodeWithContentDescription("Undo position change").assertExists().performClick()

        assertThat(seeks).hasSize(2)
        assertThat(seeks.first()).isNotEqualTo(PLACE)
        assertThat(seeks.last()).isEqualTo(PLACE)
    }

    @Test
    fun theOfferIsGoneOnceItIsTaken() {
        show()

        drag("Chapter position")
        compose.onNodeWithContentDescription("Undo position change").performClick()

        compose.onNodeWithContentDescription("Undo position change").assertDoesNotExist()
    }

    @Test
    fun aSecondDragOffersThePlaceThatOneLeft() {
        val seeks = mutableListOf<Long>()
        show(seeks)

        drag("Chapter position")
        val first = seeks.last()
        drag("Chapter position", by = -40.dp)
        compose.onNodeWithContentDescription("Undo position change").performClick()

        assertThat(seeks).hasSize(3)
        assertThat(seeks.last()).isEqualTo(first)
    }

    @Test
    fun aDragThatEndsWhereTheLastOneLeftOffersNothing() {
        show()

        drag("Chapter position")
        // From the bar beside the thumb, past the place the first drag left and back to it.
        compose.onNodeWithContentDescription("Chapter position").performTouchInput {
            down(center - Offset(40.dp.toPx(), 0f))
            moveTo(center + Offset(60.dp.toPx(), 0f))
            moveTo(center + Offset(40.dp.toPx(), 0f))
            up()
        }

        compose.onNodeWithContentDescription("Undo position change").assertDoesNotExist()
    }

    @Test
    fun nothingIsOfferedBeforeADrag() {
        show()

        compose.onNodeWithContentDescription("Undo position change").assertDoesNotExist()
    }

    /** Sweeps the named scale [by] from where a finger lands on it. */
    private fun drag(name: String, by: Dp = 40.dp) {
        compose.onNodeWithContentDescription(name).performTouchInput {
            down(center)
            moveTo(center.copy(x = center.x + by.toPx()))
            up()
        }
    }

    /** The player moves to each seek, as it does when a seek lands, so a later drag starts from there. */
    private fun show(seeks: MutableList<Long> = mutableListOf()) {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val key = BookKey("profile", "item")
        val plan = EditionPlan(key, "gen", "fingerprint", "The Night Orchard", "Elin Ward", null, listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters))
        compose.setContent {
            var state by remember { mutableStateOf(PlayerStates.player(plan, null, null, LivePlayback(key = key, plan = plan, positionMs = PLACE))) }
            PagewornTheme {
                PlayerScrubbers(state, onSeekTo = { seeks += it; state = state.copy(positionMs = it) })
            }
        }
    }

    private companion object {
        const val MINUTE = 60_000L
        /** Inside chapter 2, which runs from 25 to 50 minutes. */
        const val PLACE = 40 * MINUTE
    }
}
