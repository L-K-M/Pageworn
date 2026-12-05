package ch.lkmc.pageworn.ui.components

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import android.graphics.BitmapFactory
import ch.lkmc.pageworn.R
import ch.lkmc.pageworn.ui.model.Destination
import ch.lkmc.pageworn.ui.model.KeyAction
import ch.lkmc.pageworn.ui.model.MiniPlayerUi
import ch.lkmc.pageworn.ui.player.MiniPlayer
import ch.lkmc.pageworn.ui.theme.LocalHighContrast
import ch.lkmc.pageworn.ui.theme.LocalReducedMotion
import ch.lkmc.pageworn.ui.theme.PagewornTheme

/** pw_tab_*.png are 418 × 300 px; the notch apex of the fishtail is at 239 px. */
private const val TAB_ASPECT = 300f / 418f
private const val TAB_NOTCH_APEX = 239f / 300f

/** Smallest size a bookmark label shrinks to so that it stays on one line. */
private val TAB_LABEL_MIN_SIZE = 10.sp
private val TAB_LABEL_SIZE = 16.sp

/** How much of each tile shows over its flat colour. */
private const val PAPER_ALPHA = 0.55f
private const val CLOTH_ALPHA = 0.9f
private const val PAGE_EDGES = 5
/** Where the top page ends in the library's edges, how much lower each page under it shows, and their corners. */
private val EDGES_FOOT = 4.dp
private val EDGE_STEP = 2.2.dp
private val EDGE_RADIUS = 12.dp
private val EDGE_LINE = 0.7.dp
private const val EDGE_LINE_ALPHA = 0.45f
/** How far the deepest page under the top one is shaded from paper towards the secondary ink. */
private const val EDGE_SHADE = 0.2f
private const val TAB_SHADOW_ALPHA = 0.35f
private const val UNDERLINE_DASHES = 6

private fun DrawScope.tile(image: ImageBitmap, alpha: Float) {
    drawRect(brush = ShaderBrush(ImageShader(image, TileMode.Mirror, TileMode.Mirror)), alpha = alpha)
}

@Composable
fun Modifier.paperBackground(): Modifier {
    val colors = PagewornTheme.colors
    val highContrast = LocalHighContrast.current
    val context = LocalContext.current
    val image = remember(context) { BitmapFactory.decodeResource(context.resources, R.drawable.pw_paper_day).asImageBitmap() }
    return this.background(colors.paper).drawBehind { if (!highContrast) tile(image, PAPER_ALPHA) }
}

/**
 * The foot of a page lying on the binding. The page ends [radius] below the top of this modifier,
 * with corners of that radius, and the edges of the pages under it show below. The bottle-green
 * cloth fills the rest, around the corners too. The page itself is left clear, so the paper
 * behind runs on into it without a seam; content stands on the cloth from [pageFootHeight] down.
 */
@Composable
internal fun Modifier.pageFootOnCloth(radius: Dp): Modifier {
    val colors = PagewornTheme.colors
    val highContrast = LocalHighContrast.current
    val resources = LocalResources.current
    val cloth = remember(resources) { ShaderBrush(ImageShader(BitmapFactory.decodeResource(resources, R.drawable.pw_binding_cloth).asImageBitmap(), TileMode.Mirror, TileMode.Mirror)) }
    val under = lerp(colors.paper, colors.secondaryInk, EDGE_SHADE)
    val line = colors.secondaryInk.copy(alpha = EDGE_LINE_ALPHA)
    return drawBehind {
        val corner = CornerRadius(radius.toPx())
        val page = Path().apply { addRoundRect(RoundRect(0f, -corner.y * 2, size.width, corner.y, corner, corner, corner, corner)) }
        // The page reaches up out of this modifier, so its round top and the tops of the edges stay
        // outside the bounds.
        clipRect {
            clipPath(page, ClipOp.Difference) {
                drawRect(colors.cloth)
                if (!highContrast) drawRect(cloth, alpha = CLOTH_ALPHA)
                edgesUnder(colors.paper, corner.y, corner, under, line)
            }
            drawPath(page, line, style = Stroke(EDGE_LINE.toPx()))
        }
    }
}

/** How far down a [pageFootOnCloth] of [radius] the page and the edges under it end. */
internal fun pageFootHeight(radius: Dp): Dp = radius + EDGE_STEP * PAGE_EDGES + EDGE_LINE

/**
 * The gold foil that marks are stamped in on the cloth, as the lettering on a binding's spine.
 * High contrast stamps them in the flat ink on filled accent instead, the lightest ink there is.
 */
