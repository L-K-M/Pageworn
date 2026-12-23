# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Android audiobook player for one listener's Audiobookshelf library, with
  library selection, remote catalog browsing, downloaded-book shelves, book
  details, Android Auto browsing, and a custom player interface.
- Durable offline catalog publication and resumable edition transfers with
  integrity validation, cancellation, removal, repair, and recovery behavior.
- Playback with chapter-aware progress, rewinds, exact sleep-timer stops,
  system media controls, notification handling, playback-speed controls, and
  interruption recovery.
- Interface polish including cover grids, large-text layouts, press feedback,
  optional interface sounds, and an in-app dependency and asset license list.
- Skip lengths chosen in Settings: 5, 10, 15, 30, 45 or 60 seconds back and
  forward. The keys' numerals, the widgets, the notification, the car and the
  accessibility actions follow the choice.
- Project tooling: reproducible Gradle build and release scripts, CI and
  tag-triggered signed-release workflows, Dependabot, the GLM/StepFun review
  workflow, and agent instructions.
- Undo for a position change: after a drag on either timeline moves the
  place by a second or more, Undo offers the place it left for ten
  seconds.
- Shake the phone to play again after a sleep timer stops the book. The
  accelerometer is watched only while the book waits for it.

### Changed

- The chapter timeline has a large, clear glass thumb. A fine vertical
  line marks your exact position, and the ribbon shows through the glass.
- Both timelines take hold of their thumb as soon as you touch it. The thumb
  lifts while you hold it and follows your finger without a jump. Touching it
  without moving it leaves your place alone.
- Dragging a thumb inward from either end of a timeline no longer sets off
  Android's back gesture. On iPhone, a quick drag keeps its Undo offer.
- Sleep fades out over 7.5 seconds. A timed stop moves the play position
  back ten seconds so you can hear the last words again.
- The upper timeline in the player has a taller touch target.

- The player's page ends in rounded corners on the cloth of the binding,
  as the library's does, and the keys and utilities stand on the cloth.
  The utilities are stamped in gold foil, as the lettering on a spine.
- The player's two bars are grooves pressed into the paper, and the
  chapter's is filled with a length of the oxblood place ribbon.
