import WidgetKit
import UIKit

extension Reader {
    func publishWidgets() {
        guard let file = WidgetState.file else { return }
        func entry(_ edition: Edition) -> WidgetBook {
            let active = edition.id == shelf.active
            let place = shelf.places[edition.id]
            let time = active ? player.position : place?.position ?? 0
            let map = edition.timeline
            let segment = map.segments[map.index(at: time)]
            let notice: String?
            if edition.damaged {
                notice = "Repair needed"
            } else if let place, place.revision != edition.revision {
                notice = "Choose where to start"
            } else {
                notice = active ? player.notice : nil
            }
            let image = UIImage(contentsOfFile: edition.cover.path)?.preparingThumbnail(
                of: CGSize(width: 240, height: 240))
            return WidgetBook(
                id: edition.id, title: edition.book.title, author: edition.book.author, segment: segment.title,
                chapterProgress: (time - segment.start) / (segment.end - segment.start),
                bookProgress: time / map.duration, remaining: clockTime(segment.end - time), notice: notice,
                playing: active && player.playing, cover: image?.jpegData(compressionQuality: 0.85))
        }
        let newest = shelf.editions.values.sorted { $0.downloaded > $1.downloaded }.prefix(4).map(entry)
        let state = WidgetState(
            current: current.map(entry) ?? newest.first, shelf: newest, back: shelf.back, forward: shelf.forward)
        do {
            try JSONEncoder().encode(state).write(
                to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            widgetFailure = false
            WidgetCenter.shared.reloadAllTimelines()
        } catch { widgetFailure = true }
    }
}
