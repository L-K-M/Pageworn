import SwiftUI

struct MiniPlayer: View {
    @Environment(Reader.self) var reader
    let edition: Edition
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Button {
                    reader.showPlayer = true
                } label: {
                    HStack(spacing: 12) {
                        Cover(book: edition.book, local: edition, size: 44, ribbon: false)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(edition.book.title).font(.book(16, "SemiBold")).lineLimit(1)
                            Text(reader.player.segment?.title ?? "").font(.footnote).foregroundStyle(Color.pencil)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("Open player")
                if !edition.damaged { PlayKey(book: edition.book) }
            }.padding(.horizontal, 18).padding(.vertical, 6)
        }
    }
}

private enum PlayerSheet: String, Identifiable {
    case speed = "Speed", segments = "Chapters", sleep = "Sleep timer"
    var id: Self { self }
}

struct PlayerView: View {
    @Environment(Reader.self) var reader
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) var textSize
    @Environment(\.colorSchemeContrast) var contrast
    @State private var sheet: PlayerSheet?
    @State private var preview: Double?
    /// Arbitrates which scale's finger holds the shared position, so a second finger cannot take it.
    @State private var claim = ScrubClaim()
    /// The place a drag on either scale left, offered back for a few seconds after it lands.
    @State private var undo: Double?
    private var player: Playback { reader.player }
    private var time: Double { preview ?? player.position }
    private var speed: String { reader.shelf.speed.formatted() + "×" }

    var body: some View {
        GeometryReader { geo in
            if let book = reader.current {
                let compact = geo.size.height < 620 || textSize.isAccessibilitySize
                let size = min(geo.size.width * 0.62, max(112, geo.size.height - (compact ? 460 : 506)))
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 12) {
                            Cover(book: book.book, local: book, size: size, ribbon: false)
                                .padding(.top, 18)
                            Text(book.book.title).font(.book(23, "Bold")).multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)
                            if !book.book.author.isEmpty {
                                Text(book.book.author.uppercased()).font(.book(14, "Medium")).tracking(1.15)
                                    .multilineTextAlignment(.center).foregroundStyle(Color.pencil)
                            }
                            Divider().padding(.horizontal, 30)
                            if let message = player.notice { Text(message).font(.subheadline) }
                            if let choice = player.choice {
                                Text("Choose where to start").font(.book(18, "Bold"))
                                Text(
                                    "Previous position \(clockTime(choice.position)) · New duration \(clockTime(book.timeline.duration))"
                                )
                                Button("Use previous position") { player.resolve(true) }
                                Button("Start over") { player.resolve(false) }
                            } else if book.damaged {
                                if let job = reader.job(book.id) {
                                    TransferStatus(job: job)
                                    TransferAction(job: job)
                                } else {
                                    Button("Repair download") { reader.download(book.book) }
                                }
                                if let error = reader.bookErrors[book.id] { Text(error) }
                            } else {
                                scrubbers(book.timeline)
                            }
                        }
                        .padding(.horizontal, 22).padding(.bottom, 16)
                        .frame(minHeight: max(0, geo.size.height - (compact ? 168 : 205)), alignment: .center)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .overlay(alignment: .topLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Mark("collapse", 24).frame(width: 48, height: 48).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Close player").padding(.leading, 8)
                    }
                    .boundPage()
                    deck(book, compact: compact)
                }
                .sheet(item: $sheet) { which in
                    PlayerOptions(which: which, edition: book)
                        .presentationDetents(
                            which == .segments || textSize.isAccessibilitySize ? [.large] : [.medium, .large]
                        )
                        .presentationDragIndicator(.visible)
                }
            }
        }
        .background(alignment: .top) { Color.paper.frame(height: 1).ignoresSafeArea(edges: .top) }
        .background { Paper(cloth: true).ignoresSafeArea() }
        .onChange(of: reader.shelf.active) { if reader.current == nil { dismiss() } }
    }

    private func scrubbers(_ map: Timeline) -> some View {
        let segment = map.segments[map.index(at: time)]
        return VStack(spacing: 0) {
            Text(segment.title).font(.book(17, "MediumItalic")).multilineTextAlignment(.center)
            Groove(
                title: segment.title, scale: .segment, range: segment.start...segment.end, position: time,
                preview: $preview, claim: $claim,
                began: { undo = nil }, moved: offer, seek: player.seek)
            HStack {
                Text(clockTime(time - segment.start))
                Spacer()
                Text("−" + clockTime(ceil(segment.end - time)))
            }
            // The offer stands between the two bars, where neither bar's own line is covered. It
            // rises above the book bar's touch height while it shows, so a tap on it is its own.
            .overlay {
                if let undo {
                    Button {
                        player.seek(undo)
                        self.undo = nil
                    } label: {
                        Text("Undo").font(.book(15, "SemiBold")).foregroundStyle(Color.oxblood)
                            .frame(minWidth: 48, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Undo position change")
                }
            }
            .zIndex(undo == nil ? 0 : 1)
            .padding(.top, 8) // Keep the Undo target below the glass.
            Groove(
                title: "Book", scale: .book, range: 0...map.duration, position: time,
                preview: $preview, claim: $claim,
                marks: map.segments.map(\.start), began: { undo = nil }, moved: offer, seek: player.seek)
            Text("Book · \(clockTime(time)) of \(clockTime(map.duration))").foregroundStyle(Color.pencil)
        }.font(.book(15)).monospacedDigit()
            .task(id: undo) {
                guard undo != nil else { return }
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                undo = nil
            }
    }

    /// A drag that moves the position by a second or more offers the place it left.
    private func offer(_ from: Double, _ to: Double) {
        undo = abs(to - from) >= 1 ? from : nil
    }

    private func deck(_ book: Edition, compact: Bool) -> some View {
        let disabled = book.damaged || player.choice != nil
        return VStack(spacing: compact ? 4 : 12) {
            HStack(spacing: 12) {
                skip(reader.shelf.back, back: true)
                PlayKey(book: book.book, size: compact ? 66 : 82).frame(maxWidth: .infinity)
                skip(reader.shelf.forward, back: false)
            }.disabled(disabled).opacity(disabled ? 0.5 : 1)
            HStack(alignment: .top, spacing: 0) {
                utility(.speed, "Speed") {
                    if reader.shelf.speed == 1 {
                        Mark("speed_1x", 28)
                    } else {
                        Text(speed).font(.book(20, "MediumItalic")).minimumScaleFactor(0.55)
                    }
                }.accessibilityValue(speed)
                rule
                utility(.segments, book.timeline.division) { Mark("chapters", 28) }.disabled(disabled)
                rule
                utility(.sleep, "Sleep") { Mark("sleep", 28) }.accessibilityValue(
                    player.sleepLabel.isEmpty ? "Off" : player.sleepLabel)
            }
            .foregroundStyle(contrast == .increased ? Color.paper : Color.gilt)
        }.padding(.horizontal, 14).padding(.top, compact ? 6 : 14).padding(.bottom, 4)
    }

    private var rule: some View { Rectangle().fill(Color.gilt.opacity(0.4)).frame(width: 1, height: 48) }

    private func utility<Icon: View>(_ kind: PlayerSheet, _ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button {
            reader.sound(); sheet = kind
        } label: {
            VStack(spacing: 0) {
                icon().frame(height: 30)
                Text(title).font(.book(15, "Medium")).lineLimit(1).minimumScaleFactor(0.55)
                Text(kind == .sleep ? player.sleepLabel : " ").font(.book(13)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5).frame(minHeight: 18)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(KeyStyle()).accessibilityLabel(title)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func skip(_ seconds: Int, back: Bool) -> some View {
        Button {
            reader.sound(key: true); player.skip(back ? -seconds : seconds)
        } label: {
            Group {
                if (back && seconds == 15) || (!back && seconds == 30) {
                    Image(art: back ? "pw_rewind_15" : "pw_forward_30").resizable().scaledToFit()
                } else {
                    Image(art: "pw_key_ivory_skip").resizable().scaledToFit().overlay {
                        VStack(spacing: -3) {
                            Image(systemName: back ? "arrow.uturn.backward" : "arrow.uturn.forward").font(
                                .system(size: 12, weight: .medium))
                            Text("\(seconds)").font(.custom("Spectral-Bold", fixedSize: 17))
                        }.foregroundStyle(Color.ink)
                    }
                }
            }.frame(maxWidth: 84, maxHeight: 48).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(KeyStyle()).accessibilityLabel((back ? "Back " : "Forward ") + "\(seconds) seconds")
    }
}

private struct Groove: View {
    let title: String
    /// The scale this bar draws, named when it asks the shared claim for the position.
    let scale: ScrubScale
    let range: ClosedRange<Double>
    let position: Double
    @Binding var preview: Double?
    @Binding var claim: ScrubClaim
    var marks: [Double] = []
    /// Called when a drag starts to move the position, and again with where it began and where it landed.
    let began: () -> Void
    let moved: (Double, Double) -> Void
    let seek: (Double) -> Void
    /// The scale a finger took, and where the position stood when it did. Set while the thumb is in hand.
    @State private var dragRange: ClosedRange<Double>?
    @State private var origin: Double?
    /// These end with their gesture even when the system takes it back, which calls no `onEnded`.
    @GestureState private var held = false
    @GestureState private var dragged = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var whole: Bool { !marks.isEmpty }
    private let trackInset: CGFloat = 9
    /// A fingertip rolls this far while it rests, too little to mean a move.
    private let fingerRest: CGFloat = 2
    private var inset: CGFloat { whole ? trackInset : ChapterThumb.diameter / 2 }

    var body: some View {
        let bounds = dragRange ?? range
        let length = bounds.upperBound - bounds.lowerBound
        let fraction = max(0, min(1, (position - bounds.lowerBound) / length))
        let inHand = dragRange != nil
        GeometryReader { geo in
            let width = max(1, geo.size.width - 2 * inset)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pencil.opacity(0.3)).overlay {
                    Capsule().stroke(Color.pencil.opacity(0.52), lineWidth: 0.7)
                }
                if whole {
                    Capsule().fill(Color.pencil).frame(width: width * fraction)
                    Canvas { context, size in
                        var last = -10.0
                        for mark in marks {
                            let x = width * mark / length
                            if x - last >= 3 {
                                context.fill(
                                    Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.ink))
                                last = x
                            }
                        }
                    }
                    Circle().fill(Color.gilt)
                        .overlay { Circle().stroke(Color.pencil, lineWidth: 1) }
                        .frame(width: 13, height: 13).shadow(radius: inHand ? 2 : 1, y: inHand ? 3 : 1)
                        .scaleEffect(inHand ? 1.45 : 1)
                        .animation(reduce ? nil : .easeOut(duration: inHand ? 0.08 : 0.14), value: inHand)
                        .offset(x: (width * fraction) - 6.5)
                } else {
                    Capsule().fill(Color.oxblood)
                        .overlay {
                            Image(art: "pw_ribbon_oxblood").resizable(resizingMode: .tile).clipShape(Capsule())
                        }
                        .mask(alignment: .leading) { Rectangle().frame(width: width * fraction) }
                }
            }
            .frame(width: width, height: whole ? 5 : 10)
            .overlay(alignment: .leading) {
                if !whole {
                    ChapterThumb(inHand: inHand)
                        .animation(reduce ? nil : .easeOut(duration: inHand ? 0.08 : 0.14), value: inHand)
                        .offset(x: width * fraction - inset)
                }
            }
            .padding(.horizontal, inset)
            .frame(height: geo.size.height).contentShape(Rectangle())
            .gesture(
                SpatialTapGesture().onEnded { tap in
                    // A finger holds the position; a second finger's tap cannot move it.
                    guard claim.tapAllowed else { return }
                    let to = bounds.lowerBound + length * min(1, max(0, (tap.location.x - inset) / width))
                    // A drag that is over quickly ends as a tap too, on the place it has just sought.
                    guard abs(to - position) >= 1 else { return }
                    seek(to)
                    moved(position, to)
                }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 8).updating($dragged) { _, dragged, _ in dragged = true }
                    .onChanged { event in
                        guard !held else { return }
                        if dragRange == nil {
                            guard abs(event.translation.width) > abs(event.translation.height) else { return }
                            take()
                        }
                        slide(to: bounds.lowerBound + length * (event.location.x - inset) / width)
                    }
                    .onEnded { _ in if !held { drop() } }
            )
            // Over the bar rather than in it, so a finger on the thumb reaches neither of its gestures.
            .overlay(alignment: .leading) {
                Color.clear.contentShape(Rectangle()).frame(width: 48)
                    .offset(x: inset + width * fraction - 24)
                    .gesture(hold(along: width, of: length))
                    // A drag that began on the bar already has the thumb. A second finger cannot take it.
                    .allowsHitTesting(held || !dragged)
            }
        }
        // Extend the touch area into the page margins while keeping the track endpoints fixed.
        .padding(.horizontal, trackInset - inset)
        .frame(height: whole ? 46 : 54)
        .accessibilityElement().accessibilityLabel(title)
        .accessibilityValue("\(clockTime(position-bounds.lowerBound)) of \(clockTime(length))")
        .accessibilityAdjustableAction { direction in
            seek(min(bounds.upperBound, max(bounds.lowerBound, position + (direction == .increment ? 10 : -10))))
        }
        .onChange(of: held || dragged) { _, touched in
            if !touched {
                letGo()
                claim.released(scale)
            }
        }
    }

    /// Gives a finger the thumb from the moment it lands on it, and moves the thumb as far as the
    /// finger goes. The distance is measured on the screen, as the thumb moves under it.
    private func hold(along width: CGFloat, of length: Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global).updating($held) { _, held, _ in held = true }
            .onChanged { event in
                if dragRange == nil { take() }
                guard let origin else { return }
                let travel = event.translation.width
                slide(to: origin + length * (travel - min(fingerRest, max(-fingerRest, travel))) / width)
            }
            .onEnded { _ in drop() }
    }

    /// Takes the thumb where it stands. Playback no longer moves it. Refused while the other
    /// scale's finger holds the position, and this gesture then stays refused until every finger
    /// lifts from this bar.
    private func take() {
        guard claim.take(scale) else { return }
        dragRange = range
        origin = position
        preview = position
    }

    private func slide(to place: Double) {
        guard let dragRange else { return }
        let next = min(dragRange.upperBound, max(dragRange.lowerBound, place))
        guard next != preview else { return }
        if preview == origin { began() }
        preview = next
    }

    /// Lets go of the thumb. One that is where it was taken leaves the position alone.
    private func drop() {
        if let origin, let preview, preview != origin {
            seek(preview)
            moved(origin, preview)
        }
        letGo()
    }

    private func letGo() {
        guard dragRange != nil else { return }
        preview = nil
        dragRange = nil
        origin = nil
        claim.letGo(scale)
    }
}

