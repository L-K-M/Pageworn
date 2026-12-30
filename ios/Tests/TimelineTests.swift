import XCTest
@testable import Pageworn

final class TimelineTests: XCTestCase {
    func testAutomaticResumeWaitsForPlaybackOrNavigation() {
        let now = Date()
        let saved = Place(revision: "a", position: 115, saved: now.addingTimeInterval(-86400),
                          kind: .ordinary, finished: false)
        var checkpoint = ResumeCheckpoint()
        for _ in 1...3 {
            checkpoint.begin(at: saved.resume(at: now), saved: saved, requested: nil)
            XCTAssertFalse(checkpoint.accepts(105)) // play
            XCTAssertFalse(checkpoint.accepts(105)) // background flush or pause
        }
        XCTAssertTrue(checkpoint.accepts(106))
        XCTAssertTrue(checkpoint.accepts(105))
        checkpoint.begin(at: 105, saved: saved, requested: nil)
        checkpoint.didNavigate()
        XCTAssertTrue(checkpoint.accepts(105))
        checkpoint.begin(at: 105, saved: saved, requested: 105)
        XCTAssertTrue(checkpoint.accepts(105))
    }

    private let minute = 60.0

    private func marker(_ start: Double, _ end: Double? = nil, _ title: String? = nil) -> Marker {
        Marker(start: start, end: end, title: title)
    }

    private func ranges(_ timeline: Timeline) -> [[Double]] {
        timeline.segments.map { [$0.start, $0.end] }
    }

    private func boundaryTimeline() throws -> Timeline {
        try Timeline(
            durations: [90, 120], titles: ["Track A", "Track B"],
            server: [
                marker(0, 75, "One"), marker(75, 140, "Two"), marker(140, 210, "Three"),
            ])
    }

    func testChapterTwoPlusFortySecondsIsInTrackB() throws {
        let timeline = try boundaryTimeline()
        let position = timeline.segments[1].start + 40
        XCTAssertEqual(position, 115)
        XCTAssertEqual(timeline.trackIndex(at: position), 1)
        XCTAssertEqual(timeline.starts, [0, 90])
    }

    func testInternalTrackEdgeSelectsFollowingTrackAtZero() throws {
        let timeline = try boundaryTimeline()
        XCTAssertEqual(timeline.trackIndex(at: 90), 1)
        XCTAssertEqual(timeline.trackIndex(at: 89.999), 0)
    }

    func testSeekTargetsSelectTheRightIntervals() throws {
        let timeline = try boundaryTimeline()
        XCTAssertEqual(timeline.index(at: 75), 1)
        XCTAssertEqual(timeline.trackIndex(at: 75), 0)
        XCTAssertEqual(timeline.index(at: 90), 1)
        XCTAssertEqual(timeline.trackIndex(at: 90), 1)
        XCTAssertEqual(timeline.index(at: 140), 2)
        XCTAssertEqual(timeline.trackIndex(at: 140), 1)
        XCTAssertEqual(timeline.index(at: 210), 2)
        XCTAssertEqual(timeline.index(at: 209.999), 2)
    }

    func testExternalSeeksAreClampedToTheEdition() throws {
        let timeline = try boundaryTimeline()
        XCTAssertEqual(timeline.trackIndex(at: -5), 0)
        XCTAssertEqual(timeline.trackIndex(at: 400), 1)
        XCTAssertEqual(timeline.index(at: 400), 2)
        XCTAssertEqual(timeline.next(at: 400), nil)
    }

    func testChapterCommandsFollowTheCarRules() throws {
        let timeline = try boundaryTimeline()
        XCTAssertEqual(timeline.next(at: 115), 140)
        XCTAssertEqual(timeline.next(at: 150), nil)
        XCTAssertEqual(timeline.previous(at: 115), 75)
        XCTAssertEqual(timeline.previous(at: 77), 0)
        XCTAssertEqual(timeline.previous(at: 1), 0)
    }

    func testDivisionFallsBackToTracksThenTenMinuteParts() throws {
        let multi = try Timeline(durations: [90, 120], titles: ["Track A", "Track B"])
        XCTAssertEqual(multi.division, "Tracks")
        XCTAssertEqual(ranges(multi), [[0, 90], [90, 210]])
        XCTAssertEqual(multi.segments.map(\.title), ["Track A", "Track B"])
        XCTAssertEqual(multi.next(at: 10), 90)

        let short = try Timeline(durations: [150])
        XCTAssertEqual(short.division, "Parts")
        XCTAssertEqual(ranges(short), [[0, 150]])
        XCTAssertEqual(short.next(at: 10), nil)
    }

