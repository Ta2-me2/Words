import AVFoundation
import SwiftUI

/// The introduction's music and sounds (F50), played.
///
/// What is played is made by `IntroScore` from sine waves and noise, off the
/// main thread, the first time it is wanted; this only plays it, through one
/// small room's reverb. The music loops until the wordmark has formed, a
/// little quieter while the live card may speak.
///
/// The learner can turn all of it off from the corner of the introduction;
/// that is remembered (`soundKey`) and also holds for the next introduction.
@MainActor
final class IntroSound {

    static let shared = IntroSound()

    /// `UserDefaults`: false once the learner has turned the sound off.
    static let soundKey = "intro.sound" // not UI: a defaults key

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    /// Every player into one mixer, and that into the reverb: the reverb has
    /// one input, and a second player connected to it straight disconnected
    /// the first — and a disconnected player that is told to play throws an
    /// Objective-C exception that takes the app down.
    private let submix = AVAudioMixerNode()
    private let music = AVAudioPlayerNode()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: IntroScore.sampleRate, channels: 1)!

    private var buffers: [IntroCue: AVAudioPCMBuffer] = [:]
    private var musicBuffer: AVAudioPCMBuffer?
    private var preparing: Task<Void, Never>?
    private var wantsMusic = false
    private var musicLevel: Float = 0
    private var fading: Task<Void, Never>?
    private var lastTick = Date.distantPast

    /// How loud the music is at full; the sounds are at 1.
    private static let musicVolume: Float = 0.32
    /// While the live card may speak.
    private static let duckedVolume: Float = 0.12

    var isOn: Bool {
        get { UserDefaults.standard.object(forKey: Self.soundKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.soundKey)
            engine.mainMixerNode.outputVolume = newValue ? 1 : 0
        }
    }

    private init() {
        // A room, not a hall: a hall's long tail is what made the sounds ring like bells.
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 22
        engine.attach(reverb)
        engine.attach(submix)
        engine.attach(music)
        connect(music)
        for _ in 0 ..< 8 {
            let voice = AVAudioPlayerNode()
            engine.attach(voice)
            connect(voice)
            voices.append(voice)
        }
        engine.connect(submix, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
        music.volume = 0

        // Headphones in or out: the engine stops and has to be started again.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
    }

    private func connect(_ player: AVAudioPlayerNode) {
        engine.connect(player, to: submix, fromBus: 0, toBus: submix.nextAvailableInputBus, format: format)
    }

    /// Whether `player` can be told to play without AppKit throwing.
    private func canPlay(_ player: AVAudioPlayerNode) -> Bool {
        engine.isRunning && !engine.outputConnectionPoints(for: player, outputBus: 0).isEmpty
    }

    private func restart() {
        guard preparing != nil, !engine.isRunning else { return }
        startEngine()
        if wantsMusic, !music.isPlaying {
            music.stop()
            startMusic()
        }
    }

    // MARK: - Starting and stopping

    /// Renders everything and starts the music fading in. Called again, it
    /// does nothing.
    func begin() {
        guard preparing == nil else { return }
        engine.mainMixerNode.outputVolume = isOn ? 1 : 0
        wantsMusic = true
        preparing = Task { [weak self] in
            // The short sounds first: the first of them is due in a third of a second.
            let cues = await Task.detached(priority: .userInitiated) {
                IntroCue.all.map { ($0, IntroScore.render($0)) }
            }.value
            guard let self else { return }
            for (cue, samples) in cues { self.buffers[cue] = self.buffer(samples) }
            self.startEngine()
            let music = await Task.detached(priority: .userInitiated) { IntroScore.music() }.value
            self.musicBuffer = self.buffer(music)
            if self.wantsMusic { self.startMusic() }
        }
    }

    /// The music fades away; the engine stops once it has.
    func end(over seconds: Double = 2.5) {
        wantsMusic = false
        fade(to: 0, over: seconds) { [weak self] in
            self?.music.stop()
            // Long enough for the last chime to ring out.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard let self, !self.wantsMusic else { return }
                self.engine.stop()
            }
        }
    }

    /// Quieter music while the live card may speak.
    func duck(_ ducked: Bool) {
        guard wantsMusic, music.isPlaying else { return }
        fade(to: ducked ? Self.duckedVolume : Self.musicVolume, over: 0.6)
    }

    // MARK: - Sounds

    func play(_ cue: IntroCue) {
        guard isOn, let buffer = buffers[cue] else { return }
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        guard canPlay(voice) else { return }
        voice.stop()
        voice.volume = Self.volume(of: cue)
        voice.scheduleBuffer(buffer)
        voice.play()
    }

    /// A letter typed: a tick at most every 45 ms, so quick typing is a
    /// patter rather than a buzz.
    func tick() {
        let now = Date()
        guard now.timeIntervalSince(lastTick) > 0.045 else { return }
        lastTick = now
        play(.tick(Int.random(in: 0 ..< IntroCue.tickVariants)))
    }

    private static func volume(of cue: IntroCue) -> Float {
        switch cue {
        // Under the music rather than over it: this is ambient, not a fanfare.
        case .tick: 0.4
        case .spark: 0.35
        case .whoosh: 0.45
        case .chime, .settle: 0.45
        default: 0.55
        }
    }

    // MARK: - Underneath

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            channel.update(from: source.baseAddress!, count: samples.count)
        }
        return buffer
    }

    private func startEngine() {
        guard !engine.isRunning else { return }
        engine.prepare()
        try? engine.start()
    }

    private func startMusic() {
        guard let musicBuffer, canPlay(music), !music.isPlaying else { return }
        music.volume = 0
        musicLevel = 0
        music.scheduleBuffer(musicBuffer, at: nil, options: .loops)
        music.play()
        fade(to: Self.musicVolume, over: 2.5)
    }

    private func fade(to level: Float, over seconds: Double, then: (@MainActor () -> Void)? = nil) {
        fading?.cancel()
        let from = musicLevel
        fading = Task { [weak self] in
            let steps = max(1, Int(seconds * 30))
            for step in 1 ... steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                guard !Task.isCancelled, let self else { return }
                let u = Float(step) / Float(steps)
                self.musicLevel = from + (level - from) * u
                self.music.volume = self.musicLevel
            }
            then?()
        }
    }
}

/// The small speaker in the corner of the introduction: sound on or off.
struct IntroSoundButton: View {
    @State private var isOn = IntroSound.shared.isOn

    var body: some View {
        Button {
            isOn.toggle()
            IntroSound.shared.isOn = isOn
        } label: {
            Image(systemName: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.secondaryText)
                .frame(width: 30, height: 30)
                .background(.thinMaterial, in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(isOn ? Text("Turn the sound off") : Text("Turn the sound on"))
        .accessibilityLabel(isOn ? Text("Sound On") : Text("Sound Off"))
    }
}
