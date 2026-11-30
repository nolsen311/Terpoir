// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.journal

import androidx.activity.compose.BackHandler
import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.terpoir.R

/**
 * The first-run tour of the home screen (maintainer, 2026-11-30, option C
 * of three prototypes): the real screen, dimmed, with a ring over one
 * control at a time and a short bubble saying what it does. "Skip tour" is
 * on every step; the last step offers a sample session that is never
 * saved. It shows once, after setup, and again from Settings, "Show me
 * around".
 */
enum class TourTarget {
    NEW_ENTRY, PRODUCTS_TAB, SETTINGS_TAB,

    // The Products tour's (docs/design-decisions.md, "One add button").
    SHELF_LISTS, SHELF_ADD, SHELF_STRAINS,
}

/** One step: what it rings (none for the closing step) and its words. */
data class TourStep(val target: TourTarget?, @StringRes val title: Int, @StringRes val body: Int)

/** The steps, in order; the last rings nothing and offers the sample session. */
val TOUR_STEPS = listOf(
    TourStep(TourTarget.NEW_ENTRY, R.string.tour_entry_title, R.string.tour_entry_body),
    TourStep(TourTarget.PRODUCTS_TAB, R.string.tour_products_title, R.string.tour_products_body),
    TourStep(TourTarget.SETTINGS_TAB, R.string.tour_settings_title, R.string.tour_settings_body),
    TourStep(null, R.string.tour_try_title, R.string.tour_try_body),
)

/**
 * The Products tour, the first time the tab opens: the lists (and swiping
 * between them), the + button (with Label or Receipt in a new product), and
 * the offline strain catalog. Its last step closes it; it has no sample.
 */
val PRODUCTS_TOUR_STEPS = listOf(
    TourStep(TourTarget.SHELF_LISTS, R.string.shelf_tour_lists_title, R.string.shelf_tour_lists_body),
    TourStep(TourTarget.SHELF_ADD, R.string.shelf_tour_add_title, R.string.shelf_tour_add_body),
    TourStep(TourTarget.SHELF_STRAINS, R.string.shelf_tour_strains_title, R.string.shelf_tour_strains_body),
)

/** Where each ringed control is on screen, in root coordinates. */
@Stable
class TourSpots {
    internal val bounds = mutableStateMapOf<TourTarget, Rect>()
}

/** Marks this control as [target], so the tour can ring it. */
fun Modifier.tourTarget(spots: TourSpots, target: TourTarget): Modifier =
    onGloballyPositioned { spots.bounds[target] = it.boundsInRoot() }

/**
 * Whether the bubble goes above the ringed control: when the control sits
 * in the lower half of the screen, which every ringed control on the home
 * screen does.
 */
fun bubbleAbove(targetCenterY: Float, screenHeight: Float): Boolean = targetCenterY > screenHeight / 2

/**
 * The tour over the home screen. Taps outside the bubble do nothing, so the
 * screen underneath can't be changed mid-tour; Back skips it.
 */
@Composable
fun HomeTour(spots: TourSpots, steps: List<TourStep>, onDone: () -> Unit, onSample: (() -> Unit)?) {
    var index by remember { mutableIntStateOf(0) }
    val step = steps[index]
    val last = index == steps.lastIndex
    BackHandler(onBack = onDone)
    // Targets are measured in the root's coordinates, but this overlay can
    // start lower (below the status bar), so they're moved into its own.
    var origin by remember { mutableStateOf(Offset.Zero) }
    val hole = step.target?.let { spots.bounds[it] }?.translate(-origin)
    val ring = MaterialTheme.colorScheme.inversePrimary
    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .onGloballyPositioned { origin = it.positionInRoot() }
            .pointerInput(Unit) { detectTapGestures { } },
    ) {
        val density = LocalDensity.current
        val pad = with(density) { 8.dp.toPx() }
        val box = hole?.inflate(pad)
        val cutout = box?.let { RoundRect(it, CornerRadius(with(density) { 20.dp.toPx() })) }
        Canvas(Modifier.fillMaxSize()) {
            val dim = Path().apply {
                fillType = PathFillType.EvenOdd
                addRect(Rect(0f, 0f, size.width, size.height))
                cutout?.let { addRoundRect(it) }
            }
            drawPath(dim, Color.Black.copy(alpha = 0.62f))
            cutout?.let {
                drawPath(Path().apply { addRoundRect(it) }, ring, style = Stroke(width = 3.dp.toPx()))
            }
        }
        val heightPx = with(density) { maxHeight.toPx() }
        val placement = when {
            box == null -> Modifier.align(Alignment.Center)
            bubbleAbove(box.center.y, heightPx) ->
                Modifier.align(Alignment.BottomCenter).padding(bottom = with(density) { (heightPx - box.top).toDp() } + 12.dp)
            else -> Modifier.align(Alignment.TopCenter).padding(top = with(density) { box.bottom.toDp() } + 12.dp)
        }
        TourBubble(
            step = step,
            counter = stringResource(R.string.tour_counter, index + 1, steps.size),
            last = last,
            modifier = placement.padding(horizontal = 16.dp),
            onNext = { index++ },
            onSkip = onDone,
            onSample = onSample,
        )
    }
}

@Composable
private fun TourBubble(
    step: TourStep,
    counter: String,
    last: Boolean,
    modifier: Modifier,
    onNext: () -> Unit,
    onSkip: () -> Unit,
    onSample: (() -> Unit)?,
) {
    val tourTitle = stringResource(R.string.tour_pane)
    Surface(
        modifier = modifier
            .widthIn(max = 420.dp)
            .fillMaxWidth()
            .semantics { paneTitle = tourTitle },
        shape = MaterialTheme.shapes.extraLarge,
        color = MaterialTheme.colorScheme.inverseSurface,
        contentColor = MaterialTheme.colorScheme.inverseOnSurface,
        tonalElevation = 6.dp,
        shadowElevation = 6.dp,
    ) {
        Column(
            Modifier
                .padding(start = 20.dp, end = 12.dp, top = 16.dp, bottom = 8.dp)
                .semantics { liveRegion = LiveRegionMode.Polite },
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(counter, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.inversePrimary)
            Text(stringResource(step.title), style = MaterialTheme.typography.titleLarge)
            Text(stringResource(step.body), style = MaterialTheme.typography.bodyMedium)
            Row(
                Modifier.fillMaxWidth().padding(top = 4.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (last && onSample != null) {
                    TextButton(onClick = onSkip) { Text(stringResource(R.string.tour_done), color = MaterialTheme.colorScheme.inverseOnSurface) }
                    Button(onClick = onSample) { Text(stringResource(R.string.tour_try_sample)) }
                } else if (last) {
                    Spacer(Modifier.weight(1f))
                    Button(onClick = onSkip) { Text(stringResource(R.string.tour_got_it)) }
                } else {
                    TextButton(onClick = onSkip) { Text(stringResource(R.string.tour_skip), color = MaterialTheme.colorScheme.inverseOnSurface) }
                    Button(onClick = onNext) { Text(stringResource(R.string.tour_next)) }
                }
            }
        }
    }
}

/** The home screen, with [steps] of a tour over the whole of it while [showing]. */
@Composable
fun TourHost(
    spots: TourSpots,
    showing: Boolean,
    onDone: () -> Unit,
    onSample: (() -> Unit)?,
    steps: List<TourStep> = TOUR_STEPS,
    content: @Composable () -> Unit,
) {
    Box(Modifier.fillMaxSize()) {
        content()
        // Keyed by the steps, so a second tour starts at its first step.
        if (showing) key(steps) { HomeTour(spots, steps, onDone, onSample) }
    }
}