    func testSingleFileWithoutChaptersIsPartsOfTenMinutes() throws {
        let book = try Timeline(durations: [25 * minute])
        XCTAssertEqual(ranges(book), [[0, 10 * minute], [10 * minute, 20 * minute], [20 * minute, 25 * minute]])
        XCTAssertEqual(book.segments.map(\.title), ["Part 1", "Part 2", "Part 3"])
        XCTAssertTrue(book.segments.allSatisfy(\.generated))
        XCTAssertEqual(book.index(at: 10 * minute - 0.001), 0)
        XCTAssertEqual(book.index(at: 10 * minute), 1)
        XCTAssertEqual(book.index(at: 25 * minute), 2)
        XCTAssertEqual(book.next(at: 12 * minute), 20 * minute)
        XCTAssertEqual(book.previous(at: 10 * minute + 2), 0)
    }

    func testLastPartIsTheRemainderUnlessThatIsNoise() throws {
        XCTAssertEqual(try Timeline(durations: [20 * minute]).segments.map(\.end), [10 * minute, 20 * minute])
        XCTAssertEqual(
            try Timeline(durations: [20 * minute + 0.999]).segments.map(\.end), [10 * minute, 20 * minute + 0.999])
        XCTAssertEqual(
            try Timeline(durations: [20 * minute + 1]).segments.map(\.end), [10 * minute, 20 * minute, 20 * minute + 1])
        XCTAssertEqual(try Timeline(durations: [0.5]).segments.map(\.end), [0.5])
        XCTAssertEqual(try Timeline(durations: [260 * minute]).segments.count, 26)
    }

    func testOneChapterAroundTheWholeBookIsNoChapters() throws {
        let whole = [marker(0, 1500, "The whole book")]
        let file = try Timeline(durations: [25 * minute], server: whole)
        XCTAssertEqual(file.division, "Parts")
        XCTAssertEqual(file.segments.count, 3)

        let files = try Timeline(durations: [90, 120], server: [marker(0, 210, "The whole book")])
        XCTAssertEqual(files.division, "Tracks")
        XCTAssertEqual(files.segments.count, 2)
    }

    func testInputsRoundOnceToMilliseconds() throws {
        XCTAssertEqual(try Timeline(durations: [75.0004]).duration, 75)
        XCTAssertEqual(try Timeline(durations: [75.0005]).duration, 75.001)
        XCTAssertEqual(try Timeline(durations: [36_000.123]).duration, 36_000.123)
        let timeline = try Timeline(durations: [210], server: [marker(0.0004, 75.0005, "One")])
        XCTAssertEqual(timeline.segments.first?.end, 75.001)
    }

    func testMalformedDurationsAndUnboundedPartsAreRejected() {
        XCTAssertThrowsError(try Timeline(durations: []))
        XCTAssertThrowsError(try Timeline(durations: [0]))
        XCTAssertThrowsError(try Timeline(durations: [-1]))
        XCTAssertThrowsError(try Timeline(durations: [.nan]))
        XCTAssertThrowsError(try Timeline(durations: [.infinity]))
        XCTAssertThrowsError(try Timeline(durations: [7_000_000]))
    }

    func testMalformedServerListIsValidatedAgainstTheBook() throws {
        let timeline = try Timeline(
            durations: [90, 120],
            server: [
                marker(0, 75), marker(75, 150), marker(140, 300), marker(140, 300), marker(250, 300),
            ])
        XCTAssertEqual(timeline.division, "Chapters")
        XCTAssertEqual(ranges(timeline), [[0, 75], [75, 140], [140, 210]])
        XCTAssertFalse(timeline.segments.contains { $0.generated })
    }

    func testUncoveredAudioBecomesOpeningAndInterludes() throws {
        let timeline = try Timeline(durations: [90, 120], server: [marker(30, 75, "Alpha"), marker(100, 150, "Beta")])
        XCTAssertEqual(ranges(timeline), [[0, 30], [30, 75], [75, 100], [100, 150], [150, 210]])
        XCTAssertEqual(timeline.segments.map(\.title), ["Opening", "Alpha", "Interlude", "Beta", "Interlude"])
        XCTAssertEqual(timeline.segments.map(\.generated), [true, false, true, false, true])
        XCTAssertEqual(timeline.index(at: 80), 2)
        XCTAssertEqual(timeline.next(at: 80), 100)
    }

