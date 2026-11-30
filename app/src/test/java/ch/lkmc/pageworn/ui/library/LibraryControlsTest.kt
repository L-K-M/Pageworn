package ch.lkmc.pageworn.ui.library

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ch.lkmc.pageworn.catalog.CatalogSort
import ch.lkmc.pageworn.ui.model.Copy
import ch.lkmc.pageworn.ui.model.LibraryChoice
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertThat
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The line under Library's search field: the library the rows come from, and their order. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
// Text measures as it does on a phone only with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class LibraryControlsTest {
    @get:Rule
    val compose = createComposeRule()

    private val libraries = listOf(LibraryChoice("books", "Audiobooks"), LibraryChoice("main", "Main"))

    @Test
    @Config(qualifiers = "w390dp-h844dp-xhdpi")
    fun theLibraryAndTheOrderShareOneLine() {
        show()

        val library = compose.onNodeWithContentDescription(Copy.LIBRARY_SELECTOR).getUnclippedBoundsInRoot()
        val order = compose.onNodeWithContentDescription(Copy.SORT_LIBRARY).getUnclippedBoundsInRoot()
        assertThat(library.top).isEqualTo(order.top)
        assertThat(library.left).isEqualTo(12.dp)
        assertThat(order.right).isEqualTo(compose.onRoot().getUnclippedBoundsInRoot().right - 12.dp)
    }

    @Test
    @Config(qualifiers = "w320dp-h640dp-xhdpi")
    fun largeTypeOnANarrowPhoneGivesTheOrderALineOfItsOwnAtTheEnd() {
        show(fontScale = 2f)

        val library = compose.onNodeWithContentDescription(Copy.LIBRARY_SELECTOR).getUnclippedBoundsInRoot()
        val order = compose.onNodeWithContentDescription(Copy.SORT_LIBRARY).getUnclippedBoundsInRoot()
        assertThat(order.top).isAtLeast(library.bottom)
        assertThat(order.right).isEqualTo(compose.onRoot().getUnclippedBoundsInRoot().right - 12.dp)
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp-xhdpi")
    fun oneLibraryLeavesTheOrderAloneAtTheEnd() {
        show(libraries.take(1))

        assertThat(compose.onAllNodes(hasContentDescription(Copy.LIBRARY_SELECTOR)).fetchSemanticsNodes()).isEmpty()
        val order = compose.onNodeWithContentDescription(Copy.SORT_LIBRARY).getUnclippedBoundsInRoot()
        assertThat(order.right).isEqualTo(compose.onRoot().getUnclippedBoundsInRoot().right - 12.dp)
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp-xhdpi")
    fun theSelectorNamesTheLibraryAndChangesItFromASheetOfChoices() {
        var chosen: String? = null
        show(onSelectLibrary = { chosen = it })

        compose.onNode(hasContentDescription(Copy.LIBRARY_SELECTOR) and hasStateDescription("Audiobooks")).performClick()
        compose.onNode(isSelectable() and hasText("Audiobooks")).assertIsSelected()
        compose.onNode(isSelectable() and hasText("Main")).performClick()

        assertThat(chosen).isEqualTo("main")
        compose.waitForIdle()
        assertThat(compose.onAllNodes(isSelectable() and hasText("Main")).fetchSemanticsNodes()).isEmpty()
    }

    private fun show(choices: List<LibraryChoice> = libraries, fontScale: Float = 1f, onSelectLibrary: (String) -> Unit = {}) {
        compose.setContent {
            // The test's activity is already running, so the type size comes in with the density.
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                PagewornTheme {
                    LibraryControls(choices, choices.first().id, CatalogSort.DATE_ADDED_NEWEST, onSelectLibrary, {})
                }
            }
        }
    }
}
