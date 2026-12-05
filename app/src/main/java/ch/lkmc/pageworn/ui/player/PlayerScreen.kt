package ch.lkmc.pageworn.ui.player

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.R
import ch.lkmc.pageworn.core.sleep.SleepLength
import ch.lkmc.pageworn.core.timeline.Division
import ch.lkmc.pageworn.core.timeline.Segment
import ch.lkmc.pageworn.ui.components.BookCover
import ch.lkmc.pageworn.ui.components.PageEdges
import ch.lkmc.pageworn.ui.components.PaperRule
import ch.lkmc.pageworn.ui.components.PaperSheet
import ch.lkmc.pageworn.ui.components.PencilButton
import ch.lkmc.pageworn.ui.components.PencilIcon
import ch.lkmc.pageworn.ui.components.PlayPauseKey
import ch.lkmc.pageworn.ui.components.RadioRow
import ch.lkmc.pageworn.ui.components.SkipKey
import ch.lkmc.pageworn.ui.components.TapFeel
import ch.lkmc.pageworn.ui.components.TextAction
import ch.lkmc.pageworn.ui.components.clothBackground
import ch.lkmc.pageworn.ui.components.coverFitting
import ch.lkmc.pageworn.ui.components.coverWithRibbon
import ch.lkmc.pageworn.ui.components.feedbackClickable
import ch.lkmc.pageworn.ui.components.paperBackground
import ch.lkmc.pageworn.ui.components.raisedPaper
import ch.lkmc.pageworn.ui.components.rememberGilt
import ch.lkmc.pageworn.ui.model.BookFace
import ch.lkmc.pageworn.ui.model.Copy
import ch.lkmc.pageworn.ui.model.Format
import ch.lkmc.pageworn.ui.model.KeyAction
import ch.lkmc.pageworn.ui.model.PlayerUiState
import ch.lkmc.pageworn.ui.model.SleepUi
import ch.lkmc.pageworn.ui.model.StartAction
import ch.lkmc.pageworn.ui.state.PlayerStates
import ch.lkmc.pageworn.ui.theme.InkWash
import ch.lkmc.pageworn.ui.theme.LocalHighContrast
import ch.lkmc.pageworn.ui.theme.PagewornTheme

private enum class PlayerSheet { SPEED, SEGMENTS, SLEEP }

/** The deck's padding: above and below the keys, and above the utilities. A short page closes it up. */
private enum class DeckSpacing(val top: Dp, val underKeys: Dp, val beforeUtilities: Dp) {
    REGULAR(16.dp, 8.dp, 12.dp),
    CLOSE(10.dp, 4.dp, 6.dp),
}

/** Whether a utility keeps the line under its label, where Sleep shows its timer, when it is empty. */
private enum class TargetLine { KEPT, WHEN_SET }

private const val ROWS_ABOVE_CURRENT = 2
private val UTILITY_SHAPE = RoundedCornerShape(12.dp)
private val UTILITY_ICON = 28.dp

/** Below this height, less the navigation bar, the Play key takes its smaller size and the deck closes up. */
private val SHORT_PAGE = 700.dp
private val NARROW_PAGE = 360.dp
/** The widest the title, the scales and the keys are set, centred in a landscape or tablet window. */
private val CONTENT_WIDTH = 560.dp

/** The cover's least side, on a short screen or with large type, and the most it grows to on a tall one. */
private val MIN_COVER = 112.dp
private val MAX_COVER = 264.dp
/** The share of the page's width the cover may take. */
private const val COVER_SHARE = 0.62f
/**
 * How far the lamplight reaches from the cover's centre, as a share of the cover's side, and never
 * past the edge of the content column. A wide window then lights the paper around the cover
 * instead of leaving it bare, and a small cover keeps a pool of its own size.
 */
private const val LAMPLIGHT_REACH = 1.4f
/** The light's height as a share of its width, and never above the cover's own top edge. */
private const val LAMPLIGHT_FLATTEN = 0.62f

private const val TITLE_LINES = 3
private const val SEGMENT_LINES = 2

private const val ORNAMENT_SHARE = 0.6f
private val ORNAMENT_HEIGHT = 8.dp
private val ORNAMENT_DIAMOND = 6.dp
private val ORNAMENT_CLEARANCE = 6.dp
private const val ORNAMENT_ALPHA = 0.55f