    func testEditedServerListWinsAndEmbeddedMarkersAreNeverMixedIn() throws {
        let embedded = [
            [marker(0, 100, "The Orchard Gate"), marker(100, 200, "Under the Pear Tree"), marker(200, 300, "Moonrise")]
        ]
        let timeline = try Timeline(
            durations: [300], server: [marker(0, 120, "Part One"), marker(120, 300, "Part Two")], embedded: embedded)
        XCTAssertEqual(ranges(timeline), [[0, 120], [120, 300]])
        XCTAssertEqual(timeline.segments.map(\.title), ["Part One", "Part Two"])
    }

    func testEmbeddedMarkersAreImportedWhenTheServerListIsUnusable() throws {
        let embedded = [
            [marker(0, 100, "The Orchard Gate"), marker(100, 200, "Under the Pear Tree"), marker(200, 300, "Moonrise")]
        ]
        let removed = try Timeline(durations: [300], embedded: embedded)
        XCTAssertEqual(removed.division, "Chapters")
        XCTAssertEqual(ranges(removed), [[0, 100], [100, 200], [200, 300]])
        XCTAssertEqual(removed.segments.map(\.title), ["The Orchard Gate", "Under the Pear Tree", "Moonrise"])

        let stale = try Timeline(durations: [300], server: [marker(400, 500)], embedded: embedded)
        XCTAssertEqual(stale.division, "Chapters")
        XCTAssertEqual(stale.segments.map(\.title), ["The Orchard Gate", "Under the Pear Tree", "Moonrise"])
    }

    func testEmbeddedPerFileTimesBecomeAbsoluteAndMissingTitlesAreNumbered() throws {
        let embedded = [
            [marker(0), marker(45)],
            [marker(0, nil, "Second file")],
        ]
        let timeline = try Timeline(durations: [90, 120], embedded: embedded)
        XCTAssertEqual(ranges(timeline), [[0, 45], [45, 90], [90, 210]])
        XCTAssertEqual(timeline.segments.map(\.title), ["Chapter 1", "Chapter 2", "Second file"])
    }

    func testMissingEndsUseNextStartOrBookEnd() throws {
        let timeline = try Timeline(durations: [210], server: [marker(0, nil, "A"), marker(90, nil, "B")])
        XCTAssertEqual(ranges(timeline), [[0, 90], [90, 210]])
    }

    func testEmptyAndReversedIntervalsAreDropped() throws {
        let timeline = try Timeline(durations: [210], server: [marker(0, 0), marker(10, 5), marker(20, 100, "Real")])
        XCTAssertEqual(timeline.segments.map(\.title), ["Opening", "Real", "Interlude"])
    }

    func testRoundingNoiseIsClosedNotTurnedIntoInterludes() throws {
        let timeline = try Timeline(
            durations: [210],
            server: [
                marker(0.002, 74.998, "One"), marker(75.001, 139.999, "Two"), marker(140, 209.997, "Three"),
            ])
        XCTAssertEqual(ranges(timeline), [[0, 75.001], [75.001, 140], [140, 210]])
        XCTAssertFalse(timeline.segments.contains { $0.generated })
    }

    func testEncoderPaddingAtTheEndOfEachFileIsNotAChapter() throws {
        let perFile = [marker(0, 30, "Start"), marker(30, 60, "Middle")]
        let timeline = try Timeline(durations: [60.029, 60.029], embedded: [perFile, perFile])
        XCTAssertEqual(ranges(timeline), [[0, 30], [30, 60.029], [60.029, 90.029], [90.029, 120.058]])
        XCTAssertFalse(timeline.segments.contains { $0.generated })
    }

    func testGapOfASecondIsStillANavigableSegment() throws {
        let timeline = try Timeline(durations: [210], server: [marker(0, 74, "One"), marker(75, 209.001, "Two")])
        XCTAssertEqual(timeline.segments.map(\.title), ["One", "Interlude", "Two"])
        XCTAssertEqual(timeline.segments.last?.end, 210)
    }

    func testFileListOfMp3FilesIsRecognisedDespiteTheirPadding() throws {
        let server = [marker(0, 60, "01"), marker(60, 120, "02"), marker(120, 180, "03")]
        let timeline = try Timeline(durations: [60.029, 60.029, 60.029], server: server)
        XCTAssertEqual(timeline.division, "Tracks")
        XCTAssertEqual(timeline.segments.map(\.title), ["01", "02", "03"])
    }

