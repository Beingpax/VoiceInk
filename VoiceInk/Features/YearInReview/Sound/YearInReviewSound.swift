import AVFoundation
import AppKit

@MainActor
final class YearInReviewSound {
    private static let volume: Float = 0.55

    private let engine = AVAudioEngine()
    private let pads = [AVAudioPlayerNode(), AVAudioPlayerNode()]
    private let accent = AVAudioPlayerNode()
    private let reverb = AVAudioUnitReverb()
    private var activePad = 0
    private var padVolumes: [Float] = [0, 0]
    private var change: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var isEnabled = false
    private var shape: YearInReviewShape?

    init() {
        for player in pads + [accent] {
            engine.attach(player)
            player.volume = 0
        }
        engine.attach(reverb)
        reverb.loadFactoryPreset(.cathedral)
        reverb.wetDryMix = 42

        let mixer = AVAudioMixerNode()
        engine.attach(mixer)
        for player in pads + [accent] { engine.connect(player, to: mixer, format: YearInReviewSynth.format) }
        engine.connect(mixer, to: reverb, format: YearInReviewSynth.format)
        engine.connect(reverb, to: engine.mainMixerNode, format: YearInReviewSynth.format)
        engine.mainMixerNode.outputVolume = Self.volume

        let center = NotificationCenter.default
        func observe(_ name: Notification.Name, object: Any?, _ action: @escaping @MainActor (YearInReviewSound) -> Void) {
            observers.append(
                center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self.map(action) }
                })
        }
        observe(NSApplication.didResignActiveNotification, object: nil) { $0.engine.pause() }
        observe(NSApplication.didBecomeActiveNotification, object: nil) { $0.resume() }
        // Audio device changed.
        observe(.AVAudioEngineConfigurationChange, object: engine) { $0.restart() }
    }

    func setEnabled(_ enabled: Bool, shape: YearInReviewShape) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            play(shape)
        } else {
            fadeOut(over: 0.4)
        }
    }

    func play(_ shape: YearInReviewShape) {
        self.shape = shape
        guard isEnabled else { return }
        change?.cancel()
        change = Task { [weak self] in
            async let pad = YearInReviewSynth.pad(for: shape)
            async let accent = YearInReviewSynth.accent(for: shape)
            let (padBuffer, accentBuffer) = await (pad, accent)
            guard !Task.isCancelled, let self, let padBuffer, let accentBuffer, self.startEngine() else { return }

            self.engine.mainMixerNode.outputVolume = Self.volume
            self.activePad = 1 - self.activePad
            self.padVolumes[self.activePad] = 0
            self.start(self.pads[self.activePad], with: padBuffer, volume: 0, options: .loops)
            self.start(self.accent, with: accentBuffer, volume: 1)
            await self.fade(to: self.activePad, over: 2)
        }
    }

    private func start(
        _ player: AVAudioPlayerNode, with buffer: AVAudioPCMBuffer, volume: Float, options: AVAudioPlayerNodeBufferOptions = []
    ) {
        player.stop()
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: options, completionHandler: nil)
        player.play()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        change?.cancel()
        isEnabled = false
        engine.stop()
    }

    func fadeOut(over seconds: Double) {
        change?.cancel()
        change = Task { [weak self] in
            await self?.fade(to: nil, over: seconds)
            guard !Task.isCancelled, let self else { return }
            self.pads.forEach { $0.stop() }
            self.accent.stop()
            self.engine.stop()
        }
    }

    private func fade(to target: Int?, over seconds: Double) async {
        let from = padVolumes, accentFrom = accent.volume, steps = max(1, Int(seconds * 30))
        for step in 1...steps {
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled else { return }
            let progress = Float(step) / Float(steps)
            for index in pads.indices {
                padVolumes[index] = from[index] + ((index == target ? 1 : 0) - from[index]) * progress
                pads[index].volume = padVolumes[index]
            }
            if target == nil {
                accent.volume = accentFrom * (1 - progress)
                // Fades the echo too.
                engine.mainMixerNode.outputVolume = Self.volume * (1 - progress)
            }
        }
        for index in pads.indices where index != target { pads[index].stop() }
    }

    private func startEngine() -> Bool {
        if engine.isRunning { return true }
        guard NSApp.isActive else { return false }
        return (try? engine.start()) != nil
    }

    private func resume() {
        guard isEnabled, !engine.isRunning, let shape else { return }
        if startEngine(), pads[activePad].isPlaying { return }
        play(shape)
    }

    private func restart() {
        guard isEnabled, let shape else { return }
        play(shape)
    }
}

private enum YearInReviewSynth {
    /// Nothing here is above 5 kHz.
    private static let sampleRate = 24_000.0
    private static let padSeconds = 8.0

    static let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