@Composable
internal fun rememberGilt(): Brush {
    val resources = LocalResources.current
    val ink = PagewornTheme.colors.inkOnAccent
    val foil = remember(resources) { ShaderBrush(ImageShader(BitmapFactory.decodeResource(resources, R.drawable.pw_gilt_foil).asImageBitmap(), TileMode.Mirror, TileMode.Mirror)) }
    return if (LocalHighContrast.current) SolidColor(ink) else foil
}

@Composable
fun BindingFooter(destination: Destination, onSelect: (Destination) -> Unit, modifier: Modifier = Modifier, topPage: Color = PagewornTheme.colors.paper) {
    val colors = PagewornTheme.colors
    val type = PagewornTheme.type
    val reducedMotion = LocalReducedMotion.current
    val highContrast = LocalHighContrast.current
    val largeType = LocalDensity.current.fontScale >= 1.5f
    // Fabric is measured at the centre, from the paper seam to the apex of the fishtail notch
    // (docs/08-assets-and-implementation.md, Navigation bookmarks); the tails hang below it.
    // At 200% text “Downloaded” needs the wide tab even at the label's smallest size.
    val tabWidth = if (largeType) 152.dp else 112.dp
    val tabHeight = tabWidth * TAB_ASPECT
    val exposed = if (largeType) 56.dp else 44.dp
    val tabTop = exposed - tabHeight * TAB_NOTCH_APEX
    val bandHeight = if (largeType) 86.dp else 68.dp
    val context = LocalContext.current
    val cloth = remember(context) { BitmapFactory.decodeResource(context.resources, R.drawable.pw_binding_cloth).asImageBitmap() }
    Column(modifier.background(colors.cloth).drawBehind { if (!highContrast) tile(cloth, CLOTH_ALPHA) }) {
        PageEdges(topPage)
        Row(Modifier.fillMaxWidth().height(bandHeight).clipToBounds().selectableGroup()) {
            for (item in Destination.entries) {
                val selected = item == destination
                val shift by animateDpAsState(if (selected) 6.dp else 0.dp, animationSpec = tween(if (reducedMotion) 0 else 140), label = "bookmark")
                Box(
                    Modifier.weight(1f).height(bandHeight).feedbackSelectable(selected, Role.Tab, feedbackEnabled = !selected) {
                        onSelect(item)
                    },
                    contentAlignment = Alignment.TopCenter,
                ) {
                    Box(Modifier.size(width = tabWidth, height = bandHeight), contentAlignment = Alignment.TopCenter) {
                        if (!highContrast) Image(
                            painterResource(R.drawable.pw_tab_oxblood),
                            null,
                            Modifier.offset(x = 1.dp, y = tabTop + shift + 3.dp).wrapContentHeight(Alignment.Top, unbounded = true).requiredSize(width = tabWidth, height = tabHeight),
                            alpha = TAB_SHADOW_ALPHA,
                            colorFilter = ColorFilter.tint(Color.Black),
                        )
                        Image(
                            painterResource(if (item == Destination.LIBRARY) R.drawable.pw_tab_flax else R.drawable.pw_tab_oxblood),
                            null,
                            // Unbounded so the artwork keeps its size; the band clips its top at the seam.
                            Modifier.offset(y = tabTop + shift).wrapContentHeight(Alignment.Top, unbounded = true).requiredSize(width = tabWidth, height = tabHeight),
                        )
                        Box(Modifier.offset(y = shift).width(tabWidth).height(exposed), contentAlignment = Alignment.Center) {
                            // One line on whole fabric: a label too wide for the tab at large text
                            // sizes shrinks rather than breaking inside the word (asset guide).
                            BasicText(
                                if (item == Destination.LIBRARY) "Library" else "Downloaded",
                                Modifier.padding(horizontal = 8.dp).drawBehind { if (selected) pencilUnderline(if (item == Destination.LIBRARY) Color(0xFF30251E) else Color(0xFFF3EBD9)) }.background(if (highContrast) if (item == Destination.LIBRARY) Color(0xFFFAF5E9) else Color(0xFF833828) else Color.Transparent, RoundedCornerShape(2.dp)).padding(horizontal = 4.dp),
                                style = type.ribbonLabel.copy(
                                    fontSize = TAB_LABEL_SIZE,
                                    color = if (item == Destination.LIBRARY) Color(0xFF30251E) else Color(0xFFF3EBD9),
                                    fontWeight = if (selected) androidx.compose.ui.text.font.FontWeight.SemiBold else androidx.compose.ui.text.font.FontWeight.Normal,
                                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                                ),
                                maxLines = 1,
                                autoSize = TextAutoSize.StepBased(minFontSize = TAB_LABEL_MIN_SIZE, maxFontSize = TAB_LABEL_SIZE),
                            )
                        }
                    }
                }
            }
        }
        // Keep cloth below the bookmarks even when Android reports no navigation inset.
        Spacer(Modifier.height(12.dp))
        Spacer(Modifier.windowInsetsBottomHeight(WindowInsets.navigationBars))
    }
}

