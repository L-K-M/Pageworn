import SwiftUI
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        DownloadActivity.shared.register()
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        if let id = response.notification.request.content.userInfo["book"] as? String {
            await MainActor.run { Reader.shared.detailLink = id }
        }
    }
}

@main struct PagewornApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.scenePhase) var phase
    @State private var reader = Reader.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if reader.readOnly {
                    Text(reader.storageFailure ?? "").padding()
                } else if reader.shelf.account == nil {
                    NavigationStack { Connect() }
                } else {
                    Home()
                }
            }
            .environment(reader)
            .tint(Color.oxblood).foregroundStyle(Color.ink)
            .preferredColorScheme(.light)
            .onOpenURL { url in
                guard url.scheme == "pageworn",
                    let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
                        $0.name == "id"
                    })?.value,
                    reader.shelf.editions[id] != nil
                else { return }
                if url.host == "player" && reader.shelf.active == id {
                    reader.showPlayer = true
                } else {
                    reader.detailLink = id
                }
            }
            .onChange(of: phase) {
                if phase == .active {
                    reader.player.checkWindow(); reader.wake(); reader.publishWidgets()
                } else {
                    reader.player.flush()
                }
            }
            // A book a sleep timer stopped plays again when the phone is shaken.
            .background { ShakeHost(armed: reader.player.awaitsShake) { reader.player.shake() } }
        }
    }
}

struct Home: View {
    @Environment(Reader.self) var reader
    @State private var path = [Book]()
    @State private var search = ""
    @State private var order = [String]()
    @State private var didStart = false
    private var local: Bool { reader.shelf.downloaded }