private val DECK_CORNER = 28.dp
private val DECK_SHAPE = RoundedCornerShape(topStart = DECK_CORNER, topEnd = DECK_CORNER)
private val DECK_LIFT = 10.dp
private val DECK_INSET = 8.dp
private const val DECK_EDGE_ALPHA = 0.4f
/** Clear cloth under the utilities, as under the bookmarks, even when Android reports no inset. */
private val CLOTH_CLEARANCE = 12.dp
private const val UTILITY_RULE_ALPHA = 0.25f
/** The collapse mark's target starts this far in, so its 24 dp mark stands on the bars' left end and their times. */
private val HEAD_INSET = 18.dp

internal const val PLAYER_COVER_TAG = "playerCover"

/** Preview hook for the documented night sheet; production starts with all sheets closed. */
val LocalPreviewSleepSheet = staticCompositionLocalOf { false }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlayerScreen(state: PlayerUiState, onCollapse: () -> Unit, onPlayPause: (KeyAction) -> Unit, onSkipBack: () -> Unit, onSkipForward: () -> Unit, onSeekTo: (Long) -> Unit, onSelectSpeed: (Float) -> Unit, onSelectSegment: (Long) -> Unit, onSelectSleep: (SleepLength?) -> Unit, onRepair: () -> Unit, onUsePreviousPosition: () -> Unit, onStartOver: () -> Unit, onDismissPlayNotice: () -> Unit) {
    val previewSleep = LocalPreviewSleepSheet.current
    var sheet by rememberSaveable(state.face.key.mediaId) { mutableStateOf<PlayerSheet?>(if (previewSleep) PlayerSheet.SLEEP else null) }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    // The deck runs on under the navigation bar, so only the sides of the page keep clear of it.
    BoxWithConstraints(Modifier.fillMaxSize().paperBackground().statusBarsPadding().windowInsetsPadding(WindowInsets.navigationBars.only(WindowInsetsSides.Horizontal))) {
        val navigation = with(LocalDensity.current) { WindowInsets.navigationBars.getBottom(this).toDp() }
        val short = maxHeight - navigation < SHORT_PAGE
        val narrow = maxWidth < NARROW_PAGE
        val face = state.face
        val hasPlace = state.hasPlace
        PlayerPage(
            viewport = maxHeight,
            minCover = MIN_COVER,
            maxCover = minOf(maxWidth * COVER_SHARE, MAX_COVER),
            coverHeight = ::coverWithRibbon,
            coverSide = ::coverFitting,
            modifier = Modifier.verticalScroll(rememberScrollState()),
            head = {
                // In the same column as the title and the scales, which a wide window centres.
                Row(Modifier.widthIn(max = CONTENT_WIDTH).fillMaxWidth().padding(start = HEAD_INSET)) {
                    PencilButton(onClick = onCollapse) { PencilIcon(R.drawable.pw_pencil_collapse, "Collapse player", 24.dp) }
                }
            },
            cover = { side -> LampLitCover(face, hasPlace, side, maxWidth) },
            book = { TitleBlock(state, onRepair, onDismissPlayNotice, onUsePreviousPosition, onStartOver) },
            place = {
                Column(Modifier.widthIn(max = CONTENT_WIDTH).fillMaxWidth().padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Ornament(Modifier.fillMaxWidth(ORNAMENT_SHARE))
                    Text(state.segmentLine, Modifier.padding(top = 8.dp), color = PagewornTheme.colors.primaryInk, style = PagewornTheme.type.segmentLine, textAlign = TextAlign.Center, maxLines = SEGMENT_LINES, overflow = TextOverflow.Ellipsis)
                    PlayerScrubbers(state, onSeekTo)
                }
            },
            deck = {
                val spacing = if (short) DeckSpacing.CLOSE else DeckSpacing.REGULAR
                Deck(spacing, utilities = { Utilities(state, spacing) { sheet = it } }) {
                    Row(Modifier.widthIn(max = CONTENT_WIDTH).fillMaxWidth().padding(horizontal = DECK_INSET), verticalAlignment = Alignment.CenterVertically) {
                        val skipWidth = if (narrow) 66.dp else 80.dp
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            SkipKey(back = true, width = skipWidth, onClick = onSkipBack, enabled = state.transportEnabled, disabledReason = state.transportDisabledReason)
                        }
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            PlayPauseKey(state.showsPause, face.title, if (short || narrow) 68.dp else 80.dp, starting = state.starting, enabled = state.transportEnabled, disabledReason = state.transportDisabledReason, start = StartAction.of(hasPlace, state.finished), onClick = onPlayPause)
                        }
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            SkipKey(back = false, width = skipWidth, onClick = onSkipForward, enabled = state.transportEnabled, disabledReason = state.transportDisabledReason)
                        }
                    }
                }
            },
        )
    }
    when (sheet) {
        PlayerSheet.SPEED -> PaperSheet("Speed", sheetState, { sheet = null }) { SpeedSheet(state.speed) { onSelectSpeed(it); sheet = null } }
        PlayerSheet.SEGMENTS -> PaperSheet(state.segmentsLabel, sheetState, { sheet = null }) { SegmentsSheet(state.division, state.segmentName, state.segments, state.segmentIndex) { onSelectSegment(it); sheet = null } }
        PlayerSheet.SLEEP -> PaperSheet("Sleep timer", sheetState, { sheet = null }) { SleepSheet(state.sleep) { onSelectSleep(it); sheet = null } }
        null -> Unit
    }
}