    func testNoMarkersGivesAnEmptyMapAndTrackOrdinals() throws {
        let timeline = try Timeline(durations: [90, 120], embedded: [[], []])
        XCTAssertEqual(timeline.division, "Tracks")
        XCTAssertEqual(timeline.segments.map(\.title), ["Track 1", "Track 2"])
    }

    func testDuplicateStartsKeepTheFirstEntry() throws {
        let timeline = try Timeline(
            durations: [100], server: [marker(0, 50, "First"), marker(0, 80, "Second"), marker(50, 100, "Third")])
        XCTAssertEqual(timeline.segments.map(\.title), ["First", "Third"])
    }

    func testServerListThatRestatesTheFilesListsTracksWithItsTitles() throws {
        let timeline = try Timeline(
            durations: [90, 120], server: [marker(0, 90, "01-part"), marker(90, 210, "02-part")])
        XCTAssertEqual(timeline.division, "Tracks")
        XCTAssertEqual(timeline.segments.map(\.title), ["01-part", "02-part"])
    }

    func testServerListWithItsOwnBoundsStaysAChapterList() throws {
        let timeline = try Timeline(durations: [90, 120], server: [marker(0, 75, "One"), marker(75, 210, "Two")])
        XCTAssertEqual(timeline.division, "Chapters")
        XCTAssertEqual(timeline.segments.map(\.title), ["One", "Two"])
    }

    func testSingleFileBookWithOneServerChapterFallsBackToParts() throws {
        let timeline = try Timeline(durations: [150], server: [marker(0, 150, "Whole")])
        XCTAssertEqual(timeline.division, "Parts")
        XCTAssertEqual(timeline.segments.map(\.title), ["Part 1"])
    }

    func testNonfiniteMarkersAreIgnored() throws {
        let timeline = try Timeline(
            durations: [90, 120],
            server: [
                marker(.nan, 10, "Bad"), marker(0, .nan, "Bad"), marker(0, 90, "Good"), marker(90, 210, "End"),
            ])
        XCTAssertEqual(timeline.division, "Tracks")
        XCTAssertEqual(timeline.segments.map(\.title), ["Good", "End"])
    }

    func testResumeRewindOrdinaryStops() {
        let saved = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(place(115, .ordinary, saved).resume(at: saved.addingTimeInterval(4 * minute + 59)), 115)
        XCTAssertEqual(place(120, .ordinary, saved).resume(at: saved.addingTimeInterval(5 * minute)), 110)
        XCTAssertEqual(place(8, .ordinary, saved).resume(at: saved.addingTimeInterval(10 * minute)), 0)
        XCTAssertEqual(place(115, .ordinary, saved).resume(at: saved.addingTimeInterval(10 * minute)), 105)
        XCTAssertEqual(place(140, .exact, saved).resume(at: saved.addingTimeInterval(10 * minute)), 140)
    }

    func testResumeRewindTimedStops() {
        let saved = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(place(600, .timed, saved).resume(at: saved.addingTimeInterval(4 * minute)), 600)
        XCTAssertEqual(place(600, .timed, saved).resume(at: saved.addingTimeInterval(5 * minute)), 300)
        XCTAssertEqual(place(600, .timed, saved).resume(at: saved.addingTimeInterval(8 * 60 * minute)), 300)
        XCTAssertEqual(place(200, .timed, saved).resume(at: saved.addingTimeInterval(10 * minute)), 0)
        XCTAssertEqual(place(700, .exact, saved).resume(at: saved.addingTimeInterval(10 * minute)), 700)
        XCTAssertEqual(place(600, .ordinary, saved).resume(at: saved.addingTimeInterval(10 * minute)), 590)
    }

    func testChapterStopResumesExactlyAfterEightHours() {
        let saved = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(place(140, .exact, saved).resume(at: saved.addingTimeInterval(8 * 60 * minute)), 140)
    }

    func testClockMovedBackwardsCountsAsNoRest() {
        let saved = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(place(115, .ordinary, saved).resume(at: saved.addingTimeInterval(-60 * minute)), 115)
    }

    func testFinishedBookStartsFromTheBeginning() {
        let saved = Date(timeIntervalSince1970: 1_000_000)
        var savedPlace = place(210, .exact, saved)
        savedPlace.finished = true
        XCTAssertEqual(savedPlace.resume(at: saved), 0)
    }

    private func place(_ position: Double, _ kind: StopKind, _ saved: Date) -> Place {
        Place(revision: "revision", position: position, saved: saved, kind: kind, finished: false)
    }
}
