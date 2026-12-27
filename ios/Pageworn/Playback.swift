import AVFoundation
import MediaPlayer
import Observation
import UIKit

@MainActor @Observable final class Playback {
    private unowned let reader: Reader
    private let audio = AVPlayer()
    private var itemObservation: NSKeyValueObservation?
    private var number = 0
    private var seekID = UUID()
    private var seeking = false
    private var interrupted = false
    private var retry = false
    private var checkpoint = 0.0
    private var resumeCheckpoint = ResumeCheckpoint()
    private var deadline: Double?
    private var boundary: Double?
    private var lastWindowCheck = Date.distantPast
    private var widgetUpdate = Date.distantPast
    private var artwork: MPMediaItemArtwork?
    private var current: Edition? { reader.current }
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }
    private(set) var position = 0.0
    private(set) var playing = false
    /// A sleep timer stopped playback and nothing has happened since: a shake plays the book again.
    private(set) var slept = false
    private(set) var timer: Int?
    private(set) var remaining = 0.0
    var notice: String?
    var choice: Place? {
        guard let book = current, let place = reader.shelf.places[book.id], place.revision != book.revision else {
            return nil
        }
        return place
    }
    var segment: Segment? {
        guard let map = current?.timeline else { return nil }
        return map.segments[map.index(at: position)]
    }
    var sleepLabel: String {
        if timer != nil { return clockTime(ceil(remaining)) }
        guard reader.shelf.sleep.enabled else { return "" }
        return reader.shelf.sleep.length == 0 ? endLabel : "\(reader.shelf.sleep.length) min"
    }
    var endLabel: String { "End of " + (current?.timeline.division.dropLast().lowercased() ?? "chapter") }

    init(_ reader: Reader) {
        self.reader = reader
        if let edition = reader.current {
            position = min(reader.shelf.places[edition.id]?.position ?? 0, edition.timeline.duration)
        }
        audio.actionAtItemEnd = .pause
        let events = NotificationCenter.default
        events.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) {
            [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let item = note.object as? AVPlayerItem, item === self.audio.currentItem else { return }
                self.ended()
            }
        }
        events.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) {
            [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let item = note.object as? AVPlayerItem, item === self.audio.currentItem else { return }
                self.failed()
            }
        }
        events.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) {
            [weak self] note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            {
                MainActor.assumeIsolated { self?.pause() }
            }
        }
        events.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) {
            [weak self] note in
            MainActor.assumeIsolated {
                guard let self else { return }
                if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    == AVAudioSession.InterruptionType.began.rawValue
                {
                    self.interrupted = self.playing
                    self.audio.pause()
                    self.flush()
                } else if self.interrupted {
                    let flags = AVAudioSession.InterruptionOptions(
                        rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                    self.interrupted = false
                    if !flags.contains(.shouldResume) || !self.activate() {
                        self.pause()
                    } else {
                        self.tick(); self.run()
                    }
                }
            }
        }
        remoteCommands()
        Task {
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(playing ? 50 : 750))
            }
        }
    }

    func press(_ id: String) {
        if reader.shelf.active == id, playing {
            if !extendFade() { pause() }
        } else {
            play(id)
        }
    }

    func play(_ id: String, at requested: Double? = nil) {
        guard let book = reader.shelf.editions[id] else { return }
        slept = false
        if reader.shelf.active != id {
            close()
            reader.shelf.active = id
            position = min(reader.shelf.places[id]?.position ?? 0, book.timeline.duration)
            reader.save()
        } else if playing, requested == nil {
            _ = extendFade(); return
        }
        if choice != nil, requested == nil { reader.showPlayer = true; return }
        guard !book.damaged, book.intact else { damage(); return }
        guard activate() else { return }
        checkWindow()
        let saved = reader.shelf.places[id]
        let start = requested ?? saved?.resume(at: Date()) ?? 0
        notice = nil
        playing = true
        retry = false
        interrupted = false
        position = min(max(0, start), book.timeline.duration)
        if position == book.timeline.duration { position = 0 }
        arm(startLength)
        checkpoint = position
        resumeCheckpoint.begin(at: position, saved: saved, requested: requested)
        move(to: position)
        commit(.exact)
        metadata()
    }

    private var startLength: Int? {
        let s = reader.shelf
        if let last = s.stopTime, let tick = s.stopUptime, let carry = s.carry,
            uptime >= tick, uptime - tick < 300, abs(last.timeIntervalSinceNow) < 300
        {
            return carry
        }
        return s.sleep.enabled ? s.sleep.length : nil
    }

    private func activate() -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            return true
        } catch {
            notice = "Couldn’t start playback. Another app may be using audio."
            return false
        }
    }

    func resolve(_ previous: Bool) {
        guard let choice, let book = current else { return }
        resumeCheckpoint.didNavigate()
        position = previous ? min(choice.position, book.timeline.duration) : 0
        commit(.exact)
        play(book.id, at: position)
    }

    func pause(kind: StopKind = .ordinary) {
        guard playing else { return }
        audio.pause()
        playing = false
        interrupted = false
        slept = false
        arm(nil)
        commit(kind)
        metadata()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func close() {
        pause()
        seekID = UUID()
        seeking = false
        itemObservation = nil
        audio.replaceCurrentItem(with: nil)
        artwork = nil
        reader.shelf.active = nil
        reader.save()
        notice = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func skip(_ seconds: Int) { seek(position + Double(seconds)) }

    func seek(_ seconds: Double) {
        guard let book = current, !book.damaged, choice == nil, seconds.isFinite else { return }
        slept = false
        resumeCheckpoint.didNavigate()
        let end = book.timeline.duration
        position = min(max(seconds, 0), end)
        if timer == 0 { boundary = segment?.end }
        move(to: position)
        if position == end && playing { pause(kind: .exact) } else { commit(playing ? .ordinary : .exact); metadata() }
    }

    // Every asynchronous seek and item callback is scoped to its original book and seek.
    private func move(to seconds: Double, replace: Bool = false) {
        guard let book = current else { return }
        let index = book.timeline.trackIndex(at: seconds)
        let id = UUID()
        seekID = id
        seeking = true
        audio.pause()
        if index != number || audio.currentItem == nil || replace {
            number = index
            let item = AVPlayerItem(url: book.file(index))
            item.audioTimePitchAlgorithm = .timeDomain
            itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                Task { @MainActor in
                    if item === self?.audio.currentItem, item.status == .failed { self?.failed() }
                }
            }
            audio.replaceCurrentItem(with: item)
        }
        limit()
        let target = CMTime(seconds: seconds - book.timeline.starts[index], preferredTimescale: 1000)
        audio.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] ok in
            Task { @MainActor in
                guard let self, self.seekID == id else { return }
                self.seeking = false
                if ok { self.run() } else { self.failed() }
            }
        }
    }

    private func run() {
        if playing && !seeking && !interrupted { audio.playImmediately(atRate: Float(reader.shelf.speed)) }
    }

    private func failed() {
        guard let book = current, !book.damaged else { return }
        if !retry { retry = true; move(to: position, replace: true) } else { damage() }
    }

    private func damage() {
        guard let id = reader.shelf.active else { return }
        pause()
        reader.shelf.editions[id]?.damaged = true
        notice = "This copy couldn’t be opened."
        reader.save()
        reader.publishWidgets()
    }

    private func ended() {
        guard playing, !seeking, let map = current?.timeline else { return }
        let next = number + 1
        let end = next == map.starts.count ? map.duration : map.starts[next]
        if let boundary, boundary <= end + 0.001 { expire(); return }
        position = end
        if position >= map.duration {
            pause(kind: .exact)
        } else {
            retry = false
            move(to: position)
            commit(.ordinary)
            metadata()
        }
    }

    func speed(_ speed: Double) {
        reader.shelf.speed = speed
        reader.save()
        run()
        metadata()
    }

    private func commit(_ kind: StopKind) {
        guard let book = current, resumeCheckpoint.accepts(position) else { return }
        reader.shelf.places[book.id] = Place(
            revision: book.revision, position: position, saved: Date(), kind: kind,
            finished: position >= book.timeline.duration)
        checkpoint = position
        reader.save()
    }

    func flush() { if playing { commit(.ordinary) } }

    func choose(_ length: Int?) {
        checkWindow()
        slept = false
        reader.shelf.sleep.enabled = length != nil
        if let length { reader.shelf.sleep.length = length }
        reader.shelf.carry = nil
        reader.save()
        arm(playing ? length : nil)
    }

    private func arm(_ length: Int?) {
        timer = length
        deadline = nil
        boundary = nil
        audio.volume = 1
        if let length {
            if length == 0 { boundary = segment?.end } else { deadline = uptime + Double(length * 60) }
        }
        limit()
        remaining = countdown
    }

    private var countdown: Double {
        if let deadline { return max(0, deadline - uptime) }
        if let boundary { return max(0, (boundary - position) / reader.shelf.speed) }
        return 0
    }

    private func limit() {
        guard let map = current?.timeline, let item = audio.currentItem else { return }
        let start = map.starts[number]
        let end = number + 1 < map.starts.count ? map.starts[number + 1] : map.duration
        if let boundary, boundary > start, boundary <= end {
            item.forwardPlaybackEndTime = CMTime(seconds: boundary - start, preferredTimescale: 1000)
        } else {
            item.forwardPlaybackEndTime = .invalid
        }
    }

    private func extendFade() -> Bool {
        guard let timer, remaining <= 7.5 else { return false }
        let previous = boundary
        arm(timer)
        if let previous, let map = current?.timeline {
            boundary = map.segments[map.index(at: previous)].end
            limit()
        }
        return true
    }

    private func expire() {
        guard let timer else { return }
        if interrupted {
            playing = false
            interrupted = false
            arm(nil)
            metadata()
            return
        }
        reader.shelf.carry = timer
        reader.shelf.stopTime = Date()
        reader.shelf.stopUptime = uptime
        if resumeCheckpoint.accepts(position) { position = boundary ?? max(0, position - 10) }
        pause(kind: timer == 0 ? .exact : .timed)
        slept = true
        move(to: position)
    }

    /// The book waits for a shake: a timer stopped it, and it did not stop at the end of the book.
    var awaitsShake: Bool {
        guard slept, !playing, let book = current else { return false }
        return reader.shelf.places[book.id]?.finished != true
    }

    /// The phone was shaken while a book waits for it: start it again, as the Play key would.
    func shake() {
        guard awaitsShake, let book = current else { return }
        play(book.id)
    }

    func checkWindow() {
        lastWindowCheck = Date()
        var plan = reader.shelf.sleep
        let start = plan.update(now: Date())
        if plan != reader.shelf.sleep {
            reader.shelf.sleep = plan
            reader.save()
        }
        if start && playing { arm(plan.length) }
    }

    private func tick() {
        if abs(Date().timeIntervalSince(lastWindowCheck)) >= 1 { checkWindow() }
        guard playing, let map = current?.timeline else { return }
        if !seeking, !interrupted {
            let seconds = audio.currentTime().seconds
            if seconds.isFinite {
                let previous = map.index(at: position)
                let sample = min(map.duration, map.starts[number] + seconds)
                if abs(sample - position) >= 0.1 || timer == 0 { position = sample }
                if map.index(at: position) != previous || Date().timeIntervalSince(widgetUpdate) >= 30 { metadata() }
            }
            if abs(position - checkpoint) >= 4.5 { commit(.ordinary) }
        }
        guard timer != nil else { return }
        remaining = countdown
        if remaining <= 0 { expire() } else { audio.volume = Float(min(1, remaining / 7.5)) }
    }

    func intervals() {
        let c = MPRemoteCommandCenter.shared()
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: reader.shelf.back)]
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: reader.shelf.forward)]
    }

    private func remoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        intervals()
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Playback, MPRemoteCommandEvent) -> Void) {
            command.addTarget { [weak self] event in
                Task { @MainActor in if let self, self.current != nil { action(self, event) } }
                return .success
            }
        }
        bind(c.playCommand) { player, _ in if let id = player.current?.id { player.play(id) } }
        bind(c.pauseCommand) { player, _ in if !player.extendFade() { player.pause() } }
        bind(c.togglePlayPauseCommand) { player, _ in if let id = player.current?.id { player.press(id) } }
        bind(c.skipBackwardCommand) { player, _ in player.skip(-player.reader.shelf.back) }
        bind(c.skipForwardCommand) { player, _ in player.skip(player.reader.shelf.forward) }
        bind(c.nextTrackCommand) { player, _ in
            if let target = player.current?.timeline.next(at: player.position) { player.seek(target) }
        }
        bind(c.previousTrackCommand) { player, _ in
            if let target = player.current?.timeline.previous(at: player.position) { player.seek(target) }
        }
        bind(c.changePlaybackPositionCommand) { player, event in
            if let event = event as? MPChangePlaybackPositionCommandEvent { player.seek(event.positionTime) }
        }
    }

    private func metadata() {
        guard let edition = current else { return }
        if artwork == nil, let image = UIImage(contentsOfFile: edition.cover.path) {
            artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: edition.book.title, MPMediaItemPropertyArtist: edition.book.author,
            MPMediaItemPropertyPlaybackDuration: edition.timeline.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing && !interrupted ? reader.shelf.speed : 0,
            MPMediaItemPropertyAlbumTitle: segment?.title ?? "",
            MPNowPlayingInfoPropertyChapterNumber: edition.timeline.index(at: position),
            MPNowPlayingInfoPropertyChapterCount: edition.timeline.segments.count,
        ]
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        widgetUpdate = Date()
        reader.publishWidgets()
    }
}
