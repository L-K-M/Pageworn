import Foundation

struct Marker: Codable, Equatable {
    var start: Double
    var end: Double?
    var title: String?
}

struct Segment: Codable, Identifiable, Equatable {
    var start: Double
    var end: Double
    var title: String
    var generated: Bool
    var id: Double { start }
}

struct Timeline: Codable, Equatable {
    let starts: [Double]
    let duration: Double
    let segments: [Segment]
    let division: String

    init(durations: [Double], titles: [String?] = [], server: [Marker] = [], embedded: [[Marker]] = []) throws {
        guard !durations.isEmpty else { throw TimelineFailure.malformed }
        let lengths = try durations.map { value -> Int64 in
            guard let milliseconds = TimelineMath.milliseconds(value), milliseconds > 0 else {
                throw TimelineFailure.malformed
            }
            return milliseconds
        }

        var trackStarts: [Int64] = []
        var duration = 0 as Int64
        for length in lengths {
            let (end, overflow) = duration.addingReportingOverflow(length)
            guard !overflow else { throw TimelineFailure.malformed }
            trackStarts.append(duration)
            duration = end
        }

        let rawServer = server.compactMap { RawMarker($0) }
        var chapters: [ChapterSpan] = []
        var trackTitles = titles
        if TimelineMath.isFileList(duration: duration, server: rawServer, trackStarts: trackStarts) {
            trackTitles = TimelineMath.fileListTitles(server: rawServer)
        } else {
            let serverChapters = TimelineMath.validated(duration: duration, raw: rawServer)
            if !serverChapters.isEmpty {
                chapters = TimelineMath.withGeneratedSegments(duration: duration, intervals: serverChapters)
            } else {
                let rawEmbedded = embedded.enumerated().flatMap { pair in
                    let track = pair.offset
                    return pair.element.compactMap {
                        RawMarker($0, offset: track < trackStarts.count ? trackStarts[track] : 0)
                    }
                }
                let embeddedChapters = TimelineMath.validated(duration: duration, raw: rawEmbedded)
                if !embeddedChapters.isEmpty {
                    chapters = TimelineMath.withGeneratedSegments(duration: duration, intervals: embeddedChapters)
                }
            }
        }

        let navigation: [Segment]
        let division: String
        if chapters.count > 1 {
            division = "Chapters"
            navigation = chapters.map { chapter in
                Segment(
                    start: TimelineMath.seconds(chapter.start), end: TimelineMath.seconds(chapter.end),
                    title: chapter.title, generated: chapter.generated)
            }
        } else if lengths.count > 1 {
            division = "Tracks"
            navigation = lengths.indices.map { index in
                let end = index + 1 < trackStarts.count ? trackStarts[index + 1] : duration
                let title =
                    TimelineMath.cleaned(index < trackTitles.count ? trackTitles[index] : nil) ?? "Track \(index + 1)"
                return Segment(
                    start: TimelineMath.seconds(trackStarts[index]), end: TimelineMath.seconds(end), title: title,
                    generated: false)
            }
        } else {
            division = "Parts"
            navigation = try TimelineMath.parts(duration: duration)
        }

        starts = trackStarts.map(TimelineMath.seconds)
        self.duration = TimelineMath.seconds(duration)
        segments = navigation
        self.division = division
    }

    func trackIndex(at position: Double) -> Int {
        TimelineMath.intervalIndex(count: starts.count, position: clampedMilliseconds(position)) { starts[$0] }
    }

    func index(at position: Double) -> Int {
        TimelineMath.intervalIndex(count: segments.count, position: clampedMilliseconds(position)) {
            segments[$0].start
        }
    }

    func previous(at position: Double) -> Double {
        guard !segments.isEmpty else { return 0 }
        let segmentIndex = index(at: position)
        let position = clampedMilliseconds(position)
        let current = TimelineMath.milliseconds(segments[segmentIndex].start) ?? 0
        let target =
            position - current < TimelineMath.previousThreshold && segmentIndex > 0 ? segmentIndex - 1 : segmentIndex
        return TimelineMath.seconds(TimelineMath.milliseconds(segments[target].start) ?? 0)
    }

