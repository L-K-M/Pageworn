package ch.lkmc.pageworn.ui.player

import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.ui.components.coverFitting
import ch.lkmc.pageworn.ui.components.coverWithRibbon
import com.google.common.truth.Truth.assertThat
import org.junit.Test

/** The player's page: the cover takes the height the rest leaves, within its bounds. */
class PlayerPageFitTest {
    private val gaps = listOf(0f, 14f, 14f, 16f)
    private val shares = listOf(0.25f, 0.1f, 0.3f, 0.35f)

    /** A cover with a ribbon a tenth of its side below it, like the real one. */
    private fun fit(viewport: Float, fixed: Float, minCover: Float = 136f, maxCover: Float = 250f) =
        fitPage(viewport, fixed, minCover, maxCover, gaps, shares, coverHeight = { it * 1.1f }, coverSide = { it / 1.1f })

    @Test
    fun theCoverTakesTheRoomTheRestLeaves() {
        val page = fit(viewport = 700f, fixed = 400f)

        assertThat(page.cover).isWithin(0.01f).of((700f - 400f - gaps.sum()) / 1.1f)
        assertThat(page.gaps).isEqualTo(gaps)
    }

    @Test
    fun aTallWindowGrowsTheCoverToItsLargestAndSharesTheRestAmongTheGaps() {
        val page = fit(viewport = 900f, fixed = 400f)

        assertThat(page.cover).isEqualTo(250f)
        assertThat(400f + page.cover * 1.1f + page.gaps.sum()).isWithin(0.01f).of(900f)
        val spare = 900f - 400f - 250f * 1.1f - gaps.sum()
        page.gaps.forEachIndexed { index, gap -> assertThat(gap).isWithin(0.01f).of(gaps[index] + spare * shares[index]) }
    }

    @Test
    fun aShortWindowKeepsTheSmallestCoverAndTheLeastGapsSoThePageScrolls() {
        val page = fit(viewport = 500f, fixed = 400f)

        assertThat(page.cover).isEqualTo(136f)
        assertThat(page.gaps).isEqualTo(gaps)
        assertThat(400f + page.cover * 1.1f + page.gaps.sum()).isGreaterThan(500f)
    }

    @Test
    fun aNarrowWindowWhoseLargestCoverIsBelowTheSmallestKeepsTheSmallest() {
        assertThat(fit(viewport = 900f, fixed = 400f, maxCover = 120f).cover).isEqualTo(136f)
    }

    @Test
    fun theFittingCoverIsTheInverseOfTheCoverWithItsRibbon() {
        for (side in listOf(20, 44, 72, 73, 100, 136, 200, 264, 400)) {
            val height = coverWithRibbon(side.dp)
            assertThat(coverFitting(height).value).isWithin(0.01f).of(side.toFloat())
        }
        assertThat(coverFitting(0.dp).value).isEqualTo(0f)
    }
}
