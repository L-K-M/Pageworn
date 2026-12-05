package ch.lkmc.pageworn.ui.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.performClick
import ch.lkmc.pageworn.core.skip.SkipDirection
import ch.lkmc.pageworn.core.skip.SkipLength
import ch.lkmc.pageworn.core.skip.SkipLengths
import ch.lkmc.pageworn.ui.model.Copy
import ch.lkmc.pageworn.ui.model.SettingsUiState
import ch.lkmc.pageworn.ui.theme.PagewornTheme
import com.google.common.truth.Truth.assertThat
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Settings has a row for each skip key, showing its length, that opens a sheet of the lengths. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SkipSettingsTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun eachSkipKeyHasARowThatOpensItsLengthsAndChoosesOne() {
        var skip by mutableStateOf(SkipLengths())
        val chosen = mutableListOf<Pair<SkipDirection, SkipLength>>()
        compose.setContent {
            PagewornTheme {
                SettingsScreen(
                    SettingsUiState("listener", signedIn = true, versionText = "Pageworn", skip = skip),
                    onBack = {},
                    onOpenAddresses = {},
                    onOpenSleep = {},
                    onSetUiSoundsEnabled = {},
                    onSetSkipLength = { direction, length ->
                        chosen += direction to length
                        skip = skip.with(direction, length)
                    },
                    onSignOut = {},
                    onConfirmSignOut = {},
                    onDismissSignOut = {},
                    onSignIn = {},
                    onExportDiagnostics = {},
                    onOpenLicences = {},
                )
            }
        }

        compose.onNode(hasText("Skip back") and hasText("15 seconds")).assertExists()
        compose.onNode(hasText("Skip forward") and hasText("30 seconds")).assertExists()

        compose.onNode(hasText("Skip back") and hasClickAction()).performClick()
        for (length in SkipLength.entries) compose.onNode(hasText(Copy.seconds(length)) and isSelectable()).assertExists()
        compose.onNode(hasText("15 seconds") and isSelectable()).assertIsSelected()
        compose.onNode(hasText("10 seconds") and isSelectable()).performClick()

        compose.runOnIdle { assertThat(chosen).containsExactly(SkipDirection.BACK to SkipLength.TEN) }
        compose.onAllNodes(isSelectable()).assertCountEquals(0)
        compose.onNode(hasText("Skip back") and hasText("10 seconds")).assertExists()
        compose.onNode(hasText("Skip forward") and hasText("30 seconds")).assertExists()
    }
}
