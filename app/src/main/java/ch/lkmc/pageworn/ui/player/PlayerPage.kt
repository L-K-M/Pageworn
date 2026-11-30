package ch.lkmc.pageworn.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/**
 * The player's page from the top: the collapse mark, the cover, the title block, the book's place
 * and the deck of keys at the foot. The cover takes the height the rest leaves, between
 * [minCover] and [maxCover]: a long title, a notice or large type shrinks the art before anything
 * else, and a tall window grows it rather than opening gaps. Height beyond the largest cover is
 * shared among the gaps. When even the smallest cover leaves too little room, the page grows past
 * [viewport] and its scroll container takes over.
 *
 * [cover] receives the side of the art. It takes [coverHeight] of that side, ribbon included, and
 * [coverSide] is the inverse: the largest side that fits a height.
 */
@Composable
internal fun PlayerPage(
    viewport: Dp,
    minCover: Dp,
    maxCover: Dp,
    coverHeight: (Dp) -> Dp,
    coverSide: (Dp) -> Dp,
    head: @Composable () -> Unit,
    cover: @Composable (Dp) -> Unit,
    book: @Composable () -> Unit,
    place: @Composable () -> Unit,
    deck: @Composable () -> Unit,
    modifier: Modifier = Modifier,
) {
    SubcomposeLayout(modifier) { constraints ->
        val loose = Constraints(maxWidth = constraints.maxWidth)
        fun measured(slot: PageSlot, content: @Composable () -> Unit): List<Placeable> =
            subcompose(slot, content).map { it.measure(loose) }

        val top = measured(PageSlot.HEAD, head)
        val middle = measured(PageSlot.BOOK, book)
        val position = measured(PageSlot.PLACE, place)
        val foot = measured(PageSlot.DECK, deck)
        val fit = fitPage(
            viewport = viewport.toPx(),
            fixed = (top + middle + position + foot).sumOf { it.height }.toFloat(),
            minCover = minCover.toPx(),
            maxCover = maxCover.toPx(),
            minGaps = MIN_GAPS.map { it.toPx() },
            spareShares = SPARE_SHARES,
            coverHeight = { coverHeight(it.toDp()).toPx() },
            coverSide = { coverSide(it.toDp()).toPx() },
        )
        val side = fit.cover.toDp()
        val art = measured(PageSlot.COVER) { cover(side) }

        // Each part, then the gap after it.
        val parts = listOf(top, art, middle, position, foot)
        val gaps = fit.gaps.map { it.roundToInt() }
        val height = parts.sumOf { part -> part.sumOf { it.height } } + gaps.sum()
        layout(constraints.maxWidth, maxOf(height, constraints.minHeight)) {
            var y = 0
            parts.forEachIndexed { index, part ->
                part.forEach { placeable ->
                    placeable.placeRelative((constraints.maxWidth - placeable.width) / 2, y)
                    y += placeable.height
                }
                y += gaps.getOrElse(index) { 0 }
            }
        }
    }
}

private enum class PageSlot { HEAD, COVER, BOOK, PLACE, DECK }

/**
 * The least gaps, from the top: collapse mark to cover, cover to title, title block to place, and
 * place to deck. The cover sits directly below the collapse mark, as the specification asks.
 */
private val MIN_GAPS = listOf(0.dp, 14.dp, 14.dp, 16.dp)

/**
 * How the height past the largest cover is shared among the same gaps: most of it between the
 * title block, the place and the deck, so the three read as separate groups.
 */
private val SPARE_SHARES = listOf(0.25f, 0.1f, 0.3f, 0.35f)

/** The cover's side and the gaps after each part but the deck, in pixels. */
internal data class PageFit(val cover: Float, val gaps: List<Float>)

/**
 * Fits the page into [viewport]: [fixed] is everything but the cover and the gaps. The cover takes
 * what is left past the [minGaps], between [minCover] and [maxCover], and what is left past the
 * cover is shared among the gaps by [spareShares]. [coverHeight] gives the height a cover of a side
 * takes, ribbon included, and [coverSide] its inverse.
 */
internal fun fitPage(
    viewport: Float,
    fixed: Float,
    minCover: Float,
    maxCover: Float,
    minGaps: List<Float>,
    spareShares: List<Float>,
    coverHeight: (Float) -> Float,
    coverSide: (Float) -> Float,
): PageFit {
    require(minGaps.size == spareShares.size) { "Each gap needs its share of the spare height" }
    val room = viewport - fixed - minGaps.sum()
    val cover = coverSide(room).coerceIn(minCover, maxOf(minCover, maxCover))
    val spare = (room - coverHeight(cover)).coerceAtLeast(0f)
    return PageFit(cover, minGaps.zip(spareShares) { gap, share -> gap + spare * share })
}