    var body: some View {
        @Bindable var reader = reader
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text(local ? "Downloaded" : "Library").font(.book(28, "Bold"))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        NavigationLink {
                            SettingsView()
                        } label: {
                            Mark("settings").frame(width: 48, height: 48).contentShape(Rectangle())
                        }.accessibilityLabel("Settings")
                    }
                    .padding(.leading, 20).padding(.trailing, 10)
                    Divider()
                    if let failure = reader.storageFailure {
                        Button(failure + " Retry") { reader.save() }.padding()
                    }
                    ZStack {
                        library.opacity(local ? 0 : 1).allowsHitTesting(!local).accessibilityHidden(local)
                        downloaded.opacity(local ? 1 : 0).allowsHitTesting(local).accessibilityHidden(!local)
                    }
                    if let message = reader.player.notice {
                        HStack {
                            Text(message).font(.footnote)
                            Button("Dismiss") { reader.player.notice = nil }
                        }.padding(.horizontal)
                    }
                    if let edition = reader.current { MiniPlayer(edition: edition) }
                }
                .boundPage()
                Bookmarks()
            }
            .background(alignment: .top) { Color.paper.frame(height: 1).ignoresSafeArea(edges: .top) }
            .background { Paper(cloth: true).ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Book.self) { Detail(book: $0) }
        }
        .fullScreenCover(isPresented: $reader.showPlayer) { PlayerView() }
        .onChange(of: reader.detailLink, initial: true) {
            guard let id = reader.detailLink, let edition = reader.shelf.editions[id] else { return }
            reader.showPlayer = false
            path = [edition.book]
            reader.detailLink = nil
        }
        .onChange(of: local, initial: true) { reorder() }
        .onChange(of: Set(reader.shelf.editions.keys)) { reorder() }
        .task {
            guard !didStart else { return }
            didStart = true
            await reader.refresh(cold: true)
        }
    }

    private func reorder() {
        order = reader.orderedEditions.map(\.id)
    }

    private var filtered: [Book] {
        reader.shelf.order.sorted(
            reader.catalog.books.filter {
                search.isEmpty || $0.title.localizedStandardContains(search)
                    || $0.author.localizedStandardContains(search)
            })
    }

    private var library: some View {
        @Bindable var reader = reader
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if reader.shelf.libraries.count > 1 {
                    Picker("Library", selection: $reader.shelf.selected) {
                        ForEach(reader.shelf.libraries) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .onChange(of: reader.shelf.selected) {
                        reader.loadCatalog()
                        reader.save()
                        Task { await reader.refresh() }
                    }
                }
                if reader.shelf.selected != nil {
                    HStack {
                        HStack(spacing: 8) {
                            Mark("search", 21)
                            TextField("Search title or author", text: $search).autocorrectionDisabled()
                            if !search.isEmpty {
                                Button {
                                    search = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                                }
                                .accessibilityLabel("Clear search")
                            }
                        }.outlineField()
                        Menu {
                            Picker("Sort by", selection: $reader.shelf.order) {
                                ForEach(Order.allCases, id: \.self) { Text($0.rawValue) }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Sort by").accessibilityValue(reader.shelf.order.rawValue)
                        .onChange(of: reader.shelf.order) { reader.save() }
                    }
                }
                if let issue = reader.issue {
                    Text(issue)
                    if let date = reader.catalog.refreshed { Text("Last updated \(date.formatted())").font(.footnote) }
                    if issue.contains("Local Network") { NetworkSettingsLink() }
                    if !reader.signedIn {
                        NavigationLink("Sign in") { Connect(existing: reader.shelf.addresses.first) }
                    } else {
                        HStack {
                            Button("Retry") { Task { await reader.refresh() } }
                            Spacer()
                            NavigationLink("Server addresses") { Addresses() }
                        }
                    }
                } else if reader.loading {
                    HStack {
                        ProgressView(); Text("Loading your library…")
                    }
                } else if reader.shelf.libraries.isEmpty {
                    Text("This account has no audiobook libraries.")
                    Button("Check again") { Task { await reader.refresh() } }
                } else if filtered.isEmpty {
                    Text(search.isEmpty ? "This library has no audiobooks yet." : "No books match your search.")
                }
                ForEach(filtered) { book in
                    BookRow(book: book)
                    Divider()
                }
            }.foregroundStyle(Color.ink).padding(.horizontal, 20).padding(.vertical, 14)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await reader.refresh() }
    }

    private var downloaded: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !reader.shelf.jobs.isEmpty {
                    Text("Downloading").font(.book(21, "Bold")).accessibilityAddTraits(.isHeader)
                    ForEach(reader.shelf.jobs) { job in
                        BookRow(book: job.book)
                        Divider()
                    }
                }
                if order.isEmpty && reader.shelf.jobs.isEmpty {
                    Text("Your downloaded books will appear here.").foregroundStyle(Color.pencil)
                    Button("Browse library") {
                        reader.shelf.downloaded = false; reader.save()
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 145), spacing: 14)], spacing: 20) {
                    ForEach(order, id: \.self) { id in
                        if let local = reader.shelf.editions[id] {
                            VStack {
                                GeometryReader { geo in
                                    ZStack(alignment: .bottomTrailing) {
                                        NavigationLink(value: local.book) {
                                            Cover(book: local.book, local: local, size: geo.size.width)
                                                .opacity(local.damaged ? 0.6 : 1)
                                        }
                                        .accessibilityLabel(local.book.title + ", " + local.book.author)
                                        .accessibilityValue(reader.placeLabel(local))
                                        if !local.damaged { PlayKey(book: local.book, size: 34).offset(x: 10, y: 10) }
                                    }
                                }.aspectRatio(1, contentMode: .fit)
                                if local.damaged { Text("Repair needed").font(.footnote) }
                            }
                        }
                    }
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension Reader {
    var orderedEditions: [Edition] {
        shelf.editions.values.sorted {
            let lhs = shelf.places[$0.id]?.saved ?? .distantPast
            let rhs = shelf.places[$1.id]?.saved ?? .distantPast
            if lhs != rhs { return lhs > rhs }
            if $0.downloaded != $1.downloaded { return $0.downloaded > $1.downloaded }
            return ($0.book.title, $0.id) < ($1.book.title, $1.id)
        }
    }

    func placeLabel(_ edition: Edition) -> String {
        if edition.damaged { return "Repair needed" }
        guard let place = shelf.places[edition.id] else { return "New" }
        if place.revision != edition.revision { return "Choose where to start" }
        if place.finished { return "Finished" }
        let map = edition.timeline
        return map.segments[map.index(at: place.position)].title + " · " + clockTime(map.duration - place.position)
            + " left"
    }
}

/// Reports the system's shake gesture. UIKit delivers it to the first responder, so this takes
/// that role only while [armed]: a shake while the app is in the background, or the phone locked,
/// is not heard at all.
struct ShakeHost: UIViewControllerRepresentable {
    let armed: Bool
    let onShake: () -> Void

    func makeUIViewController(context: Context) -> ShakeController {
        ShakeController(armed: armed, onShake: onShake)
    }

    func updateUIViewController(_ controller: ShakeController, context: Context) {
        controller.onShake = onShake
        controller.setArmed(armed)
    }
}

final class ShakeController: UIViewController {
    var onShake: () -> Void
    private var armed: Bool

    init(armed: Bool, onShake: @escaping () -> Void) {
        self.armed = armed
        self.onShake = onShake
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("ShakeController is made in code only")
    }

    override var canBecomeFirstResponder: Bool { armed }

    func setArmed(_ armed: Bool) {
        guard armed != self.armed else { return }
        self.armed = armed
        if armed {
            becomeFirstResponder()
        } else if isFirstResponder {
            resignFirstResponder()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if armed { becomeFirstResponder() }
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        guard armed, motion == .motionShake else { return }
        onShake()
    }
}
