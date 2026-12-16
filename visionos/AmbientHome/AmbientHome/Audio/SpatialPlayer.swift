import AVFoundation
import Foundation
import RealityKit

/// Plays one track at a time. With an entity, the sound comes *from the object* (RealityKit spatial
/// audio, needs a local file, so the preview is cached first). Without one (window-only), it streams
/// through AVPlayer.
@MainActor
final class SpatialPlayer {
    private var controller: AudioPlaybackController?
    private var avPlayer: AVPlayer?
    private var loopObserver: NSObjectProtocol?
    private var requestedTrackID: String?
    /// What is sounding now, and from where (nil entity = the window).
    private var playingTrackID: String?
    private weak var playingEntity: Entity?
    /// When the current track (re)started and from which second, to know where it is now.
    private var startedAt: Date?
    private var startOffset: TimeInterval = 0
    /// Length of the current track in seconds (0 until known).
    private(set) var duration: TimeInterval = 0

    /// Seconds into the current track (0 if nothing is playing).
    var elapsed: TimeInterval {
        startedAt.map { startOffset + Date.now.timeIntervalSince($0) } ?? 0
    }

    /// `from` = seconds into the track to start at (resuming an object you came back to).
    /// The same song moving between the window and its object carries on from where it is: the
    /// new output starts at the same second, then the old one fades out, so there's no gap.
    /// The same song from the same place isn't touched at all.
    func play(trackID: String, remote: URL, on entity: Entity?, from: TimeInterval = 0) async throws {
        let sameTrack = playingTrackID == trackID && startedAt != nil
        if sameTrack, entity == nil ? avPlayer != nil : (controller != nil && playingEntity === entity) {
            requestedTrackID = trackID
            if let dancer = entity?.findEntity(named: PulseComponent.beatTarget),
               dancer.components[PulseComponent.self]?.player == nil {
                let file = try await Self.cachedFile(trackID: trackID, remote: remote)
                if playingTrackID == trackID { followBeat(dancer, file: file, trackID: trackID) }
            }
            return
        }
        requestedTrackID = trackID
        // Both ways play the downloaded .mp3: the remote URL has no file type (…/mp31/), and
        // AVPlayer streaming it stayed silent on the headset.
        let file = try await Self.cachedFile(trackID: trackID, remote: remote)
        guard requestedTrackID == trackID else { return } // a newer request won the race
        guard let entity else {
            try? AVAudioSession.sharedInstance().setActive(true)
            let p = AVPlayer(url: file)
            p.actionAtItemEnd = .none   // loops, like the spatial one
            let observer = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: p.currentItem, queue: .main
            ) { [weak p] _ in
                p?.seek(to: .zero); p?.play()
            }
            var at = sameTrack && playingTrackID == trackID ? elapsed : from
            if duration > 0, sameTrack { at = at.truncatingRemainder(dividingBy: duration) }
            if at > 0 { await p.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
            if sameTrack, playingTrackID == trackID, elapsed - at > 0.05 {
                // the old output kept going while this one got ready: catch up with it
                at = duration > 0 ? elapsed.truncatingRemainder(dividingBy: duration) : elapsed
                await p.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            guard requestedTrackID == trackID else {
                NotificationCenter.default.removeObserver(observer)
                return
            }
            retire()
            loopObserver = observer
            p.play()
            avPlayer = p
            playingTrackID = trackID; playingEntity = nil
            if !sameTrack { duration = 0 }
            startedAt = .now; startOffset = at
            await measure(file, trackID: trackID)
            return
        }
        var config = AudioFileResource.Configuration()
        config.shouldLoop = true
        config.loadingStrategy = .stream   // don't decode the whole song into memory first
        let resource = try await AudioFileResource(contentsOf: file, configuration: config)
        guard requestedTrackID == trackID else { return }
        entity.components.set(SpatialAudioComponent(gain: -3))
        var at = sameTrack && playingTrackID == trackID ? elapsed : from
        retire()
        let c = entity.playAudio(resource)
        if at > 0 {
            // the track loops, so a long absence wraps around
            let length = resource.duration.components.seconds
            if length > 0 { at = at.truncatingRemainder(dividingBy: TimeInterval(length)) }
            c.seek(to: .seconds(at))
        }
        controller = c
        playingTrackID = trackID; playingEntity = entity
        if !sameTrack { duration = 0 }
        startedAt = .now; startOffset = at
        if let dancer = entity.findEntity(named: PulseComponent.beatTarget) {
            followBeat(dancer, file: file, trackID: trackID)
        }
        // the resource reports no length here, so read it from the file
        await measure(file, trackID: trackID)
    }

    private func followBeat(_ dancer: Entity, file: URL, trackID: String) {
        guard var pulse = dancer.components[PulseComponent.self] else { return }
        pulse.player = self
        pulse.beat = nil
        dancer.components.set(pulse)
        // Decoding runs off the render thread and never delays playback.
        Task { [weak self, weak dancer] in
            let beat = await Task.detached(priority: .utility) { try? DanceBeat.read(file) }.value
            guard self?.playingTrackID == trackID, let dancer else { return }
            dancer.components[PulseComponent.self]?.beat = beat
        }
    }

    private func measure(_ file: URL, trackID: String) async {
        if let d = try? await AVURLAsset(url: file).load(.duration), d.isNumeric, requestedTrackID == trackID {
            duration = d.seconds
        }
    }

    /// Lets what's sounding now fade out (a quarter second) while the next output takes over.
    private func retire() {
        if let c = controller {
            c.fade(to: -60, duration: 0.25)
            Task { try? await Task.sleep(for: .milliseconds(300)); c.stop() }
        }
        if let p = avPlayer {
            Task {
                for i in 1...6 { p.volume = 1 - Float(i) / 6; try? await Task.sleep(for: .milliseconds(50)) }
                p.pause()
            }
        }
        controller = nil
        avPlayer = nil
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
    }

    func stop() {
        requestedTrackID = nil
        playingTrackID = nil
        startedAt = nil
        duration = 0
        controller?.stop()
        controller = nil
        avPlayer?.pause()
        avPlayer = nil
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
    }

    /// Downloads a track in the background so it starts instantly when its object is chosen.
    static func prefetch(trackID: String, remote: URL) async {
        _ = try? await fileTask(trackID: trackID, remote: remote).value
    }

    /// One download per track: a play request that arrives mid-prefetch waits for that download
    /// instead of starting a second one.
    private static var inflight: [String: Task<URL, Error>] = [:]

    private static func cachedFile(trackID: String, remote: URL) async throws -> URL {
        try await fileTask(trackID: trackID, remote: remote).value
    }

    private static func fileTask(trackID: String, remote: URL) -> Task<URL, Error> {
        if let t = inflight[trackID] { return t }
        let t = Task { () throws -> URL in
            do {
                return try await download(trackID: trackID, remote: remote)
            } catch {
                inflight[trackID] = nil   // let a later request try again
                throw error
            }
        }
        inflight[trackID] = t
        return t
    }

    nonisolated private static func download(trackID: String, remote: URL) async throws -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "ambient-audio", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appending(path: "\(trackID).mp3")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let (tmp, resp) = try await URLSession.shared.download(from: remote)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: tmp, to: file)
        return file
    }
}

