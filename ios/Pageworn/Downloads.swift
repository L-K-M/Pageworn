import Foundation
import BackgroundTasks
import UserNotifications

struct Job: Codable, Identifiable {
    enum State: String, Codable {
        case queued = "Queued", transferring = "Downloading", paused = "Paused"
        case verifying = "Verifying", waiting = "Waiting for connection", failed = "Download stopped"
    }
    let id: UUID
    let book: Book
    var total: Int64
    var state = State.queued
    var received: Int64 = 0
    var attempt = 0
    var next = Date.distantPast
    var message: String?
    var canPause: Bool { [.queued, .transferring, .waiting].contains(state) }
    var fraction: Double { min(1, Double(received) / Double(max(1, total))) }
}

@MainActor final class DownloadActivity {
    static let shared = DownloadActivity()
    let identifier = "ch.lkmc.pageworn.download.queue"
    private var background: BGTask?
    func register() {
        if #available(iOS 26, *) {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
                MainActor.assumeIsolated {
                    guard Reader.shared.worker != nil else { task.setTaskCompleted(success: false); return }
                    self.background = task
                    task.expirationHandler = {
                        Task { @MainActor in
                            if let job = Reader.shared.shelf.jobs.first(where: { $0.id == Reader.shared.running }) {
                                Reader.shared.set(job, .paused)
                            }
                            self.finish(false)
                        }
                    }
                }
            }
        }
    }
    func begin() {
        if #available(iOS 26, *), background == nil {
            let request = BGContinuedProcessingTaskRequest(
                identifier: identifier, title: "Downloading audiobooks", subtitle: "Pageworn")
            request.strategy = .fail
            // iOS may decline continuation. The foreground worker and journal remain usable.
            try? BGTaskScheduler.shared.submit(request)
        }
    }
    func report(_ job: Job) {
        if #available(iOS 26, *), let task = background as? BGContinuedProcessingTask {
            task.progress.totalUnitCount = job.total
            task.progress.completedUnitCount = job.received
        }
    }
    func finish(_ success: Bool) {
        background?.setTaskCompleted(success: success)
        background = nil
    }
}

extension Reader {
    func job(_ id: String) -> Job? { shelf.jobs.first { $0.book.id == id } }

    func download(_ book: Book) {
        let id = book.id
        guard job(id) == nil, pending[id] == nil else { return }
        let request = UUID()
        pending[id] = request
        bookErrors[id] = nil
        Task {
            defer { if pending[id] == request { pending[id] = nil } }
            do {
                guard shelf.canDownload else { throw Problem.denied }
                let item = try await manifest(id).0
                guard item.supported else { throw Problem.unsupported }
                try space(item.size)
                guard pending[id] == request, job(id) == nil else { return }
                let job = Job(id: UUID(), book: item.book, total: item.size)
                shelf.jobs.append(job)
                guard save() else { shelf.jobs.removeLast(); return }
                pump()
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            } catch { if pending[id] == request { bookErrors[id] = error.localizedDescription } }
        }
    }

    func set(_ job: Job, _ state: Job.State) {
        guard let i = shelf.jobs.firstIndex(where: { $0.id == job.id }) else { return }
        let old = shelf.jobs[i]
        shelf.jobs[i].state = state
        shelf.jobs[i].message = nil
        shelf.jobs[i].attempt = 0
        guard save() else { shelf.jobs[i] = old; return }
        if running == job.id { worker?.cancel() }
        pump()
    }

    func cancel(_ job: Job) {
        guard let i = shelf.jobs.firstIndex(where: { $0.id == job.id }) else { return }
        let removed = shelf.jobs.remove(at: i)
        guard save() else { shelf.jobs.insert(removed, at: i); return }
        if running == job.id { worker?.cancel() } else { discard(job.id) }
    }

    func remove(_ id: String) {
        if shelf.active == id { player.close(); showPlayer = false }
        pending[id] = nil
        let before = shelf
        let currentJob = job(id)
        shelf.jobs.removeAll { $0.book.id == id }
        let edition = shelf.editions.removeValue(forKey: id)
        guard save() else { shelf = before; return }
        if let currentJob {
            if running == currentJob.id { worker?.cancel() } else { discard(currentJob.id) }
        }
        if let edition { discard(edition.generation) }
        bookErrors[id] = "Download removed. Your place is saved."
        publishWidgets()
    }

    private func discard(_ id: UUID) {
        let directory = Storage.directory(id)
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do { try FileManager.default.removeItem(at: directory) } catch {
            storageFailure = "Couldn’t free all the space. Pageworn will try again when it reopens."
        }
    }

    func wake() {
        for i in shelf.jobs.indices where shelf.jobs[i].state == .waiting {
            shelf.jobs[i].state = .queued
        }
        pump()
    }

    private func pump() {
        guard worker == nil, !readOnly else { return }
        retryTask?.cancel()
        if let job = shelf.jobs.first(where: { $0.state == .queued || ($0.state == .waiting && $0.next <= Date()) }) {
            running = job.id
            worker = Task { await process(job) }
            DownloadActivity.shared.begin()
        } else if let date = shelf.jobs.filter({ $0.state == .waiting }).map(\.next).min() {
            retryTask = Task {
                try? await Task.sleep(for: .seconds(max(1, date.timeIntervalSinceNow)))
                if !Task.isCancelled { pump() }
            }
        }
    }

