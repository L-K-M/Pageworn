import XCTest
@testable import Pageworn

final class ContractTests: XCTestCase {
    private let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    private func fixture<T: Decodable>(_ name: String) throws -> T {
        #if os(macOS)
            let folder = base.appendingPathComponent("app/src/test/resources/abs/v2.38.0")
        #else
            let folder = try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appendingPathComponent("v2.38.0"))
        #endif
        let data = try Data(contentsOf: folder.appendingPathComponent(name + ".json"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let response = try XCTUnwrap(object["response"] as? [String: Any])
        return try Server.decode(JSONSerialization.data(withJSONObject: try XCTUnwrap(response["body"])))
    }

    func testContract() throws {
        let login: Server.Login = try fixture("login")
        let me: Account = try fixture("me")
        XCTAssertEqual(login.user.id, me.id)
        XCTAssertTrue(me.permissions.download)
        _ = try login.user.tokens()
        let browser: Server.Login = try fixture("login-browser")
        XCTAssertFalse(browser.user.permissions.download)
        let libraries: Server.Libraries = try fixture("libraries")
        XCTAssertEqual(libraries.books.count, 2)
        let page: CatalogPage = try fixture("items-page0")
        XCTAssertGreaterThan(page.total, 0)
        let excluded: Item = try fixture("item-exclude-track-book")
        let edition = try excluded.expanded(for: excluded.id)
        XCTAssertEqual(edition.tracks.map(\.ino), ["1051818", "1051820"])
        XCTAssertThrowsError(try excluded.expanded(for: "different"))
        let unsupported: Item = try fixture("item-wma-book")
        XCTAssertFalse(try unsupported.expanded(for: unsupported.id).supported)
        for name in ["small-hours", "boundary-book", "the-night-orchard", "mixed-media-book"] {
            let item: Item = try fixture("item-" + name)
            let manifest = try item.expanded(for: item.id)
            XCTAssertNotNil(manifest.preview)
            XCTAssertGreaterThan(manifest.size, 0)
            let bytes = try JSONEncoder().encode(manifest)
            XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("contentUrl"))
            XCTAssertEqual(try JSONDecoder().decode(Manifest.self, from: bytes).revision, manifest.revision)
        }
    }

    func testRoutingScope() throws {
        let address = try Address("EXAMPLE.org:443/books", label: "", allowHTTP: false)
        XCTAssertEqual(address.base.absoluteString, "https://example.org/books/")
        XCTAssertTrue(address.permits(try address.endpoint(["api", "me"])))
        for path in [
            "https://example.org/bookshelf/", "https://different.org/books/", "https://example.org:4433/books/",
            "http://example.org/books/", "https://example.org/books/%2e%2e/private",
        ] {
            XCTAssertFalse(address.permits(try XCTUnwrap(URL(string: path))), path)
        }
        for value in [
            "http://example.org", "https://a:b@example.org", "https://example.org?token", "https://example.org#x",
            "file:///books", "https://example.org:70000",
        ] {
            XCTAssertThrowsError(try Address(value, label: "", allowHTTP: false))
        }
        for value in ["..", "%2e%2e", "a/b", "/file", "x\\y", ""] {
            XCTAssertThrowsError(try address.endpoint([value]))
        }
    }

