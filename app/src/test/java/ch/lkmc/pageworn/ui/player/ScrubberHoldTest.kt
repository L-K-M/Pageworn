package ch.lkmc.pageworn.ui.player

import android.view.View
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.toComposeRect
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.LayoutDirection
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
import com.google.common.truth.Truth.assertThat
import com.google.common.truth.Truth.assertWithMessage
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * A finger has hold of a thumb from the moment it lands on it. The thumb keeps its place under the
 * finger and follows it without waiting for the touch slop, and only a move changes the position.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w360dp-h800dp-xhdpi")
class ScrubberHoldTest {
    @get:Rule
    val compose = createComposeRule()

    private val seeks = mutableListOf<Long>()
    private val page = ScrollState(0)
    private var player by mutableStateOf(at(PLACE))
    private lateinit var view: View

    @Test
    fun theThumbFollowsAMoveShorterThanTheTouchSlop() {
        show()

        touch(CHAPTER) { down(it); moveBy(Offset(6.dp.toPx(), 0f)) }
        assertThat(value(CHAPTER)).isEqualTo("15:20 of 25:00")

        touch(CHAPTER) { up() }
        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(6))
    }

    @Test
    fun aThumbHeldByItsRimDoesNotJumpToTheFinger() {
        show()

        touch(CHAPTER) {
            down(it + Offset(18.dp.toPx(), 0f))
            moveBy(Offset(30.dp.toPx(), 0f))
            up()
        }

        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(30))
    }

    @Test
    fun aPressThatMovesNothingLeavesThePosition() {
        show()

        touch(CHAPTER) { down(it + Offset(18.dp.toPx(), 0f)); up() }

        assertThat(seeks).isEmpty()
        assertThat(value(CHAPTER)).isEqualTo("15:00 of 25:00")
        compose.onNodeWithContentDescription(UNDO).assertDoesNotExist()
    }

    @Test
    fun aFingerThatOnlyRollsALittleLeavesThePosition() {
        show()

        touch(BOOK) {
            down(it)
            moveBy(Offset(1.5.dp.toPx(), 0f))
            moveBy(Offset(-3.dp.toPx(), 0f))
            up()
        }

        assertThat(seeks).isEmpty()
        compose.onNodeWithContentDescription(UNDO).assertDoesNotExist()
    }

    @Test
    fun aThumbPutBackWhereItWasTakenLeavesThePosition() {
        show()

        touch(CHAPTER) { down(it); moveBy(Offset(30.dp.toPx(), 0f)) }
        player = at(PLACE + 5_000)
        touch(CHAPTER) { moveBy(Offset(-29.dp.toPx(), 0f)) }
        assertThat(value(CHAPTER)).isEqualTo("15:00 of 25:00")

        touch(CHAPTER) { up() }
        assertThat(seeks).isEmpty()
        assertThat(value(CHAPTER)).isEqualTo("15:05 of 25:00")
    }

    @Test
    fun theBookThumbIsHeldTheSameWay() {
        show()

        touch(BOOK) { down(it + Offset(18.dp.toPx(), 0f)); moveBy(Offset(4.dp.toPx(), 0f)); up() }

        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(4, BOOK_MS_PER_DP))
    }

    @Test
    fun aRightToLeftBarFollowsTheFingerToo() {
        show(LayoutDirection.Rtl)

        touch(CHAPTER) { down(it); moveBy(Offset(-4.dp.toPx(), 0f)); up() }

        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(4))
    }

    @Test
    fun aFingerPastTheEndPicksTheThumbUpWhereItLeftIt() {
        show()

        // The thumb stands 180 dp along a bar of 300 dp, so this overshoots its end by 40 dp.
        touch(CHAPTER) { down(it); moveBy(Offset(160.dp.toPx(), 0f)) }
        assertThat(value(CHAPTER)).isEqualTo("25:00 of 25:00")

        touch(CHAPTER) { moveBy(Offset(-50.dp.toPx(), 0f)); up() }
        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(110))
    }

    @Test
    fun aHeldThumbStaysInHandWhilePlaybackEntersTheNextChapter() {
        show()

        touch(CHAPTER) { down(it) }
        player = at(50 * MINUTE + 1_000)
        assertThat(value(CHAPTER)).isEqualTo("15:00 of 25:00")

        touch(CHAPTER) { moveBy(Offset(4.dp.toPx(), 0f)); up() }
        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(4))
    }

    @Test
    fun aReleasedThumbThatNeverMovedFollowsPlaybackAgain() {
        show()

        touch(CHAPTER) { down(it) }
        player = at(PLACE + 5_000)
        touch(CHAPTER) { up() }

        assertThat(value(CHAPTER)).isEqualTo("15:05 of 25:00")
        assertThat(seeks).isEmpty()
    }

    @Test
    fun aHoldTheSystemTakesBackLeavesThePosition() {
        show()

        touch(CHAPTER) { down(it); moveBy(Offset(30.dp.toPx(), 0f)); cancel() }

        assertThat(seeks).isEmpty()
        assertThat(value(CHAPTER)).isEqualTo("15:00 of 25:00")
    }

    @Test
    fun theSystemsBackGestureLeavesTheThumbsAlone() {
        // At the start of the book both thumbs reach into the edge of the screen that gesture starts from.
        player = at(0)
        show()

        for (tag in listOf("chapterScrubberThumb", "bookScrubberThumb")) {
            val thumb = compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
            assertWithMessage(tag).that(view.systemGestureExclusionRects.map { it.toComposeRect() }).contains(thumb)
        }
    }

    @Test
    fun aHeldThumbKeepsTheFingerFromThePagesScroll() {
        show()

        touch(CHAPTER) {
            down(it)
            repeat(6) { moveBy(Offset(1.dp.toPx(), -20.dp.toPx())) }
            up()
        }

        assertThat(page.value).isEqualTo(0)
        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(6))
    }

    @Test
    fun aSecondFingerOnTheBarDoesNotTakeTheThumbAway() {
        show()

        touch(CHAPTER) {
            down(0, it)
            moveBy(0, Offset(20.dp.toPx(), 0f))
            down(1, it - Offset(100.dp.toPx(), 0f))
            repeat(4) { moveBy(1, Offset(10.dp.toPx(), 0f)) }
            up(1)
            moveBy(0, Offset(4.dp.toPx(), 0f))
            up(0)
        }

        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(24))
    }

    @Test
    fun aFingerAlreadyOnTheBarDoesNotDisturbAHeldThumb() {
        show()

        touch(CHAPTER) {
            down(0, it - Offset(100.dp.toPx(), 0f))
            down(1, it)
            repeat(4) { moveBy(0, Offset(10.dp.toPx(), 0f)) }
            up(0)
            moveBy(1, Offset(4.dp.toPx(), 0f))
            up(1)
        }

        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(movedBy(4))
    }

    @Test
    fun aFingerLeftOnTheBarTakesTheThumbOverWhereItIs() {
        show()
        var slop = 0L

        touch(CHAPTER) {
            slop = viewConfiguration.touchSlop.toDp().value.toLong()
            down(0, it)
            down(1, it - Offset(100.dp.toPx(), 0f))
            up(0)
            repeat(3) { moveBy(1, Offset(-10.dp.toPx(), 0f)) }
            up(1)
        }

        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(PLACE - (130 - slop) * CHAPTER_MS_PER_DP)
    }

    @Test
    fun aTouchKeepsAnOfferToUndoAndAMoveTakesItAway() {
        show()
        touch(CHAPTER) { down(it); moveBy(Offset(30.dp.toPx(), 0f)); up() }

        touch(CHAPTER) { down(it) }
        compose.onNodeWithContentDescription(UNDO).assertExists()
        touch(CHAPTER) { moveBy(Offset(4.dp.toPx(), 0f)) }
        compose.onNodeWithContentDescription(UNDO).assertDoesNotExist()
        touch(CHAPTER) { up() }

        compose.onNodeWithContentDescription(UNDO).performClick()
        assertThat(seeks.last()).isWithin(ROUNDING_MS).of(movedBy(30))
    }

    @Test
    fun aDragFromTheBarStillBringsTheThumbToTheFinger() {
        show()
        var slop = 0L

        touch(CHAPTER) {
            slop = viewConfiguration.touchSlop.toDp().value.toLong()
            down(it - Offset(100.dp.toPx(), 0f))
            repeat(5) { moveBy(Offset(10.dp.toPx(), 0f)) }
            up()
        }

        // The slider starts such a drag past the touch slop, and the thumb trails the finger by it.
        assertThat(seeks.single()).isWithin(ROUNDING_MS).of(PLACE - (50 + slop) * CHAPTER_MS_PER_DP)
    }

    /** Sends touches to the bar called [name]. The block receives the centre of its thumb at rest. */
    private fun touch(name: String, block: TouchInjectionScope.(Offset) -> Unit) {
        val bar = compose.onNodeWithContentDescription(name)
        val tag = if (name == BOOK) "bookScrubberThumb" else "chapterScrubberThumb"
        val thumb = compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
        val centre = thumb.center - bar.fetchSemanticsNode().boundsInRoot.topLeft
        bar.performTouchInput { block(centre) }
    }

    /** Where the thumb stands once the finger that took it at [PLACE] has gone [dp] forward. */
    private fun movedBy(dp: Int, msPerDp: Long = CHAPTER_MS_PER_DP): Long = PLACE + (dp - REST_DP) * msPerDp

    private fun value(name: String): String =
        compose.onNodeWithContentDescription(name).fetchSemanticsNode().config[SemanticsProperties.StateDescription]

    /** The bars on a page tall enough to scroll. The player moves to each seek, as it does when one lands. */
    private fun show(direction: LayoutDirection = LayoutDirection.Ltr) = compose.setContent {
        view = LocalView.current
        PagewornTheme {
            CompositionLocalProvider(LocalLayoutDirection provides direction) {
                Column(Modifier.verticalScroll(page)) {
                    Spacer(Modifier.height(300.dp))
                    PlayerScrubbers(player, onSeekTo = { seeks += it; player = player.copy(positionMs = it) })
                    Spacer(Modifier.height(900.dp))
                }
            }
        }
    }

    private fun at(positionMs: Long): PlayerUiState {
        val chapters = listOf(0L, 25L, 50L, 75L, 100L).zipWithNext { a, b -> a to b }.mapIndexed { i, (a, b) ->
            ChapterSpan(a * MINUTE, b * MINUTE, "Chapter ${i + 1}", ChapterOrigin.SERVER)
        }
        val key = BookKey("profile", "item")
        val plan = EditionPlan(key, "gen", "fingerprint", "The Night Orchard", "Elin Ward", null, listOf(File("000.mp3")), BookTimeline(BookTimeline.contiguousTracks(listOf(100 * MINUTE)), chapters))
        return PlayerStates.player(plan, null, null, LivePlayback(key = key, plan = plan, positionMs = positionMs))
    }

    private companion object {
        const val CHAPTER = "Chapter position"
        const val BOOK = "Book position"
        const val UNDO = "Undo position change"
        const val MINUTE = 60_000L
        /** 15 minutes into chapter 2, which runs from 25 to 50 minutes. */
        const val PLACE = 40 * MINUTE
        /** The window is 360 dp wide: the chapter bar is 300 dp for 25 minutes, the book bar 306 dp for 100. */
        const val CHAPTER_MS_PER_DP = 25 * MINUTE / 300
        const val BOOK_MS_PER_DP = 100 * MINUTE / 306
        /** A finger at rest rolls this far, so the thumb trails it by as much. */
        const val REST_DP = 2
        const val ROUNDING_MS = 200L
    }
}
