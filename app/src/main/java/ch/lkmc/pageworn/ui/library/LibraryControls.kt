package ch.lkmc.pageworn.ui.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.R
import ch.lkmc.pageworn.catalog.CatalogSort
import ch.lkmc.pageworn.ui.components.PaperSheet
import ch.lkmc.pageworn.ui.components.PencilIcon
import ch.lkmc.pageworn.ui.components.RadioRow
import ch.lkmc.pageworn.ui.components.TapFeel
import ch.lkmc.pageworn.ui.components.feedbackClickable
import ch.lkmc.pageworn.ui.model.Copy
import ch.lkmc.pageworn.ui.model.LibraryChoice
import ch.lkmc.pageworn.ui.theme.PagewornTheme

/**
 * The line under the search field: the library the rows come from, when there are several, and
 * the order they are in. They share the line where the width allows, the order at its end; where it
 * does not, the order takes a line of its own, still at the end.
 */
@Composable
internal fun LibraryControls(libraries: List<LibraryChoice>, selectedLibraryId: String?, sort: CatalogSort, onSelectLibrary: (String) -> Unit, onSelectSort: (CatalogSort) -> Unit) {
    Layout(
        content = {
            if (libraries.size > 1) LibrarySelector(libraries, selectedLibraryId, onSelectLibrary)
            LibrarySortControl(sort, onSelectSort)
        },
        modifier = Modifier.fillMaxWidth().padding(horizontal = CONTROLS_INSET),
    ) { measurables, constraints ->
        val placeables = measurables.map { it.measure(constraints.copy(minWidth = 0, minHeight = 0)) }
        val shareLine = placeables.sumOf { it.width } <= constraints.maxWidth
        val height = if (shareLine) placeables.maxOf { it.height } else placeables.sumOf { it.height }
        layout(constraints.maxWidth, height) {
            var y = 0
            placeables.forEachIndexed { index, placeable ->
                val atEnd = index == placeables.lastIndex
                val top = if (shareLine) (height - placeable.height) / 2 else y
                placeable.placeRelative(if (atEnd) constraints.maxWidth - placeable.width else 0, top)
                y += placeable.height
            }
        }
    }
}

/** Names the library the rows come from, and opens the sheet that changes it. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LibrarySelector(libraries: List<LibraryChoice>, selectedLibraryId: String?, onSelect: (String) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    val current = libraries.firstOrNull { it.id == selectedLibraryId }?.name ?: Copy.CHOOSE_LIBRARY
    Row(
        Modifier.heightIn(min = 48.dp).clip(CONTROL_SHAPE).feedbackClickable(Role.Button, TapFeel.LIGHT) { open = true }
            .semantics {
                contentDescription = Copy.LIBRARY_SELECTOR
                stateDescription = current
            }
            .padding(horizontal = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(current, color = PagewornTheme.colors.primaryInk, style = PagewornTheme.type.rowTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
        PencilIcon(R.drawable.pw_pencil_collapse, null, 16.dp)
    }
    if (!open) return
    PaperSheet(Copy.LIBRARY_SELECTOR, rememberModalBottomSheetState(skipPartiallyExpanded = true), { open = false }) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 22.dp, end = 22.dp, bottom = 12.dp).selectableGroup()) {
            libraries.forEach { choice ->
                RadioRow(choice.name, choice.id == selectedLibraryId) {
                    open = false
                    onSelect(choice.id)
                }
            }
        }
    }
}

/** The controls' own padding lines their text up with the heading and rows, 20 dp in. */
private val CONTROLS_INSET = 12.dp
internal val CONTROL_SHAPE = RoundedCornerShape(10.dp)
