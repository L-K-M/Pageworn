import Foundation
import Observation
import Network
import UIKit
import AVFAudio
import WidgetKit

struct Shelf: Codable {
    var account: String?
    var username = ""
    var canDownload = true
    var evidence: String?
    var addresses: [Address] = []
    var pinned: UUID?
    var last: UUID?
    var libraries: [Library] = []
    var selected: String?
    var downloaded = false
    var order = Order.newest
    var editions: [String: Edition] = [:]
    var jobs: [Job] = []
    var places: [String: Place] = [:]
    var active: String?
    var sound = true
    var speed = 1.0
    var back = 15
    var forward = 30
    var sleep = SleepPlan()
    var carry: Int?
    var stopTime: Date?
    var stopUptime: Double?
}

struct LoginCandidate: Identifiable {
    var id: UUID { address.id }
    var address: Address
    let user: Account
    let libraries: [Library]
}

@MainActor @Observable final class Reader {
    static let shared = Reader()
    var shelf = Shelf()
    var catalog = Catalog(books: [], refreshed: nil)
    var issue: String?
    var widgetFailure = false
    var storageFailure: String?
    var readOnly = false
    var loading = false
    var bookErrors: [String: String] = [:]
    var pending = [String: UUID]()
    var diagnostics = [String]()
    var showPlayer = false
    var detailLink: String?
    var player: Playback!
    var signedIn: Bool { shelf.addresses.contains(where: \.signedIn) }
    var current: Edition? { shelf.active.flatMap { shelf.editions[$0] } }

    @ObservationIgnored private var renewals: [UUID: Task<Tokens, Error>] = [:]
    @ObservationIgnored private var refreshID = UUID()
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var effect: AVAudioPlayer?
    @ObservationIgnored var worker: Task<Void, Never>?
    @ObservationIgnored var running: UUID?
    @ObservationIgnored var retryTask: Task<Void, Never>?
    @ObservationIgnored var coverCache = NSCache<NSString, UIImage>()

