package ch.lkmc.pageworn.ui.player

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.createComposeRule
import ch.lkmc.pageworn.core.BookKey
import ch.lkmc.pageworn.core.skip.SkipLength
import ch.lkmc.pageworn.core.skip.SkipLengths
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

/** The scrubbers' skip actions, for TalkBack and switch access, skip as far as the keys do. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ScrubberSkipActionsTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun theSkipActionsAreNamedForAndMoveByTheChosenLengths() {
        val seeks = mutableListOf<Long>()
        compose.setContent { PagewornTheme { PlayerScrubbers(player(SkipLengths(back = SkipLength.TEN, forward = SkipLength.SIXTY)), onSeekTo = { seeks += it }) } }

        val bar = compose.onNode(SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress) and hasContentDescription("Chapter position"))
        val actions = bar.fetchSemanticsNode().config[SemanticsActions.CustomActions]
        assertThat(actions.map { it.label }).containsExactly("Back 10 seconds", "Forward 60 seconds").inOrder()

        compose.runOnUiThread { actions.forEach { it.action() } }
        assertThat(seeks).containsExactly(PLACE - 10_000, PLACE + 60_000).inOrder()
    }

    /** At 40 minutes, inside chapter 2 of 25 to 50 minutes, so both skips stay in the chapter. */
    private fun player(skip: SkipLengths) = run {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val key = BookKey("profile", "item")
        val plan = EditionPlan(key, "gen", "fingerprint", "The Night Orchard", "Elin Ward", null, listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters))
        PlayerStates.player(plan, null, null, LivePlayback(key = key, plan = plan, positionMs = PLACE), skip = skip)
    }

    private companion object {
        const val MINUTE = 60_000L
        const val PLACE = 40 * MINUTE
    }
}
