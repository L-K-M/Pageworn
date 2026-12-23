# UI assets and Android assembly

The [asset manifest](art/manifest.json) lists every individual resource, its exact pixel dimensions or vector viewport, its role and whether it has transparency. Files prefixed `pw_` have Android-compatible resource names. The [screen gallery](07-screen-gallery.md) shows the components in context. The overview below is a contact sheet made from the delivered files. The launcher icon, the gold foil and the ribbon strip were added later and are not on it.

![Examples of the delivered playback controls, woven tabs, drawn utilities, materials and book covers](asset-overview.png)

## Choosing an asset

| Directory | Contents | How to use it |
|---|---|---|
| [skins](art/skins/) | Blank red and ivory key faces, blank flax and red navigation tabs, narrow place ribbon, blank clothbound cover | Place live labels or inlays above the artwork. The PNG includes its edge treatment and transparent cutout. |
| [controls](art/controls/) | Ready-composed Play, Pause, Rewind 15, Forward 30 and Pause download | Quickest way to reproduce the art for a standard button. Change the displayed face from live state, add an accessible name, and apply pressed styling in Compose. |
| [graphite](art/graphite/) | Settings, Chapters, Sleep, Search, Collapse, Download, Check, Speed 1× and More | Each glyph sits on a transparent 128 × 128 canvas. Render with preserved aspect ratio and tint its alpha in the theme’s pencil color. |
| [inlays](art/inlays/) | Play, Pause, Back 15, Forward 30, each in PNG and Android VectorDrawable XML | Use a single vector over a blank face for custom sizes or contrast. Both formats describe the same inlay. |
| [materials](art/materials/) | Three 128 × 128 repeating samples for day paper, night paper and bottle-green cloth; a 256 × 256 gold foil and a 256 × 32 strip of oxblood ribbon | Repeat the sample on its base color. These tiles are mirrored at the edges. Lower opacity until the texture recedes at phone scale. The app has no night theme and does not bundle the night paper. The foil and the ribbon are opaque and drawn at full strength: see [Player deck and binding](#player-deck-and-binding). |
| [demo](art/demo/) | Four illustrated fictional book covers used by the mockups | Use in previews, screenshot tests and development fixtures. Download and cache the listener’s real book art for production. |
| [icon](art/icon/) | The background, foreground and monochrome layers of the launcher icon, each 432 × 432 px, and a 512 × 512 preview | Build the adaptive icon from the three layers as described under [Launcher icon](#launcher-icon). The preview is for the release page and stays out of the app. |

## Copying into Android

Put the chosen bitmap resources in `app/src/main/res/drawable-nodpi/` and assign an explicit size in dp when rendering. Put chosen XML inlays in `app/src/main/res/drawable/`. Use one representation for a given resource basename. In particular, copying both the PNG and XML versions of the same inlay into the same resource configuration causes a duplicate resource. Use the XML for layered Android buttons, or just use the pre-composed controls. Keep the cover examples in a debug/preview source set if the production application has no sample library.

Use a neutral `Image` or untinted `painterResource` for cloth, book art, key faces and complete keys. Material `Icon` tint is appropriate for the single-color pencil marks or an inlay. It would flatten a multicolor skin. Draw skin layers with `contentDescription = null` when the containing control supplies the accessible action. The manifest’s source sizes are raster dimensions, not touch target dimensions.

## Layer recipes

### Navigation bookmarks

1. Paint the green binding behind the footer, continuing behind the navigation inset where appropriate. Keep the interactive tabs above that inset.
2. Give each destination a stable, equally wide tab slot with selectable **Tab** semantics and a minimum 48 dp target. Place `pw_tab_flax.png` in Library and `pw_tab_oxblood.png` in Downloaded. Keep the woven colors attached to the destinations.
3. Size the fabric 112 dp wide with its aspect ratio preserved. Conceal the top under the sheet. Draw the visible fishtail beyond the page edge. Vary the exposed length, 44 dp for the inactive tab and 50 dp for the active tab. Measure it at the centre, from the paper seam to the apex of the fishtail notch (239 of the artwork's 300 px), so the label sits on whole fabric; the tails hang about 16 dp lower and stay inside the 68 dp band. From 150 % text the tab grows to 152 dp wide with 56 dp exposed, and the band to 86 dp. The label stays on one line: when it is wider than the fabric at the current text size it shrinks to fit, down to 10 sp, rather than breaking inside the word. If space is tight, reduce the artwork width before reducing the tap target.
4. Position live, centered labels in the visible rectangular area above the V. Use dark ink on flax and pale ink on red. Apply selected weight and a short dashed pencil underline for extra selection contrast. Translate artwork and label together. Never translate the selection region.
5. Draw five fine page edges with rounded corners over the upper ends of the cloth, and a soft shadow under each tab. When a book is loaded, place the mini-player on the sheet above the seam. It consumes layout height so list items cannot disappear behind it.

### Play, pause and skip

For a standard key, use `pw_play.png`, `pw_pause.png`, `pw_rewind_15.png` or `pw_forward_30.png` inside a native button with the default background removed. For a layered key, place `pw_inlay_play.xml` or `pw_inlay_pause.xml` over `pw_key_oxblood.png`. Apply the dark inlay tint for `pw_key_ivory_round.png`. Put the skip inlays over `pw_key_ivory_skip.png`. The app draws a skip inlay for each length Settings offers. `scripts/skip_inlays.py` writes them in the hand of the delivered Back 15 and Forward 30: the same arrows, their 1, 3, 5 and 0, and a 4 and a 6 drawn with the same pen. Rerun it after changing an arrow, a numeral or the offered lengths. Size the central inlay to about 40–45% of the face width. Keep each face at its own aspect ratio. The round faces are near 1:1 and the skip faces about 1.8:1, so a skip key 44 dp tall is about 80 dp wide. The player mockup draws the skip keys squarer, and the delivered faces set the proportion. Avoid double shadows around pre-shaded art.

| State | Drawing | Behavior and semantics |
|---|---|---|
| Paused / ready | Red face with ivory Play triangle | “Play [title]” or “Resume [title]” |
| Playing | Red face with ivory Pause bars | “Pause [title]” |
| Pressed | Lower face and inlay together 1–2 dp, tighten shadow | Fixed hit box and one media command per tap |
| Focused | High-contrast ring outside the face | Focus and current playback action remain independent |
| Temporarily unavailable | Subdued skin plus a reason where needed | Disable action and expose its disabled state |
| Active transfer | Ivory face with dark Pause bars | “Pause download of [title]” |

On a narrow screen, shrink the drawn face inside a 48 dp tap region. On a large-font screen, wrap or move metadata before shrinking labels. Set the button state from the playback service or transfer coordinator, including when an external control changed it.

### Utility icons, cover and paper

- Render each pencil mask in a 16–28 dp visual area: 28 dp for the player's utilities, 26 dp for Download, and 24 dp for Settings and the player's collapse mark, each with an independent 48 dp target. Tint to the primary ink on paper. Where the player's utilities stand on the binding's cloth, fill the mask with the gold foil instead. Keep the thin internal hatching and enough edge contrast on paper.
- Use `pw_pencil_speed_1x.png` only when the current speed is 1×. Other speeds are live values in a slightly slanted serif. Center the value in the same optical box. Support “Playback speed, 1.25 times” even when compact labels are abbreviated.
- Use `pw_cover_cloth.png` behind live title/author text for missing cover art. Center real cover art with aspect-preserving fit. A narrow `pw_place_ribbon.png` can peek 6–10 dp out of the bottom edge near the spine. Use a single ribbon even when the mockup artwork already shows one.
- Draw normal text, times, search fields, sliders, progress bars/rings, radio selections and dividers natively. The book scrubber's thumb is a small bead of `pw_key_ivory_round` with a soft shadow. Draw the chapter thumb as a clear glass disc over the ribbon, with a bevel, a soft shadow and a fine vertical line at its centre. Keep the outline and line in high contrast and omit the shading. Draw a thumb in hand larger and lifted, the glass with an accent rim, as the [interface specification](02-interface.md#playback-controls) describes. Keep accessibility range actions and dynamic percentages. Lay the paper tile at 55%, mirrored, over the flat paper colour, and the binding cloth at 90%. High contrast drops both. Keep texture away from fine glyph edges where it reduces contrast.

### Player deck and binding

1. End the page in a foot with 24 dp rounded corners and a pencilled edge, and draw five fine page edges below it, each 2.2 dp lower, with the same corners. Leave the page itself clear, so the paper behind it runs on into the foot without a seam.
2. Paint the green binding around the corners and below the edges, as one piece, and continue it under the navigation inset. Lay the cloth tile at 90% and keep 12 dp of clear cloth under the utilities.
3. Stand the three transport keys on the cloth in three equal columns. Their focus rings take the ink on filled accent, since the dark ink would not show on the cloth.
4. Set the utilities on the cloth in the keys' three columns, stamped in gilt: fill their pencil masks and labels with `pw_gilt_foil.png`, repeated at its own pixel size, and draw 1 dp rules of the same foil at 25% between them. A running sleep countdown is live, so it is set in the ink on filled accent rather than stamped. A press washes that pale ink over the utility, where a control on paper gets the dark wash, and focus also draws a 2 dp ring of it around the utility, because a wash alone barely shows on the cloth. High contrast drops the paper and cloth tiles and stamps the utilities in the flat ink on filled accent.

### Player scales

1. Draw each bar as a groove in the paper with round ends: secondary ink at 22% over the page, so the grain shows through, and a shadow of the primary ink at 20% on its upper wall, fading out by 55% of its height.
2. Fill the 8 dp chapter bar from its start to the position with `pw_ribbon_oxblood.png`, scaled to the bar's height and repeated along it from the start, so a moving position uncovers more of one ribbon rather than sliding it. The strip is woven across its width with darker selvedges along both edges. Fill the 5 dp book bar flat in the secondary ink.
3. High contrast drops the shadow and the weave and fills the chapter bar flat in the accent. A disabled bar is filled flat in the secondary ink at 45%, over a groove at 45% of its strength.

Codex drew the foil and the ribbon at the owner's request on 2026-12-05, from the bookcloth, the place ribbon and the Downloaded bookmark. The tiles were then made seamless, the ribbon cut to a whole number of ribs and both held to the tones above.

### Home screen widgets

Layer a widget as cloth with the system’s corner radius, paper above it and three page edges at the paper’s foot. Use `pw_paper_day` and `pw_binding_cloth` at the screens’ opacities. Build keys as the screens do, from `pw_key_oxblood` or `pw_key_ivory_skip` and the vector inlays. Draw each cover in the app as one picture with its crease, shadow, ribbon and, for cloth, lettering: the launcher can draw none of them. Colours are resources without a night variant: the launcher resolves them, and the widgets keep the day paper when the phone is in dark mode.

### Launcher icon

The icon is an open ivory book on bottle-green cloth, with an oxblood play mark on the right-hand page and the place ribbon hanging below the spine. Codex drew it from the app’s name and this artwork at the owner’s request.

Declare one adaptive icon, `ic_launcher.xml` in `app/src/main/res/mipmap-anydpi-v26/`, and use it for both `android:icon` and `android:roundIcon`. Its background is `pw_icon_background.png`, its foreground `pw_icon_foreground.png` and its monochrome layer `pw_icon_monochrome.png`, which Android tints for themed icons. Put the three layers in `mipmap-xxxhdpi/`: each is the full 108 dp canvas at 4 px per dp. The motif stays inside the central 66 dp safe zone, so no launcher mask crops it. With Android 12 as the minimum, the app needs no legacy bitmap icon. Draw the notification’s small icon from the monochrome layer’s shape as a single-color drawable.

## Reviewing implementation

Open each PNG against the same background as its final destination. The blank keys and tabs should show transparent surroundings, including the V-shaped cutout between the tab’s tails. The mask tint should change the pencil strokes without filling their internal holes. Check interrupted transfers, paused and playing, the phone in dark mode, a long translated label, 200% font scaling and a real device’s gesture inset. Check the launcher icon under a round mask, a rounded-square mask and a themed-icon tint. Run V01–V06 in the [delivery checks](06-delivery-and-tests.md).

The artwork is visual reference and reusable component art. The specified Android controls, focus targets, labels and media behavior still require implementation and device validation.
