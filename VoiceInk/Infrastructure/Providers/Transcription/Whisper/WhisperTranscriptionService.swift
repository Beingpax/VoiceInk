import AVFoundation
import Foundation
import os

class WhisperTranscriptionService: TranscriptionService {

    private var whisperContext: WhisperContext?
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "WhisperTranscriptionService")
    private let modelsDirectory: URL
    private weak var modelProvider: (any WhisperModelProvider)?

    init(modelsDirectory: URL, modelProvider: (any WhisperModelProvider)? = nil) {
        self.modelsDirectory = modelsDirectory
        self.modelProvider = modelProvider
    }

    func transcribe(audioURL: URL, model: any TranscriptionModel, context: TranscriptionRequestContext) async throws
        -> String
    {
        guard model.provider == .whisper else {
            throw VoiceInkEngineError.modelLoadFailed
        }

        logger.notice("Initiating local transcription for model: \(model.displayName, privacy: .public)")

        // Check if the required model is already loaded in the model provider
        if let provider = modelProvider,
            await provider.isModelLoaded,
            let loadedContext = await provider.whisperContext,
            await provider.loadedWhisperModel?.name == model.name
        {

            logger.notice("Using already loaded model: \(model.name, privacy: .public)")
            whisperContext = loadedContext
        } else {
            // Resolve the on-disk URL using the provider's availableModels (covers imports)
            let resolvedURL: URL? = await modelProvider?.availableModels.first(where: { $0.name == model.name })?.url
            guard let modelURL = resolvedURL, FileManager.default.fileExists(atPath: modelURL.path) else {
                logger.error("❌ Model file not found for: \(model.name, privacy: .public)")
                throw VoiceInkEngineError.modelLoadFailed
            }

            logger.notice("Loading model: \(model.name, privacy: .public)")
            do {
                whisperContext = try await WhisperContext.createContext(path: modelURL.path)
            } catch {
                logger.error("❌ Failed to load model: \(model.name, privacy: .public) - \(error, privacy: .public)")
                throw VoiceInkEngineError.modelLoadFailed
            }
        }

        guard let whisperContext = whisperContext else {
            logger.error("❌ Cannot transcribe: Model could not be loaded")
            throw VoiceInkEngineError.modelLoadFailed
        }

        // Read audio data
        let data = try readAudioSamples(audioURL)

        // The actor applies settings and reads the result atomically, keeping concurrent
        // recordings/imports from overwriting each other's language, hints or output.
        let text: String
        do {
            text = try await whisperContext.transcribeCancellable(samples: data, request: context)
        } catch {
            await releaseUnsharedContext(whisperContext)
            throw error
        }
        logger.notice("Whisper transcription completed successfully.")
        await releaseUnsharedContext(whisperContext)
        return text
    }

    private func releaseUnsharedContext(_ context: WhisperContext) async {
        guard await modelProvider?.whisperContext !== context else { return }
        await context.releaseResources()
        if whisperContext === context {
            whisperContext = nil
        }
    }

    private func readAudioSamples(_ url: URL) throws -> [Float] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let headerSize = 44
        guard data.count > headerSize else { return [] }
        let sampleCount = (data.count - headerSize) / 2
        return data.withUnsafeBytes { bytes in
            [Float](unsafeUninitializedCapacity: sampleCount) { buffer, initializedCount in
                for index in 0..<sampleCount {
                    let short = Int16(
                        littleEndian: bytes.loadUnaligned(fromByteOffset: headerSize + index * 2, as: Int16.self))
                    buffer[index] = max(-1.0, min(Float(short) / 32767.0, 1.0))
                }
                initializedCount = sampleCount
            }
        }
    }
}
