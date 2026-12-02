import AudioToolbox
import AVFoundation

/// Plays a recording as loud as the system voice reads.
///
/// A clip from a film is mixed for a cinema: its dialogue sits 15 dB and more
/// under the voice that reads the word before it (DECISIONS п. 199). Each
/// recording is measured once (`Loudness`), brought to the voice's level by
/// the gain in front of Apple's peak limiter, and the limiter keeps a door
/// slammed in the middle of a line from clipping once the line is turned up.
@MainActor
final class LevelledPlayer {

    /// Called when a recording has been heard to the end, not when it is
    /// stopped.
    var onFinish: () -> Void = {}

    private(set) var isPlaying = false

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0,
        componentFlagsMask: 0
    ))
    /// The format the nodes are joined in: a file of another rate or channel
    /// count joins them again.
    private var format: AVAudioFormat?
    /// Which playing a finishing belongs to; a stopped one says nothing.
    private var generation = 0
    /// Measured once a file, until the file changes.
    private var gains: [URL: (modified: Date?, gain: Double)] = [:]

    init() {
        engine.attach(node)
        engine.attach(limiter)
    }

    /// Whether it began: false for a file that cannot be read or a Mac with
    /// nothing to play it on.
    func play(_ url: URL) -> Bool {
        stop()
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, buffer.frameLength > 0
        else { return false }

        if format != buffer.format {
            engine.stop()
            engine.disconnectNodeOutput(node)
            engine.disconnectNodeOutput(limiter)
            engine.connect(node, to: limiter, format: buffer.format)
            engine.connect(limiter, to: engine.mainMixerNode, format: buffer.format)
            format = buffer.format
        }
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0,
                              AudioUnitParameterValue(gain(for: url, buffer: buffer)), 0)
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            return false
        }

        generation += 1
        let current = generation
        node.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(current) }
        }
        node.play()
        isPlaying = true
        return true
    }

    func stop() {
        generation += 1
        guard isPlaying else { return }
        isPlaying = false
        node.stop()
    }

    private func finished(_ playing: Int) {
        guard playing == generation, isPlaying else { return }
        isPlaying = false
        node.stop()
        // Not left running between words: a running engine holds the output
        // device open.
        engine.stop()
        onFinish()
    }

    private func gain(for url: URL, buffer: AVAudioPCMBuffer) -> Double {
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let known = gains[url], known.modified == modified { return known.gain }

        var level: Double?
        if let data = buffer.floatChannelData {
            let count = Int(buffer.frameLength)
            let channels = (0 ..< Int(buffer.format.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: count)) }
            level = Loudness.level(Loudness.mono(channels), sampleRate: buffer.format.sampleRate)
        }
        let gain = Loudness.gain(for: level)
        gains[url] = (modified, gain)
        return gain
    }
}
