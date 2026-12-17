import AppIntents
import Foundation

struct WidgetBook: Codable, Identifiable {
    let id: String
    let title: String
    let author: String
    let segment: String
    let chapterProgress: Double
    let bookProgress: Double
    let remaining: String
    let notice: String?
    let playing: Bool
    let cover: Data?
}

struct WidgetState: Codable {
    let current: WidgetBook?
    let shelf: [WidgetBook]
    let back: Int
    let forward: Int

    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.ch.lkmc.pageworn.goodvantage")?
            .appendingPathComponent("widgets.json")
    }
    static func load() -> WidgetState {
        if let file, let data = try? Data(contentsOf: file),
            let state = try? JSONDecoder().decode(Self.self, from: data)
        {
            return state
        }
        return WidgetState(current: nil, shelf: [], back: 15, forward: 30)
    }
}

func bookLink(_ id: String?, player: Bool) -> URL {
    var url = URL(string: player ? "pageworn://player" : "pageworn://book")!
    if let id { url.append(queryItems: [URLQueryItem(name: "id", value: id)]) }
    return url
}

struct BookCommand: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Control audiobook"
    static var isDiscoverable: Bool { false }
    @Parameter(title: "Book") var id: String
    @Parameter(title: "Action") var action: String
    init() {}
    init(id: String, action: String) { self.id = id; self.action = action }

    @MainActor func perform() async throws -> some IntentResult {
        #if PAGEWORN_APP
            let reader = Reader.shared
            if action == "play" {
                reader.player.play(id)
            } else if reader.shelf.active == id {
                switch action {
                case "pause": if reader.player.playing { reader.player.press(id) }
                case "back": reader.player.skip(-reader.shelf.back)
                case "forward": reader.player.skip(reader.shelf.forward)
                default: break
                }
            }
            reader.publishWidgets()
        #endif
        return .result()
    }
}
