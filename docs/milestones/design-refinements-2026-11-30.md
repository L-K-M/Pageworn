# Follow-up report: player, Library header and the smallest widget

Date: 30 November 2026. Target: three notes from the owner, each with a screenshot from their phone:

- “The play view looks a bit undesigned and flat, just a list of widgets.”
- “The library view uses almost half the screen height for the Library header and the search widgets.”
- “The Android home screen widget can be shown very small (good!), but at this size, it looks a bit undesigned and unbalanced.”

The plan changed in the same change: the [interface specification](../02-interface.md), the [screen gallery](../07-screen-gallery.md) and the [asset guide](../08-assets-and-implementation.md).

## 1. Delivered

| Surface | Before | Now |
|---|---|---|
| Player | One centred column of equal rows on the paper, a cover fixed at half the width, and wide gaps wherever height was spare | Three groups. The book: a cover that takes the height the page leaves, up to 62% of the width and 264 dp, in a pool of lamplight, then the title in balanced lines and the author in small capitals. Its place: a pencilled rule with a diamond, the chapter in italic, and both scales with their times close under them and beads from the key faces as thumbs. The deck: a raised sheet at the foot with the keys and, in the same three columns, the utilities between pencil rules. |
| Library | Heading, an outlined selector field labelled Library, search, then a line for Sort alone | Heading, search, then one line with the library at its start and Sort at its end. The selector names the library and opens a sheet of radio choices, like Sort. |
| Now reading, compact | The cover centred in whatever width the key left, so it floated apart from a key at the far edge | Cover and key centred as one pair, 14 dp apart, at every width the arrangement takes. Where the height would make the cover wider than the row allows, the cover gives way and the key keeps its 48 dp. |

At 115% text on a 411 × 914 dp phone, the space above Library's first row shrank by about 77 dp.

| Player | Library | Now reading at 2 × 1 |
|---|---|---|
| ![The player with the cover above the title block, the scales, and the deck of keys and utilities](../evidence/design-player-115-api37.png) | ![Library with search, then the library and Sort on one line](../evidence/design-library-115-api37.png) | ![The compact widget with the cover and Play key centred as a pair](../evidence/design-widget-compact-2x1-api37.png) |

The player and Library were captured at 115% text and the widget at 100%, on the API 37 emulator with demo books.

## 2. Files and design decisions

- `ui/player/PlayerPage.kt` lays the page out. It measures everything but the cover, gives the cover the height left between 112 dp and its largest size, and shares any height past that among the gaps. Too little room keeps the smallest cover and lets the page scroll, so the artwork collapses first, as the specification has always asked. `fitPage` holds the rule as a pure function.
- `ui/player/PlayerScreen.kt` builds the groups. The deck runs on under the navigation bar. The line under Sleep keeps its height when there is no timer, so starting one moves nothing. The title, scales and keys keep to a centred column 560 dp wide in a landscape or tablet window.
- `ui/player/PlayerScrubbers.kt`: the beads are `pw_key_oxblood` at 20 dp and `pw_key_ivory_round` at 14 dp. Each line of times rises 12 dp into the touch height below its bar, which keeps its full 48 dp.
- `ui/theme/Theme.kt` adds the byline (Spectral Medium, `smcp` and `c2sc`, which the bundled Spectral has) and the italic chapter line.
- `ui/library/LibraryControls.kt` holds the line under search and the selector. When the two controls do not fit side by side, Sort takes a line of its own, still at the end.
- `res/layout/pw_widget_reading_compact.xml` centres the cover and the key in a row that wraps them. The cover is that row's weighted child: it keeps the width its height gives it until the row runs out of room, and then it gives way, so the key always keeps its room. A first version spaced the two evenly with weighted spaces, which let a tall widget or wide art push the key out (round 1 of the automated review). `theCompactKeyKeepsItsRoomBesideAnyCover` failed on that version and passes now. A notice still takes the cover's room beside the key.

The status line under search, when the server cannot be reached, is unchanged. Its action still takes a line of its own.

## 3. Builds, tests and targets

JDK 21, AGP 9.5.2, Kotlin 2.4.21, Compose BOM 2026.09.00, Robolectric 4.18.1. The device checks ran on the `pw-api37` AVD: Pixel 7 profile, Google APIs arm64, API 37 (`CE2A.260420.051.A3`), 1080 × 2400 at 420 dpi (411 × 914 dp), and the same AVD at 840 × 1800 (320 × 686 dp). The demo library came from `DemoActivity`, with one book renamed to a long title and a second library added in the emulator's database.

| Check | Target | Result |
|---|---|---|
| New: `PlayerPageFitTest` (the fitting rule), `PlayerLayoutTest` (a large cover with the deck in view, a long title shrinking the cover, 200% text scrolling to the deck), `LibraryControlsTest` (one line, the order's own line at 320 dp and 200% text, one library, the selector's sheet), and two compact spacing cases in `WidgetViewsTest` | Robolectric API 34 | Passed |
| JVM tests and the debug APK, `scripts/build.sh` | Host | 518 tests, none failed or skipped |
| Lint, `:app:lintDebug`, and the androidTest compile | Host | Lint: 0 errors and 56 warnings, none on a changed line. The androidTest sources compile. |
| UI device suite (`ch.lkmc.pageworn.ui`) | API 37 emulator | 32 tests: 31 passed and `ConnectFlowTest` skipped itself without a test server. After the last refactor `PlayerScreenTest`, `VisualChecksTest`, `LargeTextScreensTest` and `DestinationStatesTest` ran again: 13 of 13 passed. |
| By eye: the player at 100%, 115% and 200% text, with a running sleep timer, in landscape and at 320 dp; Library at 115% with two libraries, and at 320 dp at 100% and 200% | API 37 emulator | As described in section 1. In landscape the page scrolls to the deck, as before. |
| Now reading placed from the launcher's picker and resized to 2 × 1 | API 37 emulator, Pixel launcher | The compact arrangement, cover and key centred as a pair |
| Compact arrangement drawn at 110 × 57, 110 × 138, 144 × 120, 150 × 70, 190 × 86 and 300 × 64 dp, with art, a cloth cover and a notice | Robolectric native graphics | A centred pair at each size, with the whole key in view. The notice keeps the width beside the key. |

## 4. Pending owner checks

- **Player on the phone.** Open a book with a long title and one with a short title. Check that the deck and its three utilities are in view without scrolling, and that the cover is as large as the page allows.
- **Library on the phone.** With several libraries, check that the library and Sort share the line under search, and that both open their sheets.
- **The smallest widget on the phone's launcher.** Resize Now reading to its smallest size and check that the cover and key look like one pair.
- The [owner checks](../06-delivery-and-tests.md#owner-checks) stay pending as listed in the earlier reports.
