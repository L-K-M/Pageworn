import WidgetKit
import SwiftUI
import UIKit
import AppIntents

private func rgb(_ hex: UInt32) -> Color {
    Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
}
private let ink = rgb(0x30251E), secondary = rgb(0x625243), accent = rgb(0x833828)
private let paper = rgb(0xF3EBD9), cloth = rgb(0x233831), paleInk = rgb(0xF4E4C8)
private func tiled(_ name: String, _ fallback: Color) -> Color {
    guard let image = UIImage(named: name + ".png")?.cgImage else { return fallback }
    return Color(uiColor: UIColor(patternImage: UIImage(cgImage: image, scale: 2, orientation: .up)))
}
private func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    Font.custom("Spectral-Regular", size: size, relativeTo: .body).weight(weight)
}
private func firstSentence(_ text: String) -> String {
    let first = text.components(separatedBy: ". ").first ?? text
    return first.hasSuffix(".") ? first : first + "."
}

private struct Entry: TimelineEntry {
    let date: Date
    let state: WidgetState
}
private struct Provider: TimelineProvider {
    private func entry() -> Entry { Entry(date: Date(), state: WidgetState.load()) }
    func placeholder(in context: Context) -> Entry { entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = entry()
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(900))))
    }
}

@main
struct PagewornWidgetBundle: WidgetBundle {
    var body: some Widget {
        ReadingWidget()
        ShelfWidget()
    }
}
private enum WidgetKind {
    case reading, shelf
    var id: String { "ch.lkmc.pageworn." + (self == .reading ? "now-reading" : "bookshelf") }
    var name: String { self == .reading ? "Now reading" : "Bookshelf" }
    var details: String {
        self == .reading
            ? "Your current book, with its place, Play and skips." : "Your newest downloads, each ready to play."
    }
}
private struct ReadingWidget: Widget { var body: some WidgetConfiguration { PaperWidget(kind: .reading).body } }
private struct ShelfWidget: Widget { var body: some WidgetConfiguration { PaperWidget(kind: .shelf).body } }
private struct PaperWidget {
    let kind: WidgetKind
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind.id, provider: Provider()) { entry in
            Group {
                if kind == .reading { NowReadingView(state: entry.state) } else { BookshelfView(state: entry.state) }
            }
            .containerBackground(for: .widget) { tiled("pw_binding_cloth", cloth) }
        }
        .configurationDisplayName(kind.name)
        .description(kind.details)
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct PaperArea<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity).background(tiled("pw_paper_day", paper))
    }
}
private struct PageEdges: View {
    var body: some View {
        VStack(spacing: 1) {
            Rectangle().fill(rgb(0xE4DBCA)).frame(height: 2)
            Rectangle().fill(rgb(0xD6CCBB)).frame(height: 2).padding(.horizontal, 2)
            Rectangle().fill(rgb(0xB2A696)).frame(height: 1).padding(.horizontal, 4)
        }
        .padding(.top, 2).frame(height: 8)
    }
}
private struct EmptyState: View {
    var body: some View {
        VStack(spacing: 0) {
            PaperArea {
                Text("Your downloaded books will appear here.").font(.callout).foregroundStyle(secondary)
                    .multilineTextAlignment(.center).padding()
            }
            PageEdges()
        }
        .widgetURL(bookLink(nil, player: false))
    }
}
private struct NoticeView: View {
    let text: String, whole: Bool
    init(_ text: String, whole: Bool) { self.text = text; self.whole = whole }
    var body: some View {
        Text(whole ? text : firstSentence(text)).font(.caption).foregroundStyle(accent)
            .multilineTextAlignment(.center).lineLimit(whole ? 4 : 3)
            .fixedSize(horizontal: false, vertical: true).accessibilityLabel(text)
    }
}
private struct ProgressPair: View {
    let chapter: Double, book: Double
    var body: some View {
        VStack(spacing: 3) {
            bar(chapter, 6, accent); bar(book, 3, secondary)
        }
    }
    private func bar(_ progress: Double, _ height: CGFloat, _ fill: Color) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(secondary.opacity(0.22))
                Capsule().fill(fill).frame(width: geometry.size.width * min(1, max(0, progress)))
            }
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