/**
 * The cover in a pool of lamplight on the page. The space its ribbon hangs in stays whether or
 * not a place is saved, so the page does not move when one is.
 */
@Composable
private fun LampLitCover(face: BookFace, hasPlace: Boolean, side: Dp, pageWidth: Dp) {
    val light = PagewornTheme.colors.raisedSheet
    val lit = !LocalHighContrast.current
    Box(
        Modifier.size(side, coverWithRibbon(side)).testTag(PLAYER_COVER_TAG).drawBehind {
            if (!lit) return@drawBehind
            val centre = Offset(size.width / 2, side.toPx() / 2)
            val reach = minOf(side.toPx() * LAMPLIGHT_REACH, minOf(pageWidth.toPx(), CONTENT_WIDTH.toPx()) / 2)
            // Flattened, so the light has faded out by the cover's top edge, where the page clips it.
            val flatten = minOf(LAMPLIGHT_FLATTEN, side.toPx() / 2 / reach)
            scale(scaleX = 1f, scaleY = flatten, pivot = centre) {
                drawCircle(Brush.radialGradient(*lamplight(light), center = centre, radius = reach), reach, centre)
            }
        },
        contentAlignment = Alignment.TopCenter,
    ) {
        BookCover(face, side, showRibbon = hasPlace)
    }
}

/**
 * The light's fall-off. It holds near the cover and then lets go, so the ring that shows around
 * the art carries it rather than the part the art itself hides.
 */
private fun lamplight(light: Color) = arrayOf(
    0f to light,
    0.5f to light.copy(alpha = 0.75f),
    0.75f to light.copy(alpha = 0.44f),
    1f to light.copy(alpha = 0f),
)

