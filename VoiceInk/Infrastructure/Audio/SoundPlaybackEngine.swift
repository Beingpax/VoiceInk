@preconcurrency import AVFoundation
import Foundation
import os

final class SoundPlaybackEngine: @unchecked Sendable {
    private enum Sound {
        case start
        case stop
        case esc
    }

    private static let builtInVolume: Float = 0.3
    private static let customVolume: Float = 1.0
    private static let escVolume: Float = 0.2

    private let queue = DispatchQueue(label: "com.prakashjoshipax.voiceink.soundPlayback", qos: .userInitiated)
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "SoundPlaybackEngine")

    private var startSound: AVAudioPlayer?
    private var stopSound: AVAudioPlayer?
    private var escSound: AVAudioPlayer?
    private var customStartSound: AVAudioPlayer?
    private var customStopSound: AVAudioPlayer?

    func setup(
        defaultStartURL: URL?,
        defaultStopURL: URL?,
        defaultEscURL: URL?,
        customStartURL: URL?,
        customStopURL: URL?
    ) {
        queue.async { [weak self] in
            guard let self else { return }

            self.startSound = self.makePlayer(from: defaultStartURL, volume: Self.builtInVolume)
            self.stopSound = self.makePlayer(from: defaultStopURL, volume: Self.builtInVolume)
            self.escSound = self.makePlayer(from: defaultEscURL, volume: Self.escVolume)
            self.reloadCustomSoundsOnQueue(startURL: customStartURL, stopURL: customStopURL)
        }
    }

    func reloadCustomSounds(startURL: URL?, stopURL: URL?) {
        queue.async { [weak self] in
            self?.reloadCustomSoundsOnQueue(startURL: startURL, stopURL: stopURL)
        }
    }

    func playStartSound(level: Double) {
        play(.start, level: level)
    }

    func playStopSound(level: Double) {
        play(.stop, level: level)
    }

    func playEscSound(level: Double) {
        play(.esc, level: level)
    }

    private func reloadCustomSoundsOnQueue(startURL: URL?, stopURL: URL?) {
        if customStartSound?.isPlaying == true {
            customStartSound?.stop()
        }
        if customStopSound?.isPlaying == true {
            customStopSound?.stop()
        }

        customStartSound = makePlayer(from: startURL, volume: Self.customVolume)
        customStopSound = makePlayer(from: stopURL, volume: Self.customVolume)
    }

    private func play(_ sound: Sound, level: Double) {
        queue.async { [weak self] in
            guard let self else { return }

            let player: AVAudioPlayer?
            let baseVolume: Float
            switch sound {
            case .start:
                player = self.customStartSound ?? self.startSound
                baseVolume = self.customStartSound != nil ? Self.customVolume : Self.builtInVolume
            case .stop:
                player = self.customStopSound ?? self.stopSound
                baseVolume = self.customStopSound != nil ? Self.customVolume : Self.builtInVolume
            case .esc:
                player = self.escSound
                baseVolume = Self.escVolume
            }

            guard let player else { return }
            // Squared so equal slider steps sound evenly spaced.
            player.volume = baseVolume * Float(level * level)
            player.play()
        }
    }

    private func makePlayer(from url: URL?, volume: Float) -> AVAudioPlayer? {
        guard let url else { return nil }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = volume
            player.prepareToPlay()
            return player
        } catch {
            logger.error("Failed to load sound: \(error, privacy: .public)")
            return nil
        }
    }
}