/// A clear lens over the ribbon. In hand it is lifted: larger, rimmed in oxblood, its shadow lower.
private struct ChapterThumb: View {
    static let diameter: CGFloat = 44
    static let heldDiameter: CGFloat = 56
    let inHand: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let high = contrast == .increased
        ZStack {
            if contrast == .standard {
                Circle().fill(
                    LinearGradient(stops: [
                        .init(color: .white.opacity(0.65), location: 0),
                        .init(color: .white.opacity(0.06), location: 0.45),
                        .init(color: .clear, location: 0.65),
                        .init(color: .ink.opacity(0.14), location: 1),
                    ], startPoint: .top, endPoint: .bottom))
                Circle().inset(by: 2).stroke(
                    LinearGradient(colors: [.white, .white.opacity(0.45), .ink.opacity(0.38)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 2.5)
                Circle().inset(by: 4).trim(from: 0.56, to: 0.71)
                    .stroke(.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            Circle().strokeBorder(inHand ? Color.oxblood : Color.ink.opacity(high ? 1 : 0.72),
                                  lineWidth: (high ? 2 : 1) + (inHand ? 1 : 0))
                .shadow(color: high ? .clear : Color.ink.opacity(0.6), radius: inHand ? 4 : 2, y: inHand ? 4 : 2)
            Capsule().fill(Color.ink).frame(width: 2, height: 32)
                .background { Capsule().fill(.white.opacity(0.85)).padding(-1) }
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .scaleEffect(inHand ? Self.heldDiameter / Self.diameter : 1)
    }
}

private struct PlayerOptions: View {
    @Environment(Reader.self) var reader
    @Environment(\.dismiss) var dismiss
    let which: PlayerSheet
    let edition: Edition

    var body: some View {
        let player: Playback = reader.player
        let map = edition.timeline
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(which == .segments ? map.division : which.rawValue)
                        .font(.book(23, "Bold")).padding(.vertical).accessibilityAddTraits(.isHeader)
                    switch which {
                    case .segments:
                        ForEach(map.segments) { segment in
                            Button {
                                player.seek(segment.start); dismiss()
                            } label: {
                                SegmentLine(segment: segment, selected: player.segment == segment)
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    case .speed:
                        ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2], id: \.self) { n in
                            option(n.formatted() + "×", selected: reader.shelf.speed == n) { player.speed(n) }
                        }
                    case .sleep:
                        let selected = player.timer ?? (reader.shelf.sleep.enabled ? reader.shelf.sleep.length : nil)
                        option("Off", selected: selected == nil) { player.choose(nil) }
                        ForEach(reader.shelf.sleep.presets + [0], id: \.self) { n in
                            option(n == 0 ? player.endLabel : "\(n) min", selected: selected == n) { player.choose(n) }
                        }
                        if player.timer != nil { Text("\(player.sleepLabel) remaining").padding(.vertical) }
                    }
                }.padding(22)
            }.onAppear {
                if which == .segments { proxy.scrollTo(player.segment?.id, anchor: .center) }
            }
        }.background { Paper().ignoresSafeArea() }
    }
    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button {
                action(); dismiss()
            } label: {
                HStack {
                    Text(title).font(.book(18))
                    Spacer()
                    if selected { Mark("check") }
                }.frame(minHeight: 50).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            Divider()
        }
    }
}