    private func process(_ job: Job) async {
        let id = job.id
        var success = false
        defer {
            if !shelf.jobs.contains(where: { $0.id == id }), !success { discard(id) }
            DownloadActivity.shared.finish(success)
            running = nil
            worker = nil
            pump()
        }
        do {
            let edition = try await transfer(job)
            try Task.checkCancellation()
            guard let index = shelf.jobs.firstIndex(where: { $0.id == id }) else { return }
            let previous = shelf.editions[edition.id]
            if shelf.active == edition.id { player.close() }
            // Only this atomic index update makes a generation playable. The directory
            // stays immutable afterward. Relaunch discards unreferenced generations.
            let old = shelf.jobs.remove(at: index)
            shelf.editions[edition.id] = edition
            guard save() else {
                shelf.editions[edition.id] = previous
                shelf.jobs.insert(old, at: index)
                throw Problem.message("Free space and retry the download.")
            }
            success = true
            // Only committed media and the cover belong to the installed edition.
            // This also releases the Ogg originals after successful conversion.
            let keep = Set(edition.files + ["cover"])
            if let entries = try? FileManager.default.contentsOfDirectory(
                at: edition.directory, includingPropertiesForKeys: nil)
            {
                for entry in entries where !keep.contains(entry.lastPathComponent) {
                    try? FileManager.default.removeItem(at: entry)
                }
            }
            if let previous { discard(previous.generation) }
            bookErrors[edition.id] = nil
            publishWidgets()
            let content = UNMutableNotificationContent()
            content.title = "Download complete"
            content.body = edition.book.title
            content.userInfo = ["book": edition.id]
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
        } catch {
            guard let i = shelf.jobs.firstIndex(where: { $0.id == id }), shelf.jobs[i].state != .paused else { return }
            if Task.isCancelled {
                shelf.jobs[i].state = .queued
            } else {
                let problem = error as? Problem
                let waiting =
                    problem == .offline || problem == .session || problem == .localNetwork
                    || {
                        if case .certificate = problem { return true }
                        return false
                    }()
                shelf.jobs[i].attempt += 1
                shelf.jobs[i].state = waiting ? .waiting : .failed
                shelf.jobs[i].next = Date().addingTimeInterval(min(600, 5 * pow(2, Double(shelf.jobs[i].attempt - 1))))
                shelf.jobs[i].message =
                    problem?.localizedDescription ?? "Couldn’t save this audio. Check available space and retry."
            }
            save()
        }
    }

    private func space(_ remaining: Int64) throws {
        let capacity = try Storage.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        if let capacity, capacity < remaining + 1_000_000_000 {
            throw Problem.message("Free \(bytesLabel(remaining + 1_000_000_000 - capacity)) to finish this download.")
        }
    }

    private func update(_ id: UUID, _ state: Job.State, _ count: Int64, _ size: Int64) {
        guard let i = shelf.jobs.firstIndex(where: { $0.id == id }),
            shelf.jobs[i].state != .paused, running == id
        else { return }
        shelf.jobs[i].state = state
        shelf.jobs[i].total = size
        shelf.jobs[i].received = count
        DownloadActivity.shared.report(shelf.jobs[i])
    }

    private func transfer(_ job: Job) async throws -> Edition {
        let folder = Storage.directory(job.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var last = signedIn ? Problem.offline : Problem.session
        for address in routes {
            for attempt in 0...1 {
                do {
                    let item = try await manifest(job.book.id, via: address).0
                    guard item.supported else { throw Problem.unsupported }
                    return try await copy(item, job: job, folder: folder, address: address)
                } catch Problem.mismatch where attempt == 0 { continue } catch Problem.offline {
                    last = .offline; break
                } catch Problem.session { last = .session; break } catch Problem.localNetwork {
                    last = .localNetwork; break
                } catch Problem.certificate(let hash) { last = .certificate(hash); break }
            }
        }
        throw last
    }

    private func copy(_ item: Manifest, job: Job, folder: URL, address: Address) async throws -> Edition {
        var probes = [Probe]()
        var bytes: Int64 = 0
        for (i, track) in item.tracks.enumerated() {
            let path = ["items", item.book.id, "file", track.ino, "download"]
            let remote = try address.endpoint(["api"] + path)
            let source = folder.appendingPathComponent("\(i).\(track.ext)")
            let prior = bytes
            for request in 1...5 {
                try Task.checkCancellation()
                let sink = FileSink(track: track, target: source, remote: remote) { [weak self] n in
                    Task { @MainActor in
                        guard let self, self.job(item.book.id)?.state == .transferring else { return }
                        self.update(job.id, .transferring, prior + n, item.size)
                    }
                }
                if sink.complete { break }
                try space(item.size - bytes - sink.reusableBytes)
                update(job.id, .transferring, bytes, item.size)
                _ = try await read(path, via: address, sink: sink)
                if sink.complete { break }
                if request == 5 { throw Problem.offline }
            }
            try Task.checkCancellation()
            bytes += track.size
            update(job.id, .verifying, bytes, item.size)
            do { probes.append(try await Probe.inspect(source, track: track)) } catch {
                try Task.checkCancellation()
                try? FileManager.default.removeItem(at: source)
                throw Problem.unsupported
            }
        }
        let timeline = try Timeline(
            durations: probes.map(\.seconds), server: item.chapters, embedded: probes.map(\.markers))
        if let art = await cover(item.book, original: true) {
            try? art.write(to: folder.appendingPathComponent("cover"), options: .atomic)
        }
        try Task.checkCancellation()
        let files = probes.map(\.url.lastPathComponent)
        let edition = Edition(
            book: item.book, generation: job.id, revision: item.revision, timeline: timeline, files: files,
            sizes: probes.map { $0.url.byteCount }, downloaded: Date())
        guard edition.intact, edition.sizes.allSatisfy({ $0 > 0 }) else { throw Problem.mismatch }
        return edition
    }
}