/** Title, byline, and what the book is waiting on, like the lines of a title page. */
@Composable
private fun TitleBlock(state: PlayerUiState, onRepair: () -> Unit, onDismissPlayNotice: () -> Unit, onUsePreviousPosition: () -> Unit, onStartOver: () -> Unit) {
    val colors = PagewornTheme.colors
    Column(Modifier.widthIn(max = CONTENT_WIDTH).fillMaxWidth().padding(horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(state.face.title, Modifier.semantics { heading() }, color = colors.primaryInk, style = PagewornTheme.type.playerTitle.copy(lineBreak = LineBreak.Heading), textAlign = TextAlign.Center, maxLines = TITLE_LINES, overflow = TextOverflow.Ellipsis)
        state.face.author?.let { Text(it, Modifier.padding(top = 4.dp), color = colors.secondaryInk, style = PagewornTheme.type.byline, textAlign = TextAlign.Center) }
        state.failureMessage?.let {
            Text(it, Modifier.padding(top = 8.dp), color = colors.secondaryInk, style = PagewornTheme.type.status, textAlign = TextAlign.Center)
            TextAction(Copy.REPAIR_DOWNLOAD, onClick = onRepair)
        }
        state.playNotice?.let {
            Text(it, Modifier.padding(top = 8.dp).semantics { liveRegion = LiveRegionMode.Polite }, color = colors.secondaryInk, style = PagewornTheme.type.status, textAlign = TextAlign.Center)
            // The Play key is the copy table's "Play again"; Dismiss is the other way out.
            TextAction(Copy.DISMISS, onClick = onDismissPlayNotice)
        }
        state.continuityChoice?.let {
            Text("Previous position: ${it.previousPositionText} · New duration: ${it.newDurationText}", Modifier.padding(top = 8.dp), color = colors.secondaryInk, style = PagewornTheme.type.status, textAlign = TextAlign.Center)
            TextAction(Copy.USE_PREVIOUS_POSITION, onClick = onUsePreviousPosition)
            TextAction(Copy.START_OVER, onClick = onStartOver)
        }
    }
}

/** A pencilled rule broken by a small diamond, as between the sections of a chapter. */
@Composable
private fun Ornament(modifier: Modifier = Modifier) {
    val ink = PagewornTheme.colors.secondaryInk.copy(alpha = if (LocalHighContrast.current) 1f else ORNAMENT_ALPHA)
    Canvas(modifier.height(ORNAMENT_HEIGHT)) {
        val middle = size.width / 2
        val y = size.height / 2
        val half = ORNAMENT_DIAMOND.toPx() / 2
        val clear = half + ORNAMENT_CLEARANCE.toPx()
        val stroke = 1.dp.toPx()
        // The rules fade out towards the margins, as a pencil line lifts off the paper.
        drawLine(Brush.horizontalGradient(listOf(Color.Transparent, ink), endX = middle - clear), Offset(0f, y), Offset(middle - clear, y), stroke)
        drawLine(Brush.horizontalGradient(listOf(ink, Color.Transparent), startX = middle + clear, endX = size.width), Offset(middle + clear, y), Offset(size.width, y), stroke)
        drawPath(Path().apply { moveTo(middle, y - half); lineTo(middle + half, y); lineTo(middle, y + half); lineTo(middle - half, y); close() }, ink)
    }
}

/**
 * The keys on a raised sheet at the foot of the page, and the utilities on the binding under it,
 * as the mini-player sits on the sheet above the bookmarks. The sheet's top edge is pencilled and
 * the page ends in its edges below the keys; the cloth runs on under the navigation bar.
 */
@Composable
private fun Deck(spacing: DeckSpacing, utilities: @Composable () -> Unit, keys: @Composable ColumnScope.() -> Unit) {
    val colors = PagewornTheme.colors
    val edge = colors.secondaryInk.copy(alpha = if (LocalHighContrast.current) 1f else DECK_EDGE_ALPHA)
    Column(
        Modifier.fillMaxWidth()
            .shadow(DECK_LIFT, DECK_SHAPE, clip = false, ambientColor = colors.primaryInk, spotColor = colors.primaryInk),
    ) {
        Column(
            Modifier.fillMaxWidth()
                .clip(DECK_SHAPE)
                .raisedPaper()
                .drawBehind {
                    // Only the top edge: the sheet goes on below the keys.
                    val radius = DECK_CORNER.toPx()
                    clipRect { drawRoundRect(edge, size = Size(size.width, size.height + radius * 2), cornerRadius = CornerRadius(radius), style = Stroke(1.dp.toPx())) }
                }
                .padding(top = spacing.top, bottom = spacing.underKeys),
            horizontalAlignment = Alignment.CenterHorizontally,
            content = keys,
        )
        PageEdges(colors.raisedSheet)
        Column(Modifier.fillMaxWidth().clothBackground(), horizontalAlignment = Alignment.CenterHorizontally) {
            utilities()
            Spacer(Modifier.height(CLOTH_CLEARANCE))
            Spacer(Modifier.windowInsetsBottomHeight(WindowInsets.navigationBars))
        }
    }
}

/** Speed, Chapters and Sleep in three columns under the three keys, stamped in gold foil on the cloth. */
@Composable
private fun Utilities(state: PlayerUiState, spacing: DeckSpacing, onOpen: (PlayerSheet) -> Unit) {
    val gilt = rememberGilt()
    val stacked = LocalDensity.current.fontScale >= 1.5f
    // In a row the sleep line is kept under every utility, so a timer does not move the page.
    val line = if (stacked) TargetLine.WHEN_SET else TargetLine.KEPT
    @Composable fun speed(modifier: Modifier) = Utility("Speed", "Playback speed, ${Format.spokenSpeed(state.speed)}", gilt, modifier, line, onClick = { onOpen(PlayerSheet.SPEED) }) {
        if (state.speed == 1f) StampedIcon(R.drawable.pw_pencil_speed_1x, gilt)
        else Text(Format.speed(state.speed), style = PagewornTheme.type.sheetTitle.copy(fontStyle = FontStyle.Italic, brush = gilt))
    }
    @Composable fun segments(modifier: Modifier) = Utility(state.segmentsLabel, state.segmentsLabel, gilt, modifier, line, onClick = { onOpen(PlayerSheet.SEGMENTS) }) { StampedIcon(R.drawable.pw_pencil_chapters, gilt) }
    @Composable fun sleep(modifier: Modifier) = Utility("Sleep", state.sleep.utilityDescription, gilt, modifier, line, target = state.sleep.shortTarget, onClick = { onOpen(PlayerSheet.SLEEP) }) { StampedIcon(R.drawable.pw_pencil_sleep, gilt) }

    if (stacked) {
        Column(Modifier.fillMaxWidth().padding(top = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            speed(Modifier)
            segments(Modifier)
            sleep(Modifier)
        }
        return
    }
    Row(Modifier.widthIn(max = CONTENT_WIDTH).fillMaxWidth().height(IntrinsicSize.Min).padding(start = DECK_INSET, end = DECK_INSET, top = spacing.beforeUtilities)) {
        speed(Modifier.weight(1f))
        UtilityRule(gilt)
        segments(Modifier.weight(1f))
        UtilityRule(gilt)
        sleep(Modifier.weight(1f))
    }
}

/** A gilt fillet between two utilities, as a binder tools a line into the cloth. */
@Composable
private fun UtilityRule(gilt: Brush) {
    val alpha = if (LocalHighContrast.current) 1f else UTILITY_RULE_ALPHA
    Box(Modifier.fillMaxHeight().padding(vertical = 10.dp).width(1.dp).background(gilt, alpha = alpha))
}

/** A pencil mask filled with [gilt], so the mark reads as stamped foil rather than ink. */
@Composable
private fun StampedIcon(resId: Int, gilt: Brush) {
    Image(
        painterResource(resId), null,
        Modifier.size(UTILITY_ICON).graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen).drawWithContent {
            drawContent()
            drawRect(gilt, blendMode = BlendMode.SrcIn)
        },
    )
}

@Composable
private fun Utility(label: String, description: String, gilt: Brush, modifier: Modifier, line: TargetLine, target: String? = null, onClick: () -> Unit, icon: @Composable () -> Unit) {
    val colors = PagewornTheme.colors
    Column(modifier.fillMaxHeight().heightIn(min = 60.dp).widthIn(min = 48.dp).clip(UTILITY_SHAPE).feedbackClickable(Role.Button, TapFeel.LIGHT, indication = InkWash(colors.inkOnAccent)) { onClick() }.semantics { contentDescription = description }.padding(horizontal = 6.dp, vertical = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.height(UTILITY_ICON), contentAlignment = Alignment.Center) { icon() }
        Text(label, style = PagewornTheme.type.ribbonLabel.copy(brush = gilt), textAlign = TextAlign.Center)
        // The countdown is live, so it is set in pale ink rather than stamped. Tabular figures
        // keep it from shifting the row every second.
        if (target != null || line == TargetLine.KEPT) Text(target.orEmpty(), color = colors.inkOnAccent, style = PagewornTheme.type.status.copy(fontFeatureSettings = "tnum"))
    }
}

@Composable
private fun SpeedSheet(selected: Float, onSelect: (Float) -> Unit) {
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 22.dp, end = 22.dp, bottom = 12.dp).selectableGroup()) {
        listOf(.75f, 1f, 1.25f, 1.5f, 1.75f, 2f).forEach { speed -> RadioRow(Format.speed(speed), selected == speed, null) { onSelect(speed) } }
    }
}