    func next(at position: Double) -> Double? {
        guard !segments.isEmpty else { return nil }
        let segmentIndex = index(at: position)
        guard segmentIndex < segments.count - 1 else { return nil }
        return TimelineMath.seconds(TimelineMath.milliseconds(segments[segmentIndex + 1].start) ?? 0)
    }

    private func clampedMilliseconds(_ position: Double) -> Int64 {
        let end = TimelineMath.milliseconds(duration) ?? 0
        guard position.isFinite else { return position == .infinity ? end : 0 }
        guard let milliseconds = TimelineMath.milliseconds(position) else { return position > 0 ? end : 0 }
        return min(max(milliseconds, 0), end)
    }
}

enum StopKind: String, Codable {
    case ordinary, timed, exact
}

/// Automatic rewind is a seek target, not a stop the listener has reached.
/// Keep the previous place until playback advances or the listener navigates.
struct ResumeCheckpoint {
    private var pending: Double?

    mutating func begin(at position: Double, saved: Place?, requested: Double?) {
        pending = requested == nil && saved?.finished == false ? position : nil
    }

    mutating func didNavigate() { pending = nil }

    mutating func accepts(_ position: Double) -> Bool {
        if let pending, position == pending { return false }
        pending = nil
        return true
    }
}

struct Place: Codable {
    var revision: String
    var position: Double
    var saved: Date
    var kind: StopKind
    var finished: Bool

    func resume(at now: Date) -> Double {
        guard !finished else { return 0 }
        let rest = now.timeIntervalSince(saved)
        let restMilliseconds = rest == .infinity ? Int64.max : max(TimelineMath.milliseconds(rest) ?? 0, 0)
        let position = max(TimelineMath.milliseconds(position) ?? 0, 0)
        guard restMilliseconds >= TimelineMath.restThreshold else { return TimelineMath.seconds(position) }
        let rewind: Int64
        switch kind {
        case .ordinary: rewind = TimelineMath.ordinaryRewind
        case .timed: rewind = TimelineMath.timedRewind
        case .exact: rewind = 0
        }
        return TimelineMath.seconds(max(position - rewind, 0))
    }
}

private enum TimelineFailure: Error {
    case malformed
}

private struct RawMarker {
    let start: Int64
    let end: Int64?
    let title: String?

    init?(_ marker: Marker, offset: Int64 = 0) {
        guard let start = TimelineMath.milliseconds(marker.start),
            let absoluteStart = start.adding(offset)
        else { return nil }
        var absoluteEnd: Int64?
        if let end = marker.end {
            guard let milliseconds = TimelineMath.milliseconds(end),
                let shifted = milliseconds.adding(offset)
            else { return nil }
            absoluteEnd = shifted
        }
        self.start = absoluteStart
        self.end = absoluteEnd
        title = marker.title
    }
}

private struct ChapterInterval {
    let start: Int64
    var end: Int64
    let title: String?
}

private struct ChapterSpan {
    let start: Int64
    let end: Int64
    let title: String
    let generated: Bool
}

private enum TimelineMath {
    static let roundingTolerance = 5 as Int64
    static let minimumSegment = 1_000 as Int64
    static let previousThreshold = 3_000 as Int64
    static let partLength = 600_000 as Int64
    static let maximumParts = 10_000 as Int64
    static let restThreshold = 300_000 as Int64
    static let ordinaryRewind = 10_000 as Int64
    static let timedRewind = 300_000 as Int64
    private static let convertibleMilliseconds = 900_000_000_000_000.0

    static func milliseconds(_ seconds: Double) -> Int64? {
        guard seconds.isFinite else { return nil }
        let scaled = seconds * 1_000
        guard scaled.isFinite, scaled >= -convertibleMilliseconds, scaled <= convertibleMilliseconds else { return nil }
        return Int64((scaled + 0.5).rounded(.down))
    }

    static func seconds(_ milliseconds: Int64) -> Double {
        Double(milliseconds) / 1_000
    }