    private static func notes(for shape: YearInReviewShape) -> [Double] {
        switch shape {
        case .seed: return [45, 52]
        case .cloud, .words: return [45, 52, 57, 64]
        case .city: return [41, 53, 57, 60]
        case .streak: return [45, 52, 57, 61]
        case .app, .book: return [48, 55, 60, 64]
        case .modes, .mac: return [43, 50, 59, 62]
        case .speed: return [41, 53, 57, 64]
        case .hourglass: return [43, 50, 55, 59]
        case .voiceType: return [45, 57, 61, 64]
        case .year: return [45, 57, 64, 69]
        }
    }

    private static func frequency(_ note: Double) -> Double { 440 * pow(2, (note - 69) / 12) }

    /// Whole cycles make the loop seamless.
    static func pad(for shape: YearInReviewShape) async -> AVAudioPCMBuffer? {
        guard let (buffer, left, right, count) = makeBuffer(seconds: padSeconds) else { return nil }
        func whole(_ frequency: Double) -> Double { (frequency * padSeconds).rounded() / padSeconds }

        for (index, note) in notes(for: shape).enumerated() {
            let base = frequency(note), level = 0.075 / (1 + Double(index) * 0.25)
            for harmonic in 1...4 {
                guard !Task.isCancelled else { return nil }
                let gain = level / pow(Double(harmonic), 2.1), start = Double(index) * 1.7 + Double(harmonic)
                var low = Tone(whole(base * Double(harmonic) - 0.25), phase: start, rate: sampleRate)
                var high = Tone(whole(base * Double(harmonic) + 0.25), phase: start * 1.3, rate: sampleRate)
                var breath = Tone(Double(1 + index % 3) / padSeconds, phase: start, rate: sampleRate)
                for frame in 0..<count {
                    let swell = gain * (0.75 + 0.25 * breath.next())
                    left[frame] += Float(swell * low.next())
                    right[frame] += Float(swell * high.next())
                }
            }
        }
        return buffer
    }

    static func accent(for shape: YearInReviewShape) async -> AVAudioPCMBuffer? {
        guard let (buffer, left, right, count) = makeBuffer(seconds: 4.6) else { return nil }
        var low = SIMD2<Double>(), band = SIMD2<Double>()
        var random = SystemRandomNumberGenerator()
        let airFrames = Int(2.8 * sampleRate)
        let airGain = shape == .seed ? 0.015 : 0.045
        for frame in 0..<airFrames {
            let progress = Double(frame) / Double(airFrames)
            let cutoff = 220 + 1_700 * pow(sin(.pi * progress), 2)
            let tune = 2 * sin(.pi * cutoff / sampleRate)
            let noise = SIMD2(Double.random(in: -1...1, using: &random), Double.random(in: -1...1, using: &random))
            low += tune * band
            band += tune * (noise - low - 0.9 * band)
            let gain = airGain * pow(sin(.pi * progress), 2)
            left[frame] += Float(band.x * gain)
            right[frame] += Float(band.y * gain)
        }

        guard !Task.isCancelled, let top = notes(for: shape).last else { return nil }
        for (index, interval) in [12.0, 19, 24].enumerated() {
            let start = Int((1.5 + Double(index) * 0.17) * sampleRate), tone = frequency(top + interval)
            var bell = Tone(tone, phase: 0, rate: sampleRate), shimmer = Tone(tone * 2.76, phase: 0, rate: sampleRate)
            let pan = 0.35 + 0.15 * Double(index)
            for frame in start..<count {
                let seconds = Double(frame - start) / sampleRate
                let envelope = min(seconds / 0.012, 1) * exp(-seconds * 2.1) * min(Double(count - frame) / 4_000, 1)
                let value = envelope * 0.03 * (bell.next() + 0.25 * exp(-seconds * 6) * shimmer.next())
                left[frame] += Float(value * (1 - pan))
                right[frame] += Float(value * pan)
            }
        }
        return buffer
    }

    private static func makeBuffer(
        seconds: Double
    ) -> (AVAudioPCMBuffer, UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int)? {
        let count = Int(seconds * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
            let channels = buffer.floatChannelData
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        for channel in 0..<2 { channels[channel].initialize(repeating: 0, count: count) }
        return (buffer, channels[0], channels[1], count)
    }
}

/// A sine oscillator that avoids calling `sin` per sample.
private struct Tone {
    private var x: Double, y: Double
    private let turnX: Double, turnY: Double

    init(_ frequency: Double, phase: Double, rate: Double) {
        let step = 2 * Double.pi * frequency / rate
        (x, y, turnX, turnY) = (cos(phase), sin(phase), cos(step), sin(step))
    }

    mutating func next() -> Double {
        let value = y
        (x, y) = (x * turnX - y * turnY, x * turnY + y * turnX)
        return value
    }
}
