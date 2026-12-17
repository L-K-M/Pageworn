#if os(macOS)
    import XCTest
    import AVFoundation
    @testable import Pageworn

    final class ServerTests: XCTestCase {
        func testPinIsRequiredAndMustMatch() async throws {
            guard ProcessInfo.processInfo.environment["PAGEWORN_TEST_TLS"] == "1" else {
                throw XCTSkip("Run the self-signed TLS proxy and set PAGEWORN_TEST_TLS=1")
            }
            var address = try Address("https://127.0.0.1:13443", label: "TLS", allowHTTP: false)
            do {
                try await Server.check(address)
                XCTFail("An unknown certificate was accepted")
            } catch Problem.certificate(let hash) {
                XCTAssertEqual(hash.count, 95)
                address.pin = hash
            }
            try await Server.check(address)
            address.pin = "different"
            do {
                try await Server.check(address)
                XCTFail("A changed certificate was accepted")
            } catch Problem.certificate(let hash) {
                XCTAssertNotEqual(address.pin, hash)
            }
        }

        func testDisposableServer() async throws {
            guard ProcessInfo.processInfo.environment["PAGEWORN_TEST_ABS"] == "1" else {
                throw XCTSkip("Start the disposable server and set PAGEWORN_TEST_ABS=1")
            }
            let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
            let accounts = try Data(contentsOf: base.appendingPathComponent("server-fixture/.state/accounts.json"))
            let names = try XCTUnwrap(JSONSerialization.jsonObject(with: accounts) as? [String: Any])
            let address = try Address("http://127.0.0.1:13378", label: "Fixture", allowHTTP: true)
            try await Server.check(address)
            for name in ["listener", "browser"] {
                let password = try XCTUnwrap((names[name] as? [String: String])?["password"])
                let login: Server.Login = try Server.decode(
                    await Server.post(address, ["login"], password: ["username": name, "password": password]))
                let renewed: Server.Login = try Server.decode(
                    await Server.post(address, ["auth", "refresh"], refresh: login.user.tokens().refresh))
                let tokens = try renewed.user.tokens()
                let me: Account = try Server.decode(await Server.get(address, ["me"], access: tokens.access))
                XCTAssertEqual(me.id, login.user.id)
                let libraries: Server.Libraries = try Server.decode(
                    await Server.get(address, ["libraries"], access: tokens.access))
                let library = try XCTUnwrap(libraries.books.first)
                let page: CatalogPage = try Server.decode(
                    await Server.get(
                        address, ["libraries", library.id, "items"],
                        query: [
                            "minified": "1", "limit": "50", "page": "0", "sort": "media.metadata.title",
                        ], access: tokens.access))
                let id = try XCTUnwrap(page.results.first { $0.book.title == "The Night Orchard" }?.id)
                let item: Item = try Server.decode(
                    await Server.get(address, ["items", id], query: ["expanded": "1"], access: tokens.access))
                let edition = try item.expanded(for: id)
                let track = try XCTUnwrap(edition.tracks.first)
                let path = ["items", id, "file", track.ino, "download"]
                let remote = try address.endpoint(["api"] + path)
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                let file = folder.appendingPathComponent("track." + track.ext)
                let sink = FileSink(track: track, target: file, remote: remote) { _ in }
                do {
                    _ = try await Server.get(address, path, access: tokens.access, sink: sink)
                    XCTAssertTrue(me.permissions.download)
                    XCTAssertTrue(sink.complete)
                    XCTAssertEqual(file.byteCount, track.size)
                    let result = try await Probe.inspect(file, track: track)
                    XCTAssertEqual(result.seconds, track.seconds, accuracy: 1)
                    let player = AVPlayerItem(url: file)
                    let seek = await player.seek(
                        to: CMTime(seconds: result.seconds / 2, preferredTimescale: 1000),
                        toleranceBefore: .zero, toleranceAfter: .zero)
                    XCTAssertTrue(seek)
                } catch Problem.denied {
                    XCTAssertEqual(name, "browser")
                    XCTAssertFalse(me.permissions.download)
                    XCTAssertFalse(sink.complete)
                }
                _ = try await Server.post(address, ["logout"], refresh: tokens.refresh)
            }
        }
    }
#endif
