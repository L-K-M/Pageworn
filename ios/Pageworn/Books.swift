import CryptoKit
import Foundation

enum Problem: LocalizedError, Equatable {
    case message(String), certificate(String), localNetwork, session, offline, denied, mismatch, unsupported,
        credentials
    var errorDescription: String? {
        switch self {
        case .message(let text): text
        case .certificate: "Check this server’s certificate in Server addresses."
        case .localNetwork: "Allow Local Network access for Pageworn in Settings."
        case .offline: "Can’t reach your server. Check the address and your network connection."
        case .session: "Sign in to refresh your library."
        case .denied: "This account can browse this book. Downloads are disabled."
        case .mismatch: "The server’s files don’t match this book. Refresh and try again."
        case .unsupported: "Pageworn can’t play this book’s audio format."
        case .credentials: "Couldn’t access the saved sign-in. Unlock your phone and try again."
        }
    }
}

extension String {
    var digest: String { SHA256.hash(data: Data(utf8)).map { String(format: "%02x", $0) }.joined() }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

func clockTime(_ value: Double) -> String {
    let n = value.isFinite ? Int(min(max(0, value), 1e10)) : 0
    return n >= 3600
        ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
}

func bytesLabel(_ count: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
}

struct Library: Codable, Identifiable, Equatable {
    let id, name, mediaType: String
    let displayOrder: Int
}

struct Book: Codable, Identifiable, Hashable {
    let id, title, author, narrator, summary: String
    let updatedAt: Int64
    let addedAt: Int64?
    let duration: Double
    let bytes: Int64
    var coverKey: String { (id + "|" + String(updatedAt)).digest }
}

enum Order: String, Codable, CaseIterable {
    case newest = "Newest first", oldest = "Oldest first", title = "Title", author = "Author"

    func sorted(_ books: [Book]) -> [Book] {
        books.sorted { a, b in
            switch self {
            case .newest: return (a.addedAt ?? .min) > (b.addedAt ?? .min)
            case .oldest: return (a.addedAt ?? .max) < (b.addedAt ?? .max)
            case .author:
                if a.author.isEmpty != b.author.isEmpty { return b.author.isEmpty }
                return a.author.compare(b.author, options: [.caseInsensitive, .diacriticInsensitive])
                    == .orderedAscending
            case .title: return false
            }
        }
    }
}

struct Track: Codable, Equatable {
    let ino: String
    let size: Int64
    let modified: Int64?
    let ext: String
    let codec: String?
    let seconds: Double

    var supported: Bool {
        !["wma", "aax", "aa", "webm"].contains(ext) && !(codec ?? "").hasPrefix("wma")
    }
    var isOgg: Bool { ["ogg", "opus", "oga"].contains(ext) }
    var revision: String { "\(ino.utf16.count):\(ino)|\(size)|\(modified ?? -1)|\(Int64((seconds*1000).rounded()));" }
}

struct Manifest: Codable {
    let book: Book
    let tracks: [Track]
    let chapters: [Marker]
    var revision: String { tracks.map(\.revision).joined().digest }
    var size: Int64 { tracks.reduce(0) { $0 + $1.size } }
    var supported: Bool { tracks.allSatisfy(\.supported) }
    var preview: Timeline? { try? Timeline(durations: tracks.map(\.seconds), server: chapters) }
}

// Decode only the public fields needed locally. Absolute server paths and stream URLs
// never enter a stored book or a file request.
struct Item: Decodable {
    let id: String
    let mediaType: String?
    let updatedAt: Int64
    let addedAt: Int64?
    let media: Media

    struct Media: Decodable {
        let metadata: Metadata
        let duration: Double?
        let size: Int64?
        let numTracks: Int?
        let tracks: [Audio]?
        let audioFiles: [Audio]?
        let chapters: [Marker]?
    }
    struct Metadata: Decodable {
        let title: String
        let authorName, narratorName, descriptionPlain, description: String?
    }
    struct Audio: Decodable {
        let ino: String?
        let metadata: FileInfo?
        let duration: Double?
        let exclude: Bool?
        let codec: String?
    }
    struct FileInfo: Decodable {
        let ext: String?
        let filename: String?
        let size, mtimeMs: Int64?
    }
    var book: Book {
        let m = media.metadata
        return Book(
            id: id, title: m.title, author: m.authorName ?? "", narrator: m.narratorName ?? "",
            summary: m.descriptionPlain ?? m.description?.replacingOccurrences(
                of: "<[^>]+>", with: "", options: .regularExpression) ?? "",
            updatedAt: updatedAt, addedAt: addedAt, duration: media.duration ?? 0, bytes: media.size ?? 0)
    }

    func expanded(for requested: String) throws -> Manifest {
        guard requested == id, mediaType == "book", let ordered = media.tracks, let files = media.audioFiles else {
            throw Problem.mismatch
        }
        let indexed = Dictionary(grouping: files, by: \.ino)
        var used = Set<String>()
        var total: Int64 = 0
        let tracks = try ordered.filter { $0.exclude != true }.map { audio -> Track in
            guard let ino = audio.ino, !ino.isEmpty, used.insert(ino).inserted,
                let matches = indexed[ino], matches.count == 1, let file = matches.first, file.exclude != true,
                let info = file.metadata, let size = info.size, size > 0, size < Int64.max / 2 - total,
                let duration = audio.duration, duration > 0, duration < 1e9
            else { throw Problem.mismatch }
            total += size
            let ext = (info.ext ?? (info.filename as NSString?)?.pathExtension ?? "").lowercased().trimmingCharacters(
                in: CharacterSet(charactersIn: "."))
            guard ext.range(of: "^[a-z0-9]{1,10}$", options: .regularExpression) != nil else {
                throw Problem.unsupported
            }
            return Track(
                ino: ino, size: size, modified: info.mtimeMs, ext: ext, codec: file.codec?.lowercased(),
                seconds: duration)
        }
        guard !tracks.isEmpty else { throw Problem.unsupported }
        return Manifest(book: book, tracks: tracks, chapters: media.chapters ?? [])
    }
}

struct CatalogPage: Decodable {
    let results: [Item]
    let total: Int
}

struct Catalog: Codable {
    var books: [Book]
    var refreshed: Date?
}

struct Edition: Codable, Identifiable {
    var id: String { book.id }
    let book: Book
    let generation: UUID
    let revision: String
    let timeline: Timeline
    let files: [String]
    let sizes: [Int64]
    let downloaded: Date
    var damaged = false
    var directory: URL { Storage.directory(generation) }
    var cover: URL { directory.appendingPathComponent("cover") }
    func file(_ index: Int) -> URL { directory.appendingPathComponent(files[index]) }
    var intact: Bool { files.indices.allSatisfy { file($0).byteCount == sizes[$0] } }
}

extension URL {
    var byteCount: Int64 {
        // URL caches resource values even after another handle writes to this file.
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

enum Storage {
    static var root: URL { URL.applicationSupportDirectory.appendingPathComponent("Pageworn", isDirectory: true) }
    static func directory(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    static func prepare() throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
    }
    static func save<T: Encodable>(_ value: T, _ name: String) throws {
        try JSONEncoder().encode(value).write(
            to: root.appendingPathComponent(name),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func read<T: Decodable>(_ name: String, fallback: T) throws -> T {
        let url = root.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return fallback }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}