    static func cleaned(_ title: String?) -> String? {
        guard let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    static func isFileList(duration: Int64, server: [RawMarker], trackStarts: [Int64]) -> Bool {
        guard trackStarts.count >= 2, server.count == trackStarts.count else { return false }
        let sorted = server.sorted { $0.start < $1.start }
        return sorted.indices.allSatisfy { index in
            let chapter = sorted[index]
            let end = chapter.end ?? (index + 1 < sorted.count ? sorted[index + 1].start : duration)
            let trackEnd = index + 1 < trackStarts.count ? trackStarts[index + 1] : duration
            let trackLength = trackEnd - trackStarts[index]
            let previousEnd = index == 0 ? 0 : sorted[index - 1].end ?? chapter.start
            return abs(chapter.start - previousEnd) <= roundingTolerance
                && abs((end - chapter.start) - trackLength) < minimumSegment
        }
    }

    static func fileListTitles(server: [RawMarker]) -> [String?] {
        server.sorted { $0.start < $1.start }.enumerated().map { pair in
            cleaned(pair.element.title) ?? "Track \(pair.offset + 1)"
        }
    }

    static func validated(duration: Int64, raw: [RawMarker]) -> [ChapterInterval] {
        var seen = Set<Int64>()
        var candidates = raw.filter { marker in
            guard marker.start >= 0, marker.start < duration,
                marker.end == nil || marker.end! > marker.start
            else { return false }
            return seen.insert(marker.start).inserted
        }
        .sorted { $0.start < $1.start }
        .map { ChapterInterval(start: $0.start, end: $0.end ?? Int64.max, title: $0.title) }

        for index in candidates.indices {
            let nextStart = index + 1 < candidates.count ? candidates[index + 1].start : duration
            if candidates[index].end == Int64.max || candidates[index].end > nextStart {
                candidates[index].end = nextStart
            }
            if candidates[index].end > duration {
                candidates[index].end = duration
            }
        }
        for index in candidates.indices {
            let nextStart = index + 1 < candidates.count ? candidates[index + 1].start : duration
            let gap = nextStart - candidates[index].end
            if gap > 0, gap < minimumSegment {
                candidates[index].end = nextStart
            }
        }
        return candidates.filter { $0.end > $0.start }
    }

    static func withGeneratedSegments(duration: Int64, intervals: [ChapterInterval]) -> [ChapterSpan] {
        var output: [ChapterSpan] = []
        var cursor = 0 as Int64
        var number = 0
        for interval in intervals {
            let start = output.isEmpty && interval.start > 0 && interval.start < minimumSegment ? 0 : interval.start
            if start > cursor {
                output.append(
                    ChapterSpan(
                        start: cursor, end: start, title: output.isEmpty ? "Opening" : "Interlude", generated: true))
            }
            number += 1
            output.append(
                ChapterSpan(
                    start: start, end: interval.end, title: cleaned(interval.title) ?? "Chapter \(number)",
                    generated: false))
            cursor = interval.end
        }
        if cursor < duration {
            output.append(ChapterSpan(start: cursor, end: duration, title: "Interlude", generated: true))
        }
        return output
    }

    static func parts(duration: Int64) throws -> [Segment] {
        let remainder = duration % partLength
        let full = duration / partLength
        let count = max(remainder >= minimumSegment ? full + 1 : full, 1)
        guard count <= maximumParts else { throw TimelineFailure.malformed }
        return (0..<Int(count)).map { index in
            let start = Int64(index) * partLength
            let end = index == Int(count) - 1 ? duration : start + partLength
            return Segment(start: seconds(start), end: seconds(end), title: "Part \(index + 1)", generated: true)
        }
    }

    static func intervalIndex(count: Int, position: Int64, start: (Int) -> Double) -> Int {
        var low = 0
        var high = count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if (milliseconds(start(middle)) ?? 0) <= position {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }
}

private extension Int64 {
    func adding(_ other: Int64) -> Int64? {
        let (result, overflow) = addingReportingOverflow(other)
        return overflow ? nil : result
    }
}
