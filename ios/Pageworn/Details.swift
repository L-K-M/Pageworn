import SwiftUI

struct BookRow: View {
    @Environment(Reader.self) var reader
    let book: Book
    var body: some View {
        let edition = reader.shelf.editions[book.id]
        let job = reader.job(book.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                NavigationLink(value: book) {
                    HStack(spacing: 14) {
                        Cover(book: book, local: edition, size: 72)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(book.title).font(.book(17, "SemiBold"))
                            Text(book.author).font(.book(15)).foregroundStyle(Color.pencil)
                            if let job {
                                TransferStatus(job: job)
                            } else if let edition {
                                Text(edition.damaged ? "Repair needed" : "Downloaded").font(.caption)
                            }
                        }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if let job {
                    TransferAction(job: job)
                } else if let edition, !edition.damaged {
                    PlayKey(book: book)
                } else if reader.pending[book.id] != nil {
                    ProgressView()
                } else if reader.shelf.canDownload {
                    Button {
                        reader.download(book)
                    } label: {
                        Mark("download", 30).frame(width: 48, height: 48)
                    }.accessibilityLabel("Download " + book.title)
                }
            }
            if let message = reader.bookErrors[book.id] ?? job?.message {
                Text(message).font(.footnote).foregroundStyle(Color.oxblood)
            } else if !reader.shelf.canDownload && edition == nil {
                Text(Problem.denied.localizedDescription).font(.footnote)
            }
        }
        .contextMenu {
            if let job { Button("Cancel download", role: .destructive) { reader.cancel(job) } }
        }
    }
}

struct TransferStatus: View {
    let job: Job
    var body: some View {
        VStack(alignment: .leading) {
            Text(job.state.rawValue + " · " + job.fraction.formatted(.percent)).font(.caption)
            ProgressView(value: job.fraction).tint(Color.oxblood)
        }.accessibilityElement(children: .combine)
    }
}

struct TransferAction: View {
    @Environment(Reader.self) var reader
    let job: Job
    var body: some View {
        if job.state == .verifying {
            ProgressView()
        } else {
            Button {
                reader.set(job, job.canPause ? .paused : .queued)
            } label: {
                Group {
                    if job.canPause {
                        Image(art: "pw_transfer_pause").resizable().scaledToFit().padding(5)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.title2)
                    }
                }.frame(width: 48, height: 48)
            }.accessibilityLabel((job.canPause ? "Pause download of " : "Resume download of ") + job.book.title)
        }
    }
}

struct Detail: View {
    @Environment(Reader.self) var reader
    let book: Book
    @State private var preview: Manifest?
    @State private var error: String?
    @State private var remove = false
    @State private var checking = false
    private var edition: Edition? { reader.shelf.editions[book.id] }
    private var display: Book { edition?.book ?? preview?.book ?? book }
    private var canSeek: Bool {
        guard let edition, !edition.damaged else { return false }
        return reader.shelf.places[book.id]?.revision ?? edition.revision == edition.revision
    }
    private var map: Timeline? { edition?.timeline ?? preview?.preview }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                Cover(book: display, local: edition, size: 194).padding(.bottom, 15)
                Text(display.title).font(.book(24, "Bold")).multilineTextAlignment(.center).accessibilityAddTraits(
                    .isHeader)
                if !display.author.isEmpty { Text(display.author).font(.book(18, "Medium")) }
                if !display.narrator.isEmpty { Text("Read by \(display.narrator)") }
                Text(
                    [clockTime(map?.duration ?? display.duration), display.bytes > 0 ? bytesLabel(display.bytes) : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                )
                .font(.subheadline).foregroundStyle(Color.pencil)
                controls
                if let message = reader.bookErrors[book.id] ?? error {
                    Text(message).font(.subheadline).foregroundStyle(Color.oxblood)
                }
                if !display.summary.isEmpty {
                    Text(display.summary).font(.book()).textSelection(.enabled).frame(
                        maxWidth: .infinity, alignment: .leading)
                }
                if let map, edition != nil || map.division != "Parts" {
                    Text(map.division).font(.book(21, "Bold")).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(map.segments) { segment in
                        Divider()
                        if canSeek {
                            Button {
                                reader.player.play(book.id, at: segment.start)
                                reader.showPlayer = true
                            } label: {
                                SegmentLine(segment: segment)
                            }
                            .buttonStyle(.plain)
                        } else {
                            SegmentLine(segment: segment)
                        }
                    }
                }
            }.padding(20)
        }
        .page()
        .navigationTitle("Book details")
        .safeAreaInset(edge: .bottom) {
            if let edition = reader.current { MiniPlayer(edition: edition).background { Paper() } }
        }
        .task(id: edition?.generation) {
            guard edition == nil, reader.signedIn else { return }
            checking = true
            defer { checking = false }
            do { preview = try await reader.manifest(book.id).0; error = nil } catch is CancellationError {
                return
            } catch { self.error = error.localizedDescription }
        }
        .confirmationDialog(
            "Remove the download of \(book.title)? Your place will be saved.", isPresented: $remove,
            titleVisibility: .visible
        ) {
            Button("Remove download", role: .destructive) { reader.remove(book.id) }
        }
    }

    @ViewBuilder private var controls: some View {
        if let job = reader.job(book.id) {
            HStack {
                TransferStatus(job: job)
                TransferAction(job: job)
            }
            Text("\(bytesLabel(job.received)) of \(bytesLabel(job.total))").font(.caption)
            if let message = job.message { Text(message) }
            if job.state == .waiting { Button("Retry") { reader.set(job, .queued) } }
            Button("Cancel download", role: .destructive) { reader.cancel(job) }
        } else if let edition, !edition.damaged {
            HStack {
                PlayKey(book: book, size: 56)
                Button {
                    if reader.shelf.active != book.id { reader.player.play(book.id) }
                    reader.showPlayer = true
                } label: {
                    Text(reader.shelf.active == book.id ? "Open player" : "Listen")
                }
            }
            Text(reader.placeLabel(edition)).font(.subheadline)
        } else if checking || reader.pending[book.id] != nil {
            ProgressView()
        } else if preview?.supported == false {
            Text(Problem.unsupported.localizedDescription)
        } else if !reader.shelf.canDownload {
            Text(Problem.denied.localizedDescription)
        } else if !reader.signedIn {
            NavigationLink("Sign in") { Connect(existing: reader.shelf.addresses.first) }
        } else {
            Button(edition == nil ? "Download" : "Repair download") { reader.download(book) }
                .buttonStyle(.borderedProminent).foregroundStyle(Color.paper).controlSize(.large)
        }
        if edition != nil { Button("Remove download", role: .destructive) { remove = true } }
    }
}

struct SegmentLine: View {
    let segment: Segment
    var selected = false
    var body: some View {
        HStack {
            if selected { Mark("check", 20) }
            Text(segment.title).font(.book(17, selected ? "Bold" : "Medium"))
                .foregroundStyle(segment.generated ? Color.pencil : Color.ink).multilineTextAlignment(.leading)
            Spacer()
            Text(clockTime(segment.end - segment.start)).font(.book(15)).monospacedDigit()
        }.frame(minHeight: 44).contentShape(Rectangle())
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