    private init() {
        coverCache.countLimit = 64
        do {
            try Storage.prepare()
            shelf = try Storage.read("shelf.json", fallback: Shelf())
            guard
                shelf.editions.allSatisfy({ key, entry in
                    key == entry.id && entry.files.count == entry.sizes.count
                        && entry.files.count == entry.timeline.starts.count && !entry.files.isEmpty
                        && entry.timeline.duration > 0 && !entry.timeline.segments.isEmpty
                        && entry.files.allSatisfy { !$0.contains("/") && !$0.hasPrefix(".") }
                })
            else { throw Problem.mismatch }
            let keep = Set(shelf.jobs.map(\.id) + shelf.editions.values.map(\.generation))
            for url in try FileManager.default.contentsOfDirectory(at: Storage.root, includingPropertiesForKeys: nil) {
                if let id = UUID(uuidString: url.lastPathComponent), !keep.contains(id) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            for (id, edition) in shelf.editions where !edition.intact { shelf.editions[id]?.damaged = true }
            for i in shelf.jobs.indices where [.transferring, .verifying].contains(shelf.jobs[i].state) {
                shelf.jobs[i].state = .queued
            }
            loadCatalog()
        } catch {
            readOnly = true
            storageFailure =
                "Couldn’t open your saved library. Unlock this phone and reopen Pageworn. Your files haven’t been replaced."
        }
        player = Playback(self)
        guard !readOnly else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self, path.status == .satisfied else { return }
                self.wake()
            }
        }
        monitor.start(queue: DispatchQueue(label: "Pageworn.connectivity"))
        wake()
    }

    @discardableResult func save() -> Bool {
        guard !readOnly else { return false }
        do {
            try Storage.save(shelf, "shelf.json")
            storageFailure = nil
            return true
        } catch {
            storageFailure = "Couldn’t save your changes. Free some space and try again."
            return false
        }
    }

    func sound(key: Bool = false) {
        guard shelf.sound, !player.playing,
            let url = Bundle.main.url(forResource: key ? "pw_key_click" : "pw_light_tick", withExtension: "wav")
        else { return }
        effect = try? AVAudioPlayer(contentsOf: url)
        effect?.play()
    }

    private func record(_ operation: String, code: String) {
        diagnostics = Array((diagnostics + ["\(Date().ISO8601Format()) \(operation) \(code)"]).suffix(100))
    }

    func login(_ address: Address, name: String, password: String) async throws -> LoginCandidate {
        let result: Server.Login
        do {
            result = try Server.decode(
                await Server.post(address, ["login"], password: ["username": name.trimmed, "password": password]))
        } catch Problem.session { throw Problem.message("The user name or password is incorrect.") }
        let tokens = try result.user.tokens()
        do {
            guard shelf.account == nil || shelf.account == result.user.id else {
                throw Problem.message("This phone holds books for \(shelf.username). Sign in with that account.")
            }
            let response: Server.Libraries = try Server.decode(
                await Server.get(address, ["libraries"], access: tokens.access))
            if !shelf.addresses.contains(where: { $0.base == address.base }), let known = shelf.evidence,
                !response.books.contains(where: { $0.id == known })
            {
                throw Problem.message("This address leads to a different server.")
            }
            try Task.checkCancellation()
            return LoginCandidate(address: address, user: result.user, libraries: response.books)
        } catch {
            revoke(address, tokens.refresh)
            throw error
        }
    }

    func revoke(_ address: Address, _ refresh: String?) {
        guard let refresh else { return }
        Task { _ = try? await Server.post(address, ["logout"], refresh: refresh) }
    }

    func accept(_ candidate: LoginCandidate) throws {
        var address = candidate.address
        let first = shelf.account == nil
        let old = shelf
        let user = candidate.user
        let prior = try? Vault.read(address)
        try Vault.write(user.tokens(), address)
        address.signedIn = true
        if let i = shelf.addresses.firstIndex(where: { $0.id == address.id }) {
            shelf.addresses[i] = address
        } else {
            shelf.addresses.append(address)
        }
        shelf.account = user.id
        shelf.username = user.username
        shelf.canDownload = user.permissions.download
        shelf.evidence = shelf.evidence ?? candidate.libraries.first?.id
        shelf.last = address.id
        if first {
            shelf.libraries = candidate.libraries
            shelf.selected = candidate.libraries.first?.id
        }
        guard save() else {
            shelf = old
            try Vault.write(prior, address)
            throw Problem.message("Couldn’t save this connection.")
        }
        revoke(address, prior?.refresh)
        if first { wake() } else { routesChanged() }
    }

    func signOut(remove: UUID? = nil) {
        for address in shelf.addresses where remove == nil || remove == address.id {
            renewals.removeValue(forKey: address.id)?.cancel()
            let token = try? Vault.read(address)
            do { try Vault.write(nil, address) } catch { issue = error.localizedDescription; continue }
            revoke(address, token?.refresh)
            if remove != nil {
                shelf.addresses.removeAll { $0.id == address.id }
                if shelf.pinned == address.id { shelf.pinned = nil }
            } else if let i = shelf.addresses.firstIndex(of: address) {
                shelf.addresses[i].signedIn = false
            }
        }
        routesChanged()
    }

    func rename(_ address: Address, label: String) {
        guard !label.trimmed.isEmpty, let index = shelf.addresses.firstIndex(where: { $0.id == address.id }) else {
            return
        }
        shelf.addresses[index].label = label.trimmed
        save()
    }

    func routesChanged() {
        save()
        worker?.cancel()
        wake()
        Task { await refresh() }
    }

    private func renew(_ address: Address, rejected: String) async throws -> Tokens {
        if let task = renewals[address.id] { return try await task.value }
        let old = try Vault.read(address)
        if old.access != rejected { return old }
        let task = Task<Tokens, Error> {
            let response: Server.Login
            do {
                response = try Server.decode(await Server.post(address, ["auth", "refresh"], refresh: old.refresh))
            } catch Problem.denied { throw Problem.session }
            try Task.checkCancellation()
            guard response.user.id == shelf.account, shelf.addresses.contains(address),
                try Vault.read(address).refresh == old.refresh
            else { throw Problem.session }
            let tokens = try response.user.tokens()
            try Vault.write(tokens, address)
            return tokens
        }
        renewals[address.id] = task
        defer { renewals.removeValue(forKey: address.id) }
        return try await task.value
    }

    var routes: [Address] {
        shelf.addresses.filter { $0.enabled && $0.signedIn && (shelf.pinned == nil || $0.id == shelf.pinned) }
    }

    func read(_ path: [String], query: [String: String] = [:], via: Address? = nil, sink: FileSink? = nil) async throws
        -> (Data, Address)
    {
        var reason: Problem = signedIn ? .offline : .session
        if let pinned = shelf.pinned, let route = shelf.addresses.first(where: { $0.id == pinned }), !route.signedIn {
            throw Problem.session
        }
        let operation = sink != nil ? "download" : (path.first == "libraries" ? "catalog" : "item")
        for address in via.map({ [$0] }) ?? routes {
            do {
                try Task.checkCancellation()
                guard routes.contains(address) else { throw Problem.offline }
                if via == nil, routes.count > 1, shelf.last != address.id {
                    try await Server.check(address, timeout: 2)
                }
                var token = try Vault.read(address)
                if token.nearExpiry { token = try await renew(address, rejected: token.access) }
                let data: Data
                do {
                    data = try await Server.get(address, path, query: query, access: token.access, sink: sink)
                } catch Problem.session {
                    token = try await renew(address, rejected: token.access)
                    data = try await Server.get(address, path, query: query, access: token.access, sink: sink)
                }
                try Task.checkCancellation()
                guard routes.contains(address) else { throw Problem.offline }
                shelf.last = address.id
                record(operation, code: "OK")
                return (data, address)
            } catch Problem.session {
                if let i = shelf.addresses.firstIndex(of: address) { shelf.addresses[i].signedIn = false; save() }
                reason = .session
                record(operation, code: "sign-in")
            } catch Problem.offline {
                record(operation, code: "offline")
            } catch Problem.localNetwork {
                reason = .localNetwork
                record(operation, code: "local-network")
            } catch Problem.certificate(let hash) {
                reason = .certificate(hash)
                record(operation, code: "certificate")
            } catch {
                record(operation, code: "failed")
                throw error
            }
        }
        throw reason
    }

    func manifest(_ id: String, via address: Address? = nil) async throws -> (Manifest, Address) {
        let (data, route) = try await read(["items", id], query: ["expanded": "1"], via: address)
        let item: Item = try Server.decode(data)
        return (try item.expanded(for: id), route)
    }

    func loadCatalog() {
        catalog = Catalog(books: [], refreshed: nil)
        guard let id = shelf.selected else { return }
        do { catalog = try Storage.read(id.digest, fallback: catalog) } catch {
            issue = "Refresh to rebuild the library on this phone."
        }
    }

    func refresh(cold: Bool = false) async {
        guard shelf.account != nil else { return }
        let generation = UUID()
        refreshID = generation
        loading = true
        issue = nil
        defer { if generation == refreshID { loading = false } }
        do {
            let me: Account = try Server.decode(await read(["me"]).0)
            guard me.id == shelf.account else { throw Problem.session }
            let list: Server.Libraries = try Server.decode(await read(["libraries"]).0)
            guard generation == refreshID else { return }
            shelf.libraries = list.books
            shelf.canDownload = me.permissions.download
            if !list.books.contains(where: { $0.id == shelf.selected }) {
                shelf.selected = list.books.first?.id
                loadCatalog()
            }
            save()
            guard let id = shelf.selected else { return }
            let path = ["libraries", id, "items"]
            var page = 0
            var seen = Set<String>()
            var books: [Book] = []
            var fallback = false
            while true {
                var query = ["sort": "media.metadata.title", "minified": "1", "limit": fallback ? "0" : "100"]
                if !fallback { query["page"] = String(page) }
                let batch: CatalogPage = try Server.decode(await read(path, query: query).0)
                guard generation == refreshID, shelf.selected == id else { return }
                let previous = seen.count
                for item in batch.results where seen.insert(item.id).inserted && (item.media.numTracks ?? 0) > 0 {
                    books.append(item.book)
                }
                if seen.count == batch.total { break }
                guard !fallback else { throw Problem.message("Your library didn’t finish loading.") }
                if catalog.refreshed == nil { catalog.books = books }
                page += 1
                if previous == seen.count || page * 100 >= batch.total {
                    fallback = true
                    seen.removeAll()
                    books.removeAll()
                }
            }
            let complete = Catalog(books: books, refreshed: Date())
            try Storage.save(complete, id.digest)
            catalog = complete
        } catch {
            guard generation == refreshID else { return }
            issue = error.localizedDescription
            if let pinned = shelf.pinned, let address = shelf.addresses.first(where: { $0.id == pinned }) {
                issue = address.label + " · " + error.localizedDescription
            }
            if cold && !shelf.editions.isEmpty && !showPlayer { shelf.downloaded = true }
        }
    }

    func cover(_ book: Book, original: Bool = false) async -> Data? {
        let cached = URL.cachesDirectory.appendingPathComponent(book.coverKey)
        if !original, let data = try? Data(contentsOf: cached) { return data }
        let query = original ? ["raw": "1"] : ["width": "360", "format": "webp", "ts": String(book.updatedAt)]
        for route in routes {
            if Task.isCancelled { return nil }
            if let data = try? await Server.get(route, ["items", book.id, "cover"], query: query, access: nil),
                UIImage(data: data) != nil
            {
                if !original { try? data.write(to: cached, options: .atomic) }
                return data
            }
        }
        return nil
    }
}
