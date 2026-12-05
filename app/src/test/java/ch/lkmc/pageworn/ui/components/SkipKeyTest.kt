package ch.lkmc.pageworn.ui.components

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import android.content.Context
import ch.lkmc.pageworn.core.skip.SkipDirection
import ch.lkmc.pageworn.core.skip.SkipLength
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertWithMessage
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A skip key wears the numeral of its length and is named for it. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SkipKeyTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun everyLengthHasItsOwnInlayInEachDirection() {
        val resources = ApplicationProvider.getApplicationContext<Context>().resources
        for (direction in SkipDirection.entries) {
            for (length in SkipLength.entries) {
                val name = resources.getResourceEntryName(skipInlay(direction, length))
                assertWithMessage("$direction $length").that(name).isEqualTo("pw_inlay_${direction.name.lowercase()}_${length.seconds}")
            }
        }
    }

    @Test
    fun aKeyIsNamedForItsLength() {
        compose.setContent { PagewornTheme { SkipKey(SkipDirection.BACK, SkipLength.TEN, width = 80.dp, onClick = {}) } }

        compose.onNodeWithContentDescription("Back 10 seconds").assertExists()
    }
}
