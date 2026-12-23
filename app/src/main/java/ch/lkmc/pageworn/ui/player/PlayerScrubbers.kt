package ch.lkmc.pageworn.ui.player

import android.graphics.BitmapFactory
import android.os.SystemClock
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.util.lerp
import ch.lkmc.pageworn.core.skip.SkipDirection
import ch.lkmc.pageworn.core.skip.label
import ch.lkmc.pageworn.R
import ch.lkmc.pageworn.ui.components.TextAction
import ch.lkmc.pageworn.ui.model.Copy
import ch.lkmc.pageworn.ui.model.Format
import ch.lkmc.pageworn.ui.model.PlayerUiState
import ch.lkmc.pageworn.ui.theme.LocalHighContrast
import ch.lkmc.pageworn.ui.theme.LocalReducedMotion
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/**
 * The two scales of the player: the chapter, track or part that holds the position, and below it
 * the whole book. Both move the same position, and each reads out where a drag would land. A drag
 * that moves the position offers the place it left, between the bars, for a few seconds.
 */
@Composable
internal fun PlayerScrubbers(state: PlayerUiState, onSeekTo: (Long) -> Unit, modifier: Modifier = Modifier) {
    val segment = remember(state.face.key) { ScrubState() }
    val book = remember(state.face.key) { ScrubState() }
    segment.ReleaseWhenMoved(state.positionMs)
    book.ReleaseWhenMoved(state.positionMs)

    val segmentScale = segment.target?.scale ?: (state.segmentStartMs..state.segmentEndMs)
    val segmentPosition = segment.target?.positionMs ?: state.positionMs
    val bookScale = 0L..state.bookDurationMs
    val bookPosition = book.target?.positionMs ?: state.positionMs
    val elapsed = Format.clock(segmentPosition - segmentScale.first)
    val bookLine = book.target?.let { Format.bookLine(it.positionMs, state.bookDurationMs) } ?: state.bookLine
    // The segment list is the timeline's own and outlives the live ticks, so this runs once a book.
    val boundaries = remember(state.division, state.segments) { chapterBoundaries(state.division, state.segments) }

    // One offer serves both scales, since they move one position; a new drag takes it away.
    var undo by remember(state.face.key) { mutableStateOf<UndoOffer?>(null) }
    LaunchedEffect(undo) {
        if (undo == null) return@LaunchedEffect
        delay(UNDO_OFFER_MS)
        undo = null
    }
    val dropped: (Long, Long) -> Unit = { from, to -> if (abs(to - from) >= UNDO_MIN_CHANGE_MS) undo = UndoOffer(from) }

    // The offer's touch target belongs between the thumbs so it cannot steal a drag on the glass.
    val density = LocalDensity.current
    var bookTop by remember { mutableFloatStateOf(0f) }
    val gapTop = with(density) { (ScrubberLook.SEGMENT.touchHeight + ScrubberLook.SEGMENT.thumbSize).toPx() / 2 }
    val gapBottom = bookTop + with(density) { (ScrubberLook.BOOK.touchHeight - ScrubberLook.BOOK.thumbSize).toPx() / 2 }
    val undoTop = ((gapTop + gapBottom) / 2 - with(density) { UNDO_TARGET.toPx() } / 2).roundToInt()

    Box(modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Scrubber(
                ScrubberLook.SEGMENT, segment, segmentPosition, segmentScale, state,
                name = "${state.segmentName} position",
                value = "$elapsed of ${Format.clock(segmentScale.last - segmentScale.first)}",
                onSeekTo = onSeekTo,
                onDragStarted = { undo = null },
                onDropped = dropped,
            )
            // Keep the times below the glass even at the very start and end of the chapter.
            Row(
                Modifier.fillMaxWidth().padding(horizontal = CHAPTER_INSET).heightIn(min = 24.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Bottom,
            ) {
                Text(elapsed, color = PagewornTheme.colors.secondaryInk, style = PagewornTheme.type.time)
                Text(
                    segment.target?.let { Format.remaining(segmentScale.last - it.positionMs) } ?: state.remainingText,
                    color = PagewornTheme.colors.secondaryInk, style = PagewornTheme.type.time,
                )
            }
            Box(Modifier.fillMaxWidth().onGloballyPositioned { bookTop = it.positionInParent().y }) {
                Scrubber(
                    ScrubberLook.BOOK, book, bookPosition, bookScale, state,
                    name = "Book position", value = bookLine, onSeekTo = onSeekTo, boundariesMs = boundaries,
                    onDragStarted = { undo = null },
                    onDropped = dropped,
                )
            }
            Text(bookLine, Modifier.padding(horizontal = BOOK_INSET).tuckUnderBar(ScrubberLook.BOOK), color = PagewornTheme.colors.secondaryInk, style = PagewornTheme.type.time, textAlign = TextAlign.Center)
        }
        undo?.let { offer ->
            TextAction(
                Copy.UNDO, Copy.UNDO_POSITION,
                Modifier.align(Alignment.TopCenter).offset { IntOffset(0, undoTop) },
            ) {
                onSeekTo(offer.positionMs)
                undo = null
            }
        }
    }
}

