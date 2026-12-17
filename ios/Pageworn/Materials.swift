import SwiftUI

extension Color {
    static let paper = Color(red: 243 / 255, green: 235 / 255, blue: 217 / 255)
    static let raised = Color(red: 250 / 255, green: 245 / 255, blue: 233 / 255)
    static let ink = Color(red: 48 / 255, green: 37 / 255, blue: 30 / 255)
    static let pencil = Color(red: 98 / 255, green: 82 / 255, blue: 67 / 255)
    static let oxblood = Color(red: 131 / 255, green: 56 / 255, blue: 40 / 255)
    static let cloth = Color(red: 35 / 255, green: 56 / 255, blue: 49 / 255)
    static let gilt = Color(red: 221 / 255, green: 187 / 255, blue: 124 / 255)
}

extension Font {
    static func book(_ size: CGFloat = 17, _ face: String = "Regular") -> Font {
        .custom("Spectral-" + face, size: size, relativeTo: size >= 23 ? .title2 : .body)
    }
}

struct Paper: View {
    var cloth = false
    var body: some View {
        (cloth ? Color.cloth : Color.paper)
            .overlay {
                Image(art: cloth ? "pw_binding_cloth" : "pw_paper_day")
                    .resizable(resizingMode: .tile).opacity(cloth ? 0.95 : 0.42)
            }.accessibilityHidden(true)
    }
}

extension View {
    func boundPage() -> some View {
        background { Paper().ignoresSafeArea(edges: [.top, .horizontal]) }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22))
            .background {
                ForEach(1...5, id: \.self) { level in
                    UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22)
                        .fill(Color.paper).brightness(-0.03 * Double(level))
                        .overlay(alignment: .bottom) { Divider() }
                        .offset(y: CGFloat(level) * 2).zIndex(Double(-level))
                }
            }.padding(.bottom, 10)
    }

    func page() -> some View {
        scrollContentBackground(.hidden)
            .background { Paper().ignoresSafeArea() }
            .foregroundStyle(Color.ink)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(Color.paper, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
    }

    func outlineField() -> some View {
        padding(.horizontal, 12).frame(minHeight: 46)
            .background(Color.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(Color.pencil, lineWidth: 1) }
    }
}

struct Mark: View {
    let name: String
    var size: CGFloat = 26
    init(_ name: String, _ size: CGFloat = 26) { self.name = name; self.size = size }
    var body: some View {
        Image(art: "pw_pencil_" + name).renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct KeyStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.12 : 0)
            .offset(y: configuration.isPressed && !reduce ? 2 : 0)
            .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PlayKey: View {
    @Environment(Reader.self) var reader
    let book: Book
    @State var lastPress = Date.distantPast
    var size: CGFloat = 42
    var body: some View {
        let playing = reader.shelf.active == book.id && reader.player.playing
        Button {
            guard Date().timeIntervalSince(lastPress) > 0.3 else { return }
            lastPress = Date()
            reader.sound(key: true)
            if playing {
                if reader.player.playing && reader.shelf.active == book.id { reader.player.press(book.id) }
            } else {
                reader.player.play(book.id)
            }
        } label: {
            Image(art: playing ? "pw_pause" : "pw_play").resizable().scaledToFit().frame(width: size, height: size)
                .frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(KeyStyle())
            .accessibilityLabel((playing ? "Pause " : "Play ") + book.title)
    }
}

struct Cover: View {
    @Environment(Reader.self) var reader
    let book: Book
    var local: Edition?
    var size: CGFloat
    var ribbon = true
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(art: "pw_cover_cloth").resizable()
                    .overlay {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(book.title).font(.book(min(23, size / 7), "SemiBold")).lineLimit(4)
                            Spacer(minLength: 2)
                            Text(book.author).font(.book(min(15, size / 10))).lineLimit(2).padding(.trailing, size / 5)
                        }.minimumScaleFactor(0.65).foregroundStyle(Color.paper)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, size * 0.12).padding(.trailing, size * 0.06).padding(
                                .vertical, size * 0.1)
                    }
                    .frame(width: size, height: size)
            }
        }
        .overlay(alignment: .leading) {
            LinearGradient(
                colors: [.black.opacity(0.26), .white.opacity(0.12), .black.opacity(0.19), .clear],
                startPoint: .leading, endPoint: .trailing
            ).frame(width: size * 0.09)
        }
        .clipShape(RoundedRectangle(cornerRadius: size * 0.035))
        .shadow(color: .black.opacity(0.27), radius: size * 0.025, x: 1, y: size * 0.025)
        .overlay(alignment: .bottomLeading) {
            if ribbon, let place = reader.shelf.places[book.id], place.position > 0 && !place.finished {
                Image(art: "pw_place_ribbon").resizable().scaledToFit().frame(width: size * 0.12, height: size * 0.14)
                    .offset(x: size * 0.12, y: size * 0.13)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: local?.generation.uuidString ?? book.coverKey) {
            image = nil
            let key = (local?.generation.uuidString ?? book.coverKey) as NSString
            if let cached = reader.coverCache.object(forKey: key) { image = cached; return }
            let source: UIImage?
            if let local {
                source = UIImage(contentsOfFile: local.cover.path)
            } else if let data = await reader.cover(book) {
                source = UIImage(data: data)
            } else {
                source = nil
            }
            if let source, let small = await source.byPreparingThumbnail(ofSize: CGSize(width: 960, height: 960)),
                !Task.isCancelled
            {
                reader.coverCache.setObject(small, forKey: key)
                image = small
            }
        }
    }
}

struct Bookmarks: View {
    @Environment(Reader.self) var reader
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.dynamicTypeSize) var type
    var body: some View {
        HStack(spacing: 0) {
            tab("Library", downloaded: false)
            tab("Downloaded", downloaded: true)
        }.frame(height: type.isAccessibilitySize ? 85 : 68).clipped()
    }

    func tab(_ label: String, downloaded: Bool) -> some View {
        let selected = reader.shelf.downloaded == downloaded
        let width: CGFloat = type.isAccessibilitySize ? 148 : 118
        return Button {
            reader.sound()
            reader.shelf.downloaded = downloaded
            reader.save()
        } label: {
            ZStack(alignment: .top) {
                Image(art: downloaded ? "pw_tab_oxblood" : "pw_tab_flax").resizable()
                    .frame(width: width, height: width * 0.75).offset(y: -width * 0.22)
                Text(label).font(.book(16, selected ? "Bold" : "Medium"))
                    .foregroundStyle(downloaded ? Color.paper : Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.5).frame(width: width - 8, height: width * 0.36)
                    .overlay(alignment: .bottom) {
                        if selected {
                            Path { path in
                                path.move(to: .zero); path.addLine(to: CGPoint(x: width * 0.58, y: 0))
                            }
                            .stroke(style: StrokeStyle(lineWidth: 1.6, dash: [4, 2]))
                            .foregroundStyle(downloaded ? Color.paper : Color.ink)
                            .frame(width: width * 0.58, height: 3)
                        }
                    }
            }
            .offset(y: selected ? 0 : -7)
            .animation(reduce ? nil : .easeOut(duration: 0.14), value: selected)
            .frame(maxWidth: .infinity).frame(height: width * 0.56, alignment: .top).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