private struct NowReadingView: View {
    let state: WidgetState
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if let book = state.current {
            VStack(spacing: 0) {
                PaperArea { layout(book) }; PageEdges()
            }
            .widgetURL(bookLink(book.id, player: true))
        } else {
            EmptyState()
        }
    }
    @ViewBuilder private func layout(_ book: WidgetBook) -> some View {
        switch family {
        case .systemSmall: small(book)
        case .systemLarge: large(book)
        default: medium(book)
        }
    }
    private func small(_ book: WidgetBook) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                CoverView(book: book).frame(width: 42, height: 54); ToggleKey(book: book, size: 46)
            }
            .frame(maxWidth: .infinity)
            if let notice = book.notice {
                NoticeView(notice, whole: false)
            } else {
                Text(book.title).font(serif(15, .semibold)).foregroundStyle(ink).lineLimit(1)
                Text(book.segment).font(serif(12, .medium)).foregroundStyle(ink).lineLimit(1)
                ProgressPair(chapter: book.chapterProgress, book: book.bookProgress)
            }
        }
        .padding(8)
    }
    private func medium(_ book: WidgetBook) -> some View {
        HStack(spacing: 10) {
            CoverView(book: book).frame(width: 62, height: 86)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(serif(16, .semibold)).foregroundStyle(ink).lineLimit(1)
                copy(book, large: false)
                Spacer(minLength: 0)
                TransportRow(book: book, back: state.back, forward: state.forward, toggleSize: 44)
            }
        }
        .padding(10)
    }
    private func large(_ book: WidgetBook) -> some View {
        VStack(spacing: 8) {
            CoverView(book: book).frame(width: 116, height: 148).padding(.top, 6)
            Text(book.title).font(serif(21, .bold)).foregroundStyle(ink).lineLimit(2).multilineTextAlignment(.center)
            Text(book.author).font(serif(14, .medium)).foregroundStyle(secondary).lineLimit(1)
            copy(book, large: true).padding(.horizontal, 28)
            Spacer(minLength: 0)
            TransportRow(book: book, back: state.back, forward: state.forward, toggleSize: 62)
        }
        .padding(10)
    }
    @ViewBuilder private func copy(_ book: WidgetBook, large: Bool) -> some View {
        if let notice = book.notice {
            NoticeView(notice, whole: large)
        } else {
            HStack {
                Text(book.segment).font(serif(large ? 15 : 12, .medium)).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(book.remaining).font(large ? Font.callout : Font.caption).foregroundStyle(secondary).lineLimit(1)
            }
            ProgressPair(chapter: book.chapterProgress, book: book.bookProgress)
        }
    }
}
private struct TransportRow: View {
    let book: WidgetBook, back: Int, forward: Int, toggleSize: CGFloat
    var body: some View {
        HStack(spacing: toggleSize > 50 ? 16 : 4) {
            if book.notice == nil { SkipKey(book: book, seconds: back, back: true) }
            ToggleKey(book: book, size: toggleSize)
            if book.notice == nil { SkipKey(book: book, seconds: forward, back: false) }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct BookshelfView: View {
    let state: WidgetState
    var body: some View {
        if state.shelf.isEmpty {
            EmptyState()
        } else {
            GeometryReader { geometry in
                let count = max(1, min(4, Int((geometry.size.width - 110) / 70) + 1))
                let books = Array(state.shelf.prefix(count))
                let titled = geometry.size.height >= 164
                let notice = books.compactMap(\.notice).first
                VStack(spacing: 0) {
                    PaperArea {
                        VStack(spacing: 3) {
                            if let notice { NoticeView(notice, whole: titled) }
                            if notice == nil || titled {
                                HStack(alignment: .bottom, spacing: 5) {
                                    ForEach(books) { book in ShelfLink(book: book, titled: titled) }
                                }
                                .padding(.horizontal, 8).padding(.top, 5)
                            }
                        }
                    }
                    PageEdges()
                    HStack(spacing: 5) {
                        ForEach(books) { book in ToggleKey(book: book, size: 44).frame(maxWidth: .infinity) }
                    }
                    .frame(height: 52).padding(.horizontal, 8)
                }
            }
        }
    }
}
private struct ShelfLink: View {
    let book: WidgetBook, titled: Bool
    var body: some View {
        Link(destination: bookLink(book.id, player: false)) {
            VStack(spacing: 2) {
                CoverView(book: book).frame(maxWidth: 58, maxHeight: titled ? 94 : .infinity)
                if titled { Text(book.title).font(serif(12, .medium)).foregroundStyle(ink).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel("Open \(book.title)")
    }
}

private struct CoverView: View {
    let book: WidgetBook
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if book.chapterProgress > 0 || book.bookProgress > 0 {
                Image(art: "pw_place_ribbon").resizable().frame(width: 10, height: 24).offset(x: 6, y: 8)
            }
            surface
        }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1).accessibilityHidden(true)
    }
    @ViewBuilder private var surface: some View {
        Group {
            if let data = book.cover, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ZStack {
                    Image(art: "pw_cover_cloth").resizable().scaledToFill()
                    VStack {
                        Text(book.title).font(serif(10, .semibold)).foregroundStyle(paleInk).multilineTextAlignment(
                            .center
                        ).lineLimit(3)
                        Spacer(minLength: 2)
                        Text(book.author).font(serif(8)).foregroundStyle(paleInk.opacity(0.9)).lineLimit(1)
                    }
                    .padding(5)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(alignment: .leading) {
            LinearGradient(
                colors: [.black.opacity(0.28), .white.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing
            )
            .frame(width: 7).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }
}

private struct ToggleKey: View {
    let book: WidgetBook, size: CGFloat
    var body: some View {
        if let notice = book.notice {
            Link(destination: bookLink(book.id, player: false)) {
                Text(notice.contains("Repair") ? "Repair" : "Open").font(.caption.bold()).foregroundStyle(accent)
                    .padding(.horizontal, 6).frame(minHeight: 44).background(paper, in: Capsule())
            }
        } else {
            Button(intent: BookCommand(id: book.id, action: book.playing ? "pause" : "play")) {
                Image(art: book.playing ? "pw_pause" : "pw_play").renderingMode(.original).resizable().scaledToFit()
                    .frame(width: size, height: size).frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(book.playing ? "Pause" : book.bookProgress > 0 ? "Resume" : "Play") \(book.title)")
        }
    }
}
private struct SkipKey: View {
    let book: WidgetBook, seconds: Int, back: Bool
    var body: some View {
        Button(intent: BookCommand(id: book.id, action: back ? "back" : "forward")) {
            art.frame(width: 62, height: 38).frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(back ? "Back" : "Forward") \(seconds) seconds in \(book.title)")
    }
    @ViewBuilder private var art: some View {
        if back && seconds == 15 {
            Image(art: "pw_rewind_15").renderingMode(.original).resizable().scaledToFit()
        } else if !back && seconds == 30 {
            Image(art: "pw_forward_30").renderingMode(.original).resizable().scaledToFit()
        } else {
            ZStack {
                Image(art: "pw_key_ivory_skip").renderingMode(.original).resizable().scaledToFit()
                VStack(spacing: 0) {
                    Image(systemName: back ? "arrow.counterclockwise" : "arrow.clockwise").font(
                        .system(size: 9, weight: .bold))
                    Text("\(seconds)").font(serif(10, .bold))
                }
                .foregroundStyle(ink)
            }
        }
    }
}