/** The place a thumb moved away from, offered back until [UNDO_OFFER_MS] passes or a drag starts. */
private data class UndoOffer(val positionMs: Long)

/**
 * Draws a line of times up into the bar above it, whose touch height reaches well below the bar
 * itself, and takes that much less room, so each scale reads as one with its times.
 */
private fun Modifier.tuckUnderBar(look: ScrubberLook) = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val tuck = (look.touchHeight / 2 - TIMES_OFFSET).roundToPx().coerceAtMost(placeable.height)
    layout(placeable.width, placeable.height - tuck) { placeable.place(0, -tuck) }
}

/** What fills a bar up to its position: a length of the oxblood place ribbon, or graphite. */
private enum class BarFill { RIBBON, GRAPHITE }

/**
 * The whole-book scale is slimmer and drawn in graphite, so the two never read as one another. The
 * book's thumb is an ivory bead. The chapter's glass lets the ribbon show through. A thumb in hand
 * is lifted off the page and drawn [heldSize] across.
 */
private enum class ScrubberLook(val trackHeight: Dp, val thumbSize: Dp, val heldSize: Dp, val touchHeight: Dp, @DrawableRes val bead: Int?, val fill: BarFill, val tag: String) {
    SEGMENT(8.dp, 44.dp, 56.dp, 64.dp, null, BarFill.RIBBON, "chapterScrubberThumb"),
    BOOK(5.dp, 14.dp, 20.dp, 48.dp, R.drawable.pw_key_ivory_round, BarFill.GRAPHITE, "bookScrubberThumb"),
}

/** Where a finger holds a scrubber, on the scale it had when it was touched. */
private data class ScrubTarget(val scale: LongRange, val positionMs: Long)

private class ScrubState {
    var target by mutableStateOf<ScrubTarget?>(null)
        private set
    /** Where the position stood when the finger of the current or last drag landed. */
    var origin by mutableStateOf<Long?>(null)
        private set
    /** Whether a finger has the thumb itself, from the moment it lands on it. */
    var held by mutableStateOf(false)
        private set
    private var dragging by mutableStateOf(false)

    /** Whether the thumb is in hand: held, or brought along by a drag that began on the bar. */
    val active: Boolean get() = held || dragging

    /**
     * Takes the thumb where it stands, at [shownMs] of [scale], while the player is at [positionMs].
     * Playback no longer moves it. Returns false when a drag from the bar already has it.
     */
    fun hold(scale: LongRange, shownMs: Long, positionMs: Long): Boolean {
        if (dragging) return false
        held = true
        origin = positionMs
        target = ScrubTarget(scale, shownMs)
        return true
    }

    /** Moves the thumb to [fraction] of the scale; returns where the same drag had it before, or null when this starts one. */
    fun move(scale: LongRange, fraction: Float, positionMs: Long): Long? {
        // Playback can enter the next segment under the finger; the thumb keeps the scale it was taken on.
        val taken = target?.takeIf { active }
        val kept = taken?.scale ?: scale
        val from = taken?.positionMs.takeIf { dragging }
        if (!active) origin = positionMs
        dragging = true
        target = ScrubTarget(kept, kept.first + ((kept.last - kept.first).toDouble() * fraction).toLong())
        return from
    }

    fun drop(): Long? {
        held = false
        dragging = false
        return target?.positionMs
    }

    /** Lets go of the thumb and leaves the position as it is. */
    fun cancel() {
        held = false
        dragging = false
        target = null
    }

