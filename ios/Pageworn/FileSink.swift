import Foundation

// The journal binds an on-disk prefix to a single file revision and endpoint.
// Progress is informational. Only the actual file length can determine the next range.
final class FileSink {
    private struct Receipt: Codable {
        let revision: String
        let url: String
        var validator: String?
        var complete: Bool
    }

    let target: URL
    private let track: Track
    private let progress: (Int64) -> Void
    private var journal: URL { target.appendingPathExtension("json") }
    private var receipt: Receipt
    private var offset: Int64 = 0
    private var requestStart: Int64 = 0
    private var expected: Int64 = 0
    private var file: FileHandle?
    private var reported = Date.distantPast
    var complete: Bool { receipt.complete }
    var reusableBytes: Int64 { offset }

    init(track: Track, target: URL, remote: URL, progress: @escaping (Int64) -> Void) {
        self.target = target
        self.track = track
        self.progress = progress
        let fingerprint = remote.absoluteString.digest
        receipt = Receipt(revision: track.revision, url: fingerprint, validator: nil, complete: false)
        if let data = try? Data(contentsOf: journal),
            let previous = try? JSONDecoder().decode(Receipt.self, from: data),
            previous.revision == track.revision, track.modified != nil
        {
            if previous.complete, target.byteCount == track.size {
                receipt = previous
            } else if previous.url == fingerprint, previous.validator != nil, target.byteCount < track.size {
                receipt.validator = previous.validator
                offset = target.byteCount
            }
        }
    }

    func configure(_ request: inout URLRequest) {
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0, let validator = receipt.validator {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
            request.setValue(validator, forHTTPHeaderField: "If-Range")
        }
    }

    static func validator(_ http: HTTPURLResponse) -> String? {
        if let tag = http.value(forHTTPHeaderField: "ETag"), tag.hasPrefix("\""), tag.hasSuffix("\""), tag.count >= 2 {
            return tag
        }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        guard let date = http.value(forHTTPHeaderField: "Date").flatMap(parser.date(from:)),
            let value = http.value(forHTTPHeaderField: "Last-Modified"),
            let modified = parser.date(from: value), date.timeIntervalSince(modified) >= 60
        else { return nil }
        return value
    }

    func begin(_ http: HTTPURLResponse) throws {
        if http.statusCode == 416 {
            // Refetch the manifest and start from zero even if its revision hasn't changed.
            receipt.validator = nil
            try save()
            throw Problem.mismatch
        }
        let coding = http.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? "identity"
        guard coding == "identity", !(http.mimeType ?? "").hasPrefix("multipart/") else { throw Problem.mismatch }
        guard http.statusCode != 204, http.expectedContentLength != 0, http.mimeType != "text/html" else {
            throw Problem.message("The server sent no audio for this download.")
        }
        if http.statusCode == 206 {
            guard offset > 0, Self.validator(http) == receipt.validator,
                let range = http.value(forHTTPHeaderField: "Content-Range"),
                let match = range.wholeMatch(of: /bytes ([0-9]+)-([0-9]+)\/([0-9]+)/),
                Int64(match.1) == offset, let last = Int64(match.2), last >= offset, last < track.size,
                Int64(match.3) == track.size
            else { throw Problem.mismatch }
            expected = last + 1
        } else if http.statusCode == 200 {
            offset = 0
            expected = track.size
            receipt.validator = Self.validator(http)
        } else {
            throw Problem.mismatch
        }

        if http.expectedContentLength >= 0, http.expectedContentLength != expected - offset { throw Problem.mismatch }
        if offset == 0 {
            try Data().write(to: target, options: .atomic)
            try save()
        }
        requestStart = offset
        file = try FileHandle(forWritingTo: target)
        guard try file?.seekToEnd() == UInt64(offset) else { throw Problem.mismatch }
    }

    // Only roll back invalid responses. Network interruptions leave a resumable prefix.
    private func rejectBody() throws -> Never {
        try file?.truncate(atOffset: UInt64(requestStart))
        try file?.close()
        file = nil
        offset = requestStart
        throw Problem.mismatch
    }

    func write(_ data: Data) throws {
        guard let file else { throw Problem.mismatch }
        guard data.count <= expected - offset else { try rejectBody() }
        try file.write(contentsOf: data)
        offset += Int64(data.count)
        if Date().timeIntervalSince(reported) > 0.2 {
            progress(offset)
            reported = Date()
        }
    }

    func finish() throws {
        if requestStart > 0, offset != expected { try rejectBody() }
        try file?.synchronize()
        try file?.close()
        guard offset == expected, target.byteCount == expected else { throw Problem.offline }
        receipt.complete = offset == track.size
        try save()
        progress(offset)
    }

    private func save() throws {
        try JSONEncoder().encode(receipt).write(to: journal, options: .atomic)
    }
}
