# Pageworn for iPhone

Pageworn runs on iOS 18 and later. Open `Pageworn.xcodeproj` and use the Pageworn scheme. XcodeGen 2.49.0 generated this project from `project.yml`. Run `xcodegen generate` here after changing the file list or settings. The project references the Android art, fonts, sounds, notices and sanitized Audiobookshelf responses directly. Keep the repository together.

## Installation

The app and WidgetKit extension use automatic development signing with Goodvantage (`RY935S6RFA`) and the shared container `group.ch.lkmc.pageworn.goodvantage`. On the development Mac, identify the paired phone with `xcrun devicectl list devices`, then run `DEVICE=<udid> ios/install.sh` from the repository root. The script bypasses the Mac’s signing override only for this build and verifies both team identifiers before installing. It prints its build directory and stops on any build, signature, installation or launch failure. Set `DERIVED_DATA` to an absolute path to reuse a build directory. No store upload is involved.

CarPlay browsing requires an Apple-authorized CarPlay audio provisioning profile. The scene delegate is in `CarLibrary.swift`. Only enable the CarPlay audio entitlement in the app target when the team has approval. System Now Playing controls work independently of that entitlement.

## Listening

Enter your Audiobookshelf address and sign in with the same account for each address. Confirm a private certificate only after comparing its fingerprint with the server. HTTP requires a separate opt-in per address. Library starts with the most recently added book. Pull to refresh. Tap a cover to see details or the download mark to save a book. Tap the red play key to listen and the mini-player to open both timelines and the sleep controls.

The iPhone keeps its own saved places. There is no Android database import, server progress sync or streaming. Removing a download or signing out keeps the saved place. Sign-out also keeps downloads. Account credentials live in Keychain. The private Application Support directory holds the catalog, queue, progress and verified audio. A single atomic index update publishes a verified generation. Incomplete generations stay private until resumed or cancelled. Widget snapshots contain only display information and thumbnails.

AVFoundation probes each local track. Ogg Vorbis and Ogg Opus go through the pinned Xiph decoders and a local AAC conversion before playback. This costs additional time and temporary space and can change audio quality. The original is discarded after publication. The decoder notices are under Settings. Formats and exact seek behavior can differ from Media3.

On iOS 26 and later Pageworn requests continued processing for user downloads. If the OS suspends work, reopening the app resumes eligible jobs. Explicitly paused transfers stay paused.

## Verification

Use Xcode's Test action for the iPhone test target. The Swift package also runs the portable tests on macOS without an iOS runtime. From the repository root, generate the synthetic audio with `python3 fixtures/generate.py` and run `swift test --package-path ios`. Supply `--scratch-path` on the Scratch volume on the development Mac.

To include the loopback integration tests, start the [disposable server](../server-fixture/README.md) and its TLS proxy with `--cert first`. Set `PAGEWORN_TEST_ABS=1 PAGEWORN_TEST_TLS=1` for the Swift test command. The tests use only the disposable listener and browser accounts from the fixture's ignored state. They exercise login, renewal, the library, item expansion, the permission-checked download, decoding, seeking, logout and certificate pinning.

### Port checks on 17 December 2026

- Xcode 27.3 (27C47), iPhoneOS SDK 27.3. The unsigned device build for testing compiled the app, widgets and test bundle. A signed Debug build of Pageworn 1.0 (1) passed signature and team checks for the app and widgets. `devicectl` installed the build over Wi-Fi, verified `ch.lkmc.pageworn` and launched it on the paired iPhone 16 running iOS 26.5.
- The 40 macOS tests covered parts of A01, A03, A05, A09, A10, A13, A14 and A26 using Audiobookshelf 2.38.0 and generated audio. These checks do not establish acceptance on the phone.
- A temporary Catalyst harness checked the sign-in, downloaded and player layouts, a muted transition between local files at 90 seconds, a saved checkpoint, an exact chapter stop at 140 seconds and saved progress after removal.
- Owner checks remain pending for the deployment, phone and car, including lock-screen playback, audio interruptions, VoiceOver, widgets, background transfers, the sleep fade and boundary timing on hardware.