    /** Holds a released thumb until the player has moved, so it does not jump back first. */
    @Composable
    fun ReleaseWhenMoved(positionMs: Long) {
        LaunchedEffect(positionMs) {
            if (!active) target = null
        }
        LaunchedEffect(target, active) {
            if (active || target == null) return@LaunchedEffect
            delay(RELEASE_HOLD_MS)
            target = null
        }
    }
}

/**
 * Gives a finger the thumb from the moment it lands on it. The slider around the thumb waits for
 * the touch slop and only then brings the thumb to the finger, so a press showed nothing and the
 * start of a drag was lost. Every later change is consumed, so neither the slider nor the page's
 * scroll takes the finger.
 *
 * [onTake] returns false to leave the finger to the slider. [onMove] gets how far the finger has
 * gone along the bar since it landed, in pixels and less [FINGER_REST]. [onDrop] follows a finger
 * that lifts elsewhere, and [onCancel] every other end: it lifted where it landed, or the system
 * took it for a gesture of its own.
 */
private suspend fun PointerInputScope.detectHold(onTake: () -> Boolean, onMove: (Float) -> Unit, onDrop: () -> Unit, onCancel: () -> Unit) = awaitEachGesture {
    // Left unconsumed, so the slider knows where it was. Should this finger lift while another stays
    // on the bar, the slider brings the thumb to that one and measures from here.
    val down = awaitFirstDown()
    if (!onTake()) return@awaitEachGesture

    val rest = FINGER_REST.toPx()
    var travel = 0f
    var moved = 0f
    var lifted = false
    try {
        while (!lifted) {
            val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
            if (change.isConsumed) break
            lifted = change.changedToUp()
            travel += change.positionChange().x
            change.consume()

            val beyond = travel - travel.coerceIn(-rest, rest)
            if (!lifted && beyond != moved) {
                moved = beyond
                onMove(moved)
            }
        }
    } finally {
        if (lifted && moved != 0f) onDrop() else onCancel()
    }
}