    func testResumeUsesOnlyVerifiedPrefix() throws {
        let remote = try XCTUnwrap(URL(string: "https://example.org/file"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("audio")
        let track = Track(ino: "A", size: 6, modified: 123, ext: "mp3", codec: nil, seconds: 1)
        func sink(_ url: URL) -> FileSink { FileSink(track: track, target: file, remote: url) { _ in } }
        func response(_ code: Int, _ fields: [String: String]) throws -> HTTPURLResponse {
            try XCTUnwrap(HTTPURLResponse(url: remote, statusCode: code, httpVersion: nil, headerFields: fields))
        }
        let tag = "\"valid\""
        XCTAssertNil(FileSink.validator(try response(200, ["ETag": "W/" + tag])))
        let initial = sink(remote)
        try initial.begin(response(200, ["ETag": tag, "Content-Length": "6"]))
        try initial.write(Data([1, 2, 3]))
        XCTAssertThrowsError(try initial.finish())
        var request = URLRequest(url: remote)
        sink(remote.appendingPathComponent("other")).configure(&request)
        XCTAssertNil(request.value(forHTTPHeaderField: "Range"))
        let second = sink(remote)
        second.configure(&request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "If-Range"), tag)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Range"), "bytes=3-")
        XCTAssertThrowsError(try second.begin(response(206, ["ETag": tag, "Content-Range": "bytes 2-5/6"])))
        XCTAssertThrowsError(try second.begin(response(206, ["ETag": "\"new\"", "Content-Range": "bytes 3-5/6"])))
        let short = sink(remote)
        try short.begin(response(206, ["ETag": tag, "Content-Range": "bytes 3-5/6"]))
        try short.write(Data([99]))
        XCTAssertThrowsError(try short.finish())
        XCTAssertEqual(sink(remote).reusableBytes, 3)
        let malformed = sink(remote)
        try malformed.begin(response(206, ["ETag": tag, "Content-Range": "bytes 3-4/6"]))
        try malformed.write(Data([99]))
        XCTAssertThrowsError(try malformed.write(Data([5, 6])))
        XCTAssertEqual(sink(remote).reusableBytes, 3)
        let unsatisfiable = sink(remote)
        XCTAssertThrowsError(try unsatisfiable.begin(response(416, ["Content-Range": "bytes */6"])))
        XCTAssertEqual(sink(remote).reusableBytes, 0)
        let reset = sink(remote)
        try reset.begin(response(200, ["ETag": tag, "Content-Length": "6"]))
        try reset.write(Data([1, 2, 3]))
        XCTAssertThrowsError(try reset.finish())
        try second.begin(response(206, ["ETag": tag, "Content-Range": "bytes 3-5/6"]))
        try second.write(Data([4, 5, 6]))
        try second.finish()
        XCTAssertTrue(sink(remote).complete)
        XCTAssertEqual(try Data(contentsOf: file), Data([1, 2, 3, 4, 5, 6]))
    }

    func testSleepWindowAndManualChoice() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Zurich"))
        var plan = SleepPlan()
        plan.automatic = true
        func at(_ hour: Int, _ day: Int = 2) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
        }
        XCTAssertTrue(plan.update(now: try at(22), calendar: calendar))
        plan.enabled = false
        plan = try JSONDecoder().decode(SleepPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertFalse(plan.update(now: try at(1, 3), calendar: calendar))
        XCTAssertFalse(plan.enabled)
        XCTAssertTrue(plan.update(now: try at(22, 3), calendar: calendar))
        XCTAssertFalse(plan.update(now: try at(7, 4), calendar: calendar))
        XCTAssertFalse(plan.enabled)
        plan.remove(30)
        XCTAssertEqual(plan.length, 15)
    }

    #if os(macOS)
        func testGeneratedAudioFormats() async throws {
            let directory = base.appendingPathComponent("fixtures/out/assets/fixtures")
            guard FileManager.default.fileExists(atPath: directory.path) else {
                throw XCTSkip("Run fixtures/generate.py first")
            }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: work) }
            for name in [
                "m4a-aac", "m4b-aac", "mp3-cbr", "mp3-chapters", "mp3-vbr", "flac-flac", "ogg-opus", "opus-opus",
                "ogg-vorbis", "ogg-vorbis-chapters", "opus-chapters",
            ] {
                let folder = directory.appendingPathComponent("fmt-" + name)
                let original = try XCTUnwrap(
                    FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
                let file = work.appendingPathComponent(name + "." + original.pathExtension)
                try FileManager.default.copyItem(at: original, to: file)
                let track = Track(
                    ino: "0", size: file.byteCount, modified: 0, ext: file.pathExtension, codec: nil, seconds: 1)
                do {
                    let result = try await Probe.inspect(file, track: track)
                    XCTAssertGreaterThan(result.seconds, 0, name)
                    if name.hasSuffix("chapters") || name == "m4b-aac" {
                        XCTAssertGreaterThan(result.markers.count, 1, name)
                    }
                } catch { XCTFail("Couldn’t decode \(name) (\(error))") }
            }
        }
    #endif
}
