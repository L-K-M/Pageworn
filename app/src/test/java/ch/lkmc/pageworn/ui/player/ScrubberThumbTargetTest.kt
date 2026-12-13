package ch.lkmc.pageworn.ui.player

import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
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

/** Each scrubber's thumb keeps a 48 dp square bounds node around its small visible disc. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w360dp-h800dp-xhdpi")
class ScrubberThumbTargetTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun theThumbKeepsAFortyEightDpSquare() {
        show()

        listOf("chapterScrubberThumb", "bookScrubberThumb").forEach { tag ->
            compose.onNodeWithTag(tag, useUnmergedTree = true)
                .assertWidthIsAtLeast(THUMB_TARGET)
                .assertHeightIsAtLeast(THUMB_TARGET)
        }
    }

    @Test
    fun tapsThirtyDpAboveAndBelowTheChapterBarSeekWithinTheChapter() {
        val seeks = mutableListOf<Long>()
        show { seeks += it }

        val chapter = compose.onNodeWithContentDescription("Chapter position")
        chapter.performTouchInput { click(center.copy(y = center.y + 30.dp.toPx())) }
        chapter.performTouchInput { click(center.copy(x = width * 0.75f, y = center.y - 30.dp.toPx())) }

        assertThat(seeks).hasSize(2)
        assertThat(seeks.first()).isWithin(100L).of(25 * MINUTE / 2)
        assertThat(seeks.last()).isIn(18 * MINUTE..20 * MINUTE)
    }

    private fun show(onSeekTo: (Long) -> Unit = {}) {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val plan = EditionPlan(
            BookKey("profile", "item"), "gen", "fingerprint", "The Night Orchard", "Elin Ward", null,
            listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters),
        )
        val state = PlayerStates.player(plan, null, null, LivePlayback())
        compose.setContent {
            PagewornTheme {
                PlayerScrubbers(state, onSeekTo = onSeekTo)
            }
        }
    }

    private companion object {
        const val MINUTE = 60_000L
        val THUMB_TARGET = 48.dp
    }
}