/**
 * One scale. [boundariesMs] are notched into its bar: a cut through the filled part, a pencilled
 * mark on the rest. A drag ticks under the finger as it reaches one of them. [onDragStarted] and
 * [onDropped] let the two scales share one offer to undo the position a finished drag moved.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Scrubber(look: ScrubberLook, scrub: ScrubState, positionMs: Long, scale: LongRange, player: PlayerUiState, name: String, value: String, onSeekTo: (Long) -> Unit, boundariesMs: List<Long> = emptyList(), onDragStarted: () -> Unit = {}, onDropped: (Long, Long) -> Unit = { _, _ -> }) {
    val length = scale.last - scale.first
    val fraction = if (length > 0) ((positionMs - scale.first).toDouble() / length).toFloat().coerceIn(0f, 1f) else 0f
    val enabled = player.transportEnabled && length > 0
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val ink = if (look.fill == BarFill.RIBBON) PagewornTheme.colors.accent else PagewornTheme.colors.secondaryInk
    val filled = if (enabled) ink else PagewornTheme.colors.secondaryInk.copy(alpha = DISABLED_ALPHA)
    val density = LocalDensity.current
    var trackWidthPx by remember { mutableFloatStateOf(0f) }
    val notches = remember(boundariesMs, scale, trackWidthPx, density) {
        with(density) { visibleNotches(boundariesMs, scale, trackWidthPx, look.trackHeight.toPx(), NOTCH_SPACING.toPx()) }
    }
    val markAlpha = (if (LocalHighContrast.current) 1f else NOTCH_MARK_ALPHA) * (if (enabled) 1f else DISABLED_ALPHA)
    val mark = PagewornTheme.colors.secondaryInk.copy(alpha = markAlpha)
    val haptic = LocalHapticFeedback.current
    val ticks = remember { NotchTicks() }
    val slide: (Float) -> Unit = { to ->
        val from = scrub.move(scale, to, player.positionMs)
        if (from == null) onDragStarted()
        val target = scrub.target?.positionMs
        if (from != null && target != null && crossesNotch(notches, from, target) && ticks.take(SystemClock.uptimeMillis())) {
            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        }
    }
    val drop: () -> Unit = {
        val to = scrub.drop()
        val from = scrub.origin
        if (to != null) {
            onSeekTo(to)
            if (from != null) onDropped(from, to)
        }
    }
    // A hold outlasts the compositions it causes, so it reads each of these as it is by then.
    val take by rememberUpdatedState { if (scrub.hold(scale, positionMs, player.positionMs)) fraction else null }
    val currentSlide by rememberUpdatedState(slide)
    val currentDrop by rememberUpdatedState(drop)
    val rightToLeft = LocalLayoutDirection.current == LayoutDirection.Rtl
    // At either end of a bar the thumb reaches the strip where a swipe inward means Back. Android
    // keeps that gesture off the thumb of its own seek bar, and Compose leaves it to the app.
    val hold = Modifier.systemGestureExclusion().pointerInput(scrub, rightToLeft) {
        var start = 0f
        detectHold(
            onTake = { take()?.also { start = it } != null },
            // The thumb waits at an end for a finger that overshot it to come back.
            onMove = { distance -> currentSlide((start + (if (rightToLeft) -distance else distance) / trackWidthPx).coerceIn(0f, 1f)) },
            onDrop = { currentDrop() },
            onCancel = { scrub.cancel() },
        )
    }
    val reduced = LocalReducedMotion.current
    val lift by animateFloatAsState(
        if (scrub.active) 1f else 0f,
        if (reduced) snap() else tween(if (scrub.active) THUMB_LIFT_MS else THUMB_SETTLE_MS),
        label = "thumb lift",
    )
    // Material insets the track by half a thumb. Keep the chapter ends aligned with the
    // times and leave the entire glass inside the gesture area, even at the two extremes.
    val inset = if (look == ScrubberLook.SEGMENT) CHAPTER_INSET - look.thumbSize / 2 else BOOK_INSET
    Slider(
        value = fraction,
        // The slider still serves the bar, the keyboard and TalkBack, none of which may take a
        // thumb out of the hand that holds it.
        onValueChange = { if (!scrub.held) slide(it) },
        onValueChangeFinished = { if (!scrub.held) drop() },
        enabled = enabled,
        interactionSource = interaction,
        modifier = Modifier.fillMaxWidth().padding(horizontal = inset).semantics {
            contentDescription = name
            stateDescription = if (enabled) value else player.transportDisabledReason ?: value
            customActions = if (!enabled) emptyList() else listOf(
                CustomAccessibilityAction(SkipDirection.BACK.label(player.skip.back)) { onSeekTo((player.positionMs - player.skip.back.millis).coerceIn(scale)); true },
                CustomAccessibilityAction(SkipDirection.FORWARD.label(player.skip.forward)) { onSeekTo((player.positionMs + player.skip.forward.millis).coerceIn(scale)); true },
            )
        },
        thumb = {
            Box(Modifier.size(look.thumbSize, look.touchHeight), contentAlignment = Alignment.Center) {
                Box(Modifier.requiredSize(THUMB_TARGET, look.touchHeight).testTag(look.tag).then(if (enabled) hold else Modifier))
                Box(
                    Modifier.size(look.thumbSize).graphicsLayer {
                        val grown = lerp(1f, look.heldSize / look.thumbSize, lift)
                        scaleX = grown
                        scaleY = grown
                    },
                    contentAlignment = Alignment.Center,
                ) {
                    if (focused) Box(Modifier.requiredSize(look.thumbSize + FOCUS_RING).border(2.dp, PagewornTheme.colors.primaryInk, CircleShape))
                    if (look.bead != null) BookThumb(look.bead, enabled) { lift }
                    else ChapterThumb(Modifier.fillMaxSize().alpha(if (enabled) 1f else DISABLED_ALPHA)) { lift }
                }
            }
        },
        track = {
            // The slider lays the bar out between the thumb's two end positions, so a fraction of
            // the bar's own width is where the thumb's centre stands at that fraction of the scale.
            ScrubberBar(
                look, fraction, enabled, filled,
                Modifier.onSizeChanged { size -> trackWidthPx = size.width.toFloat() }
                    .then(if (notches.isEmpty()) Modifier else Modifier.notched(notches, scale, fraction, mark)),
            )
        },
    )
}

/** An ivory bead that stands higher over the page the further it is lifted. Disabled, it lies flat. */
@Composable
private fun BookThumb(@DrawableRes bead: Int, enabled: Boolean, lift: () -> Float) {
    val ink = PagewornTheme.colors.primaryInk
    Image(
        painterResource(bead), null,
        Modifier.fillMaxSize().graphicsLayer {
            shadowElevation = if (enabled) lerp(BEAD_LIFT, BEAD_HELD_LIFT, lift()).toPx() else 0f
            shape = CircleShape
            clip = enabled
            ambientShadowColor = ink
            spotShadowColor = ink
        },
        alpha = if (enabled) 1f else DISABLED_ALPHA,
    )
}