/// Approximate a steady beat from the first 24 seconds of the already cached preview.
struct DanceBeat: Sendable {
    let period: Double
    let offset: Double

    static func read(_ url: URL) throws -> DanceBeat? {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount((format.sampleRate / 100).rounded())
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        var onset = [Float]()
        var previous: Float = 0
        for _ in 0..<min(2400, Int(file.length) / Int(frames)) {
            try file.read(into: buffer, frameCount: frames)
            guard buffer.frameLength == frames, let channel = buffer.floatChannelData?[0] else { break }
            var sum: Float = 0
            for i in 0..<Int(frames) { sum += channel[i] * channel[i] }
            let energy = sqrt(sum / Float(frames))
            onset.append(max(0, energy - previous))
            previous = energy
        }
        return detect(onset)
    }

    static func detect(_ onset: [Float]) -> DanceBeat? {
        guard onset.count >= 300 else { return nil }
        // Autocorrelation at 80–160 BPM. Prefer the shortest equally strong interval.
        var best: Float = 0
        var period = 0
        for lag in 38...75 {
            var score: Float = 0
            for i in lag..<onset.count { score += onset[i] * onset[i - lag] }
            if score > best { best = score; period = lag }
        }
        guard period > 0 else { return nil }
        // Refine the 10 ms lag so fractional beat intervals do not drift over a loop.
        var result: DanceBeat?
        var strongest: Float = 0
        for step in [0] + (1...40).flatMap({ [$0, -$0] }) {
            let interval = Double(period) + Double(step) / 40
            var bins = [Float](repeating: 0, count: period)
            for (i, strength) in onset.enumerated() where strength > 0 {
                let phase = Double(i) / interval
                let index = Int(((phase - floor(phase)) * Double(period)).rounded()) % period
                bins[index] += strength
            }
            for i in bins.indices {
                let strength = bins[i] + 0.5 * (bins[(i + 1) % period] + bins[(i + period - 1) % period])
                if strength > strongest {
                    strongest = strength
                    result = DanceBeat(period: interval / 100, offset: Double(i) * interval / Double(period) / 100)
                }
            }
        }
        return strongest > 3 * onset.reduce(0, +) / Float(period) ? result : nil
    }
}
