import AVFoundation
import ogg
import opus
import vorbis

struct Probe {
    let url: URL
    let seconds: Double
    let markers: [Marker]

    static func inspect(_ source: URL, track: Track) async throws -> Probe {
        let url: URL
        var markers: [Marker] = []
        if track.isOgg {
            url = source.appendingPathExtension("m4a")
            try? FileManager.default.removeItem(at: url)
            markers = try decodeOgg(source, to: url)
        } else {
            url = source
        }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, try await asset.load(.isPlayable),
            let audio = try await asset.loadTracks(withMediaType: .audio).first
        else { throw Problem.unsupported }
        let decoder = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: audio, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        guard decoder.canAdd(output) else { throw Problem.unsupported }
        decoder.add(output)
        guard decoder.startReading(), output.copyNextSampleBuffer() != nil else { throw Problem.unsupported }
        decoder.cancelReading()
        if let locale = try? await asset.load(.availableChapterLocales).first,
            let groups = try? await asset.loadChapterMetadataGroups(
                withTitleLocale: locale, containingItemsWithCommonKeys: [.commonKeyTitle])
        {
            for group in groups {
                let name = try? await group.items.first?.load(.stringValue)
                markers.append(
                    Marker(start: group.timeRange.start.seconds, end: group.timeRange.end.seconds, title: name))
            }
        }
        return Probe(url: url, seconds: duration, markers: markers)
    }

    // AVPlayer does not accept raw Ogg containers. Convert in bounded blocks while
    // staging, leaving playback, chapter seeking and speed on the native player.
    private static func decodeOgg(_ input: URL, to url: URL) throws -> [Marker] {
        let capacity = 8192
        if let handle = op_open_file(input.path, nil) {
            defer { op_free(handle) }
            let tags = op_tags(handle, 0)
            let markers = comments(count: tags?.pointee.comments, values: tags?.pointee.user_comments)
            var pcm = [Float](repeating: 0, count: capacity * 2)
            try convert(url, rate: 48000, channels: 2, capacity: capacity) { out in
                let n = Int(op_read_float_stereo(handle, &pcm, Int32(capacity * 2)))
                if n > 0 {
                    for i in 0..<n {
                        out[0][i] = pcm[2 * i]
                        out[1][i] = pcm[2 * i + 1]
                    }
                }
                return n
            }
            return markers
        }
        var file = OggVorbis_File()
        guard ov_fopen(input.path, &file) == 0 else { throw Problem.unsupported }
        defer { ov_clear(&file) }
        guard let info = ov_info(&file, 0) else { throw Problem.unsupported }
        let channels = Int(info.pointee.channels)
        let rate = info.pointee.rate
        let tags = ov_comment(&file, 0)
        let markers = comments(count: tags?.pointee.comments, values: tags?.pointee.user_comments)
        try convert(url, rate: Double(rate), channels: channels, capacity: capacity) { out in
            var pcm: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>?
            var stream: Int32 = 0
            let n = ov_read_float(&file, &pcm, Int32(capacity), &stream)
            if n > 0 {
                guard let pcm, let section = ov_info(&file, stream), section.pointee.channels == channels,
                    section.pointee.rate == rate
                else { throw Problem.unsupported }
                for c in 0..<channels {
                    guard let samples = pcm[c] else { throw Problem.unsupported }
                    out[c].update(from: samples, count: n)
                }
            }
            return n
        }
        return markers
    }

    private static func convert(
        _ url: URL, rate: Double, channels: Int, capacity: Int,
        read: (UnsafePointer<UnsafeMutablePointer<Float>>) throws -> Int
    ) throws {
        guard (1...2).contains(channels), (8000...48000).contains(rate) else { throw Problem.unsupported }
        let writer = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: rate, AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: channels * 64000,
            ])
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: writer.processingFormat, frameCapacity: AVAudioFrameCount(capacity)),
            let pointers = buffer.floatChannelData
        else { throw Problem.unsupported }
        while true {
            try Task.checkCancellation()
            let count = try read(pointers)
            if count == 0 { break }
            guard count > 0 else { throw Problem.unsupported }
            buffer.frameLength = AVAudioFrameCount(count)
            try writer.write(from: buffer)
        }
    }

    private static func comments(count: Int32?, values: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> [Marker]
    {
        guard let count, count > 0, let values else { return [] }
        var fields = [String: String]()
        for i in 0..<Int(count) {
            guard let text = values[i].flatMap({ String(validatingCString: $0) }) else { continue }
            let pair = text.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[pair[0].uppercased()] = String(pair[1]) }
        }
        return fields.compactMap { key, value in
            guard key.hasPrefix("CHAPTER"), Int(key.dropFirst(7)) != nil else { return nil }
            let parts = value.split(separator: ":").compactMap { Double($0) }
            guard parts.count == 3 else { return nil }
            return Marker(start: parts[0] * 3600 + parts[1] * 60 + parts[2], end: nil, title: fields[key + "NAME"])
        }
    }
}