/**
 * A clear lens with a polished bevel. The fine pale edge keeps the ink visible over the ribbon.
 * Lifted, its rim turns oxblood and thickens, and the shadow under it falls lower and spreads.
 */
@Composable
private fun ChapterThumb(modifier: Modifier, lift: () -> Float) {
    val ink = PagewornTheme.colors.primaryInk
    val accent = PagewornTheme.colors.accent
    val highContrast = LocalHighContrast.current
    Canvas(modifier) {
        val lifted = lift()
        val radius = size.minDimension / 2
        val edge = (if (highContrast) lerp(2.dp, 3.dp, lifted) else lerp(1.dp, 2.dp, lifted)).toPx()
        if (!highContrast) {
            // Cast the shadow only at the rim so it does not darken the track inside the lens.
            val shadowCentre = center + Offset(0f, lerp(2.dp, 4.dp, lifted).toPx())
            val reach = radius + lerp(4.dp, 8.dp, lifted).toPx()
            drawCircle(
                Brush.radialGradient(
                    0.68f to Color.Transparent, 0.84f to ink.copy(alpha = 0.28f),
                    // Straight at rest. Lifted, it has faded early and trails off.
                    0.92f to ink.copy(alpha = lerp(0.14f, 0.07f, lifted)), 1f to Color.Transparent,
                    center = shadowCentre, radius = reach,
                ),
                reach, shadowCentre,
            )
            drawCircle(
                Brush.verticalGradient(
                    0f to Color.White.copy(alpha = 0.65f), 0.45f to Color.White.copy(alpha = 0.06f),
                    0.65f to Color.Transparent, 1f to ink.copy(alpha = 0.14f),
                ),
            )
            val bevel = Brush.linearGradient(
                listOf(Color.White, Color.White.copy(alpha = 0.45f), ink.copy(alpha = 0.38f)),
            )
            drawCircle(bevel, radius - 2.dp.toPx(), style = Stroke(2.5.dp.toPx()))
            val inset = 4.dp.toPx()
            drawArc(
                Color.White, 202f, 54f, false, topLeft = Offset(inset, inset),
                size = Size(size.width - 2 * inset, size.height - 2 * inset),
                style = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round),
            )
        }
        val rim = lerp(ink.copy(alpha = if (highContrast) 1f else 0.72f), accent, lifted)
        drawCircle(rim, radius - edge / 2, style = Stroke(edge))
        val halfLine = Offset(0f, 15.dp.toPx())
        drawLine(Color.White.copy(alpha = 0.85f), center - halfLine, center + halfLine, 4.dp.toPx(), StrokeCap.Round)
        drawLine(ink, center - halfLine, center + halfLine, 2.dp.toPx(), StrokeCap.Round)
    }
}

/**
 * A scale's bar: a groove pressed into the paper, with its upper wall in shadow and the paper's
 * grain showing through, filled from its start to the position. The chapter's fill is a length of
 * the oxblood place ribbon. High contrast and a disabled bar fill it flat in [fill].
 */