@Composable
private fun SegmentsSheet(division: Division, segmentName: String, segments: List<Segment>, segmentIndex: Int, onSelect: (Long) -> Unit) {
    // A long book has dozens of parts: open on the one playing, with some before it for context.
    // Find the row by its domain index rather than assuming it is also the list position.
    // A -1 (no match) coerces to 0: better to open at the top than crash on a stale index.
    val list = rememberLazyListState((segments.indexOfFirst { it.index == segmentIndex } - ROWS_ABOVE_CURRENT).coerceAtLeast(0))
    Column(Modifier.fillMaxWidth().padding(horizontal = 22.dp)) {
        LazyColumn(Modifier.fillMaxWidth().weight(1f, fill = false), list) {
            items(segments, key = { it.index }) { segment ->
                PaperRule()
                val current = segment.index == segmentIndex
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).feedbackClickable(Role.Button) { onSelect(segment.startMs) }.semantics { if (current) stateDescription = "Current ${segmentName.lowercase()}" }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (current) Image(painterResource(R.drawable.pw_place_ribbon), null, Modifier.padding(end = 8.dp).size(12.dp, 18.dp))
                    Text(PlayerStates.segmentTitle(division, segment), Modifier.weight(1f), color = if (segment.generated) PagewornTheme.colors.secondaryInk else PagewornTheme.colors.primaryInk, style = PagewornTheme.type.rowTitle)
                    Text(Format.clock(segment.durationMs), Modifier.padding(start = 8.dp), color = PagewornTheme.colors.secondaryInk, style = PagewornTheme.type.metadata)
                }
            }
        }
    }
}

@Composable
private fun SleepSheet(sleep: SleepUi, onSelect: (SleepLength?) -> Unit) {
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 22.dp, end = 22.dp, bottom = 12.dp).selectableGroup()) {
        sleep.options.forEach { option ->
            val selected = sleep.selected == option.length
            RadioRow(option.label, selected, if (selected) sleep.remainingText else null) { onSelect(option.length) }
        }
    }
}