@Composable
fun MainScaffold(destination: Destination, onSelectDestination: (Destination) -> Unit, miniPlayer: MiniPlayerUi?, onOpenPlayer: () -> Unit, onMiniPlayPause: (KeyAction) -> Unit, playNotice: String? = null, onDismissPlayNotice: () -> Unit = {}, content: @Composable (PaddingValues) -> Unit) {
    val density = LocalDensity.current
    var miniHeightPx by remember { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize().paperBackground()) {
        Box(Modifier.fillMaxWidth().weight(1f).statusBarsPadding()) {
            val covered = miniPlayer != null || playNotice != null
            val bottom = if (covered) with(density) { miniHeightPx.toDp() } else 0.dp
            content(PaddingValues(bottom = bottom))
            if (covered) {
                // It lies on the list: without a pointer input of its own, a touch on its margins
                // falls through to the row beneath.
                Column(Modifier.align(Alignment.BottomCenter).pointerInput(Unit) {}.onSizeChanged { miniHeightPx = it.height }) {
                    playNotice?.let { PlayNotice(it, onDismissPlayNotice) }
                    miniPlayer?.let { MiniPlayer(it, onOpenPlayer, onMiniPlayPause) }
                }
            }
        }
        val covered = miniPlayer != null || playNotice != null
        BindingFooter(destination, onSelectDestination, topPage = if (covered) PagewornTheme.colors.raisedSheet else PagewornTheme.colors.paper)
    }
}

@Composable
fun SectionHeader(title: String, onOpenSettings: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 8.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f).semantics { heading() }, color = PagewornTheme.colors.primaryInk, style = PagewornTheme.type.heading)
        PencilButton(onClick = onOpenSettings) {
            PencilIcon(R.drawable.pw_pencil_settings, "Settings", 24.dp)
        }
    }
}

/** The closed book below the page: the edges of the pages under it, with cloth at their corners. */
@Composable
private fun PageEdges(top: Color) {
    val colors = PagewornTheme.colors
    val under = lerp(colors.paper, colors.secondaryInk, EDGE_SHADE)
    val line = colors.secondaryInk.copy(alpha = EDGE_LINE_ALPHA)
    Canvas(Modifier.fillMaxWidth().height(15.dp).clipToBounds()) {
        val radius = CornerRadius(EDGE_RADIUS.toPx())
        val foot = EDGES_FOOT.toPx().coerceAtMost(size.height)
        edgesUnder(top, foot, radius, under, line)
        val origin = Offset(0f, -radius.y * 2)
        val page = Size(size.width, foot + radius.y * 2)
        drawRoundRect(top, origin, page, radius)
        drawRoundRect(line, origin, page, radius, style = Stroke(EDGE_LINE.toPx()))
    }
}

/**
 * The pages under a page whose foot is [foot] down: each shows [EDGE_STEP] lower than the one
 * above it, with corners of [radius], and the deeper ones are shaded further from [top] towards
 * [under]. Each reaches up past the top, so only its foot shows.
 */
private fun DrawScope.edgesUnder(top: Color, foot: Float, radius: CornerRadius, under: Color, line: Color) {
    val stroke = Stroke(EDGE_LINE.toPx())
    for (depth in PAGE_EDGES downTo 1) {
        val bottom = (foot + (EDGE_STEP * depth).toPx()).coerceAtMost(size.height)
        val origin = Offset(0f, -radius.y * 2)
        val page = Size(size.width, bottom + radius.y * 2)
        drawRoundRect(lerp(top, under, 0.5f + 0.5f * depth / PAGE_EDGES), origin, page, radius)
        drawRoundRect(line, origin, page, radius, style = stroke)
    }
}

private fun DrawScope.pencilUnderline(color: Color) {
    val y = size.height + 3.dp.toPx()
    val dash = size.width / (UNDERLINE_DASHES * 1.4f)
    for (i in 0 until UNDERLINE_DASHES) {
        val start = i * size.width / UNDERLINE_DASHES
        drawLine(color, Offset(start + dash * 0.2f, y), Offset(start + dash, y + if (i % 2 == 0) 0f else 0.4.dp.toPx()), 2.dp.toPx(), StrokeCap.Round)
    }
}