@Composable
private fun ScrubberBar(look: ScrubberLook, fraction: Float, enabled: Boolean, fill: Color, modifier: Modifier) {
    val resources = LocalResources.current
    val ribbon = remember(resources) { BitmapFactory.decodeResource(resources, R.drawable.pw_ribbon_oxblood).asImageBitmap() }
    val weave = remember(ribbon) { ShaderBrush(ImageShader(ribbon, TileMode.Repeated, TileMode.Clamp)) }
    val textured = !LocalHighContrast.current
    val colors = PagewornTheme.colors
    val groove = colors.secondaryInk.copy(alpha = GROOVE_ALPHA * (if (enabled) 1f else DISABLED_ALPHA))
    val shade = colors.primaryInk.copy(alpha = GROOVE_SHADE_ALPHA)
    Canvas(modifier.fillMaxWidth().height(look.trackHeight)) {
        val bar = Path().apply { addRoundRect(RoundRect(Rect(Offset.Zero, size), CornerRadius(size.height / 2))) }
        clipPath(bar) {
            drawRect(groove)
            if (textured) drawRect(Brush.verticalGradient(0f to shade, GROOVE_SHADE_DEPTH to Color.Transparent))
            val length = size.width * fraction
            val rightToLeft = layoutDirection == LayoutDirection.Rtl
            if (look.fill != BarFill.RIBBON || !textured || !enabled) {
                drawRect(fill, Offset(if (rightToLeft) size.width - length else 0f, 0f), Size(length, size.height))
                return@clipPath
            }
            // The strip is scaled to the bar's height and repeats along it from the bar's start, so
            // a moving position uncovers more of one ribbon rather than sliding it along.
            val strip = size.height / ribbon.height
            translate(left = if (rightToLeft) size.width else 0f) {
                scale(if (rightToLeft) -strip else strip, strip, pivot = Offset.Zero) {
                    drawRect(weave, size = Size(length / strip, ribbon.height.toFloat()))
                }
            }
        }
    }
}

/**
 * Cuts each notch through the filled bar, so the paper shows, and pencils it on the unfilled
 * rest in [mark]. Edges fall on whole pixels, so every notch is as crisp as the next. Like the
 * slider's fill, the bar starts at its right end in a right-to-left layout.
 */
private fun Modifier.notched(notchesMs: List<Long>, scale: LongRange, filledFraction: Float, mark: Color): Modifier =
    graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen).drawWithContent {
        drawContent()
        val width = NOTCH_WIDTH.toPx().roundToInt().coerceAtLeast(1).toFloat()
        val filledTo = size.width * filledFraction
        val rightToLeft = layoutDirection == LayoutDirection.Rtl
        for (notch in notchesMs) {
            val along = notchX(notch, scale, size.width)
            val x = if (rightToLeft) size.width - along else along
            val topLeft = Offset((x - width / 2).roundToInt().toFloat(), 0f)
            val notchSize = Size(width, size.height)
            if (along <= filledTo) drawRect(Color.Black, topLeft, notchSize, blendMode = BlendMode.Clear)
            else drawRect(mark, topLeft, notchSize)
        }
    }

private val THUMB_TARGET = 48.dp
/** A fingertip rolls this far while it rests, too little to mean a move. */
private val FINGER_REST = 2.dp
private val CHAPTER_INSET = 30.dp
private val BOOK_INSET = 20.dp
/** The undo between the bars keeps the 48 dp target every other action has. */
private val UNDO_TARGET = 48.dp
/** How long a finished drag offers the place it left, and the least move that is worth undoing. */
private const val UNDO_OFFER_MS = 10_000L
private const val UNDO_MIN_CHANGE_MS = 1_000L
/** The groove is secondary ink this strong over the paper, the Material track colour with the grain left in. */
private const val GROOVE_ALPHA = 0.22f
/** The shadow on the groove's upper wall, and how far down the bar it fades out. */
private const val GROOVE_SHADE_ALPHA = 0.2f
private const val GROOVE_SHADE_DEPTH = 0.55f
/** Distance from the centre of the book bar to the top of its times. */
private val TIMES_OFFSET = 12.dp
private val FOCUS_RING = 10.dp
/** A bead stands a little proud of its bar, as a key does of the page, and higher in hand. */
private val BEAD_LIFT = 2.dp
private val BEAD_HELD_LIFT = 5.dp
/** A thumb is in hand at once and settles back a little slower, as the keys do. */
private const val THUMB_LIFT_MS = 80
private const val THUMB_SETTLE_MS = 140
private val NOTCH_WIDTH = 2.dp
/** The closest two notches may stand: closer boundaries share the first one's notch. */
private val NOTCH_SPACING = 6.dp
/** Soft enough that a book of many chapters reads as a scale rather than a dashed line. */
private const val NOTCH_MARK_ALPHA = 0.35f
private const val DISABLED_ALPHA = 0.45f
private const val RELEASE_HOLD_MS = 1_000L
