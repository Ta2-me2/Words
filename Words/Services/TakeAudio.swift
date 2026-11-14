import AVFoundation
import Observation

/// What a recording looks like: how loud it is, a bar at a time.
nonisolated enum WaveformPeaks {

    /// `count` bars from 0 to 1, the loudest one at 1, or none if the file
    /// cannot be read. Read off the main thread: a take is short, but a file
    /// is still a file.
    static func load(_ url: URL, count: Int) async -> [Float] {
        await Task.detached(priority: .utility) { read(url, count: count) }.value
    }

    private static func read(_ url: URL, count: Int) -> [Float] {
        guard count > 0, let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
        let frames = AVAudioFrameCount(min(file.length, 44_100 * 60))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
              (try? file.read(into: buffer, frameCount: frames)) != nil,
              let samples = buffer.floatChannelData?[0]
        else { return [] }

        let total = Int(buffer.frameLength)
        let bucket = max(1, total / count)
        var peaks = [Float](repeating: 0, count: count)
        for index in 0 ..< count {
            let from = index * bucket
            let to = min(total, from + bucket)
            guard from < to else { continue }
            var loudest: Float = 0
            for sample in from ..< to { loudest = max(loudest, abs(samples[sample])) }
            peaks[index] = loudest
        }
        let top = max(peaks.max() ?? 0, 0.0001)
        return peaks.map { $0 / top }
    }
}

/// Cutting a recording down to the part that is kept.
enum TakeExporter {

    /// Writes `start ..< end` of `url` to `output` as m4a, or says it could not.
    static func trimmed(_ url: URL, from start: Double, to end: Double, into output: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { return false }
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: CMTime(seconds: end, preferredTimescale: 600)
        )
        do {
            try await session.export(to: output, as: .m4a)
            return true
        } catch {
            try? FileManager.default.removeItem(at: output)
            return false
        }
    }
}

/// Plays part of a recording and says where it has got to, for the line that
/// moves across the waveform. Its own player, because `Speaker` plays a whole
/// file.
@Observable
@MainActor
final class TakePlayer: NSObject, AVAudioPlayerDelegate {

    /// What is playing, by the identifier it was started with.
    private(set) var playing: UUID?
    /// Seconds into the file.
    private(set) var position: Double = 0

    private var player: AVAudioPlayer?
    private var ticker: Task<Void, Never>?

    func play(_ url: URL, from start: Double, to end: Double, id: UUID) {
        stop()
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
        player.delegate = self
        player.currentTime = start
        self.player = player
        playing = id
        position = start
        guard player.play() else {
            stop()
            return
        }

        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                guard let self, let player = self.player else { return }
                self.position = player.currentTime
                if player.currentTime >= end || !player.isPlaying {
                    self.stop()
                    return
                }
            }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
