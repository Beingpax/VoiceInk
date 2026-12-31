import Foundation

#if canImport(tinyasr)
    import tinyasr
#else
    #error("Unable to import tinyasr module. Run `make tinyasr` to build tinyasr.xcframework.")
#endif

// Meet tinyasr's constraint: one thread per object at a time. TinyASRTranscriptionService runs every
// recognizer and identifier below on a single queue, so these types are never used from two threads at once.

/// One recognized word. `joinsPrevious` is set for scripts written without spaces, such as Chinese and Khmer.
struct TinyASRWord: Equatable, Sendable {
    let text: String
    let start: TimeInterval
    let end: TimeInterval
    let joinsPrevious: Bool
}

extension Array where Element == TinyASRWord {
    var joinedText: String {
        reduce(into: "") { text, word in
            if !text.isEmpty, !word.joinsPrevious { text.append(" ") }
            text.append(word.text)
        }
    }
}

enum TinyASRError: LocalizedError {
    case modelNotInstalled(String)
    case modelLoadFailed(String)
    case languageUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .modelNotInstalled(let modelName):
            return String(localized: "\(modelName) needs to be downloaded from the model library first.")
        case .modelLoadFailed(let reason):
            return String(localized: "TinyASR could not read its model files. \(reason)")
        case .languageUnavailable(let reason):
            return String(localized: "TinyASR could not start recognition. \(reason)")
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .modelNotInstalled, .modelLoadFailed:
            return String(localized: "Delete the model in the model library and download it again.")
        case .languageUnavailable:
            return nil
        }
    }
}

/// Where tinyasr's parallel steps run. The steps wait for their slowest task, so the performance cores alone
/// are faster than every core; upstream measured 4 threads as the point of diminishing returns on Apple Silicon.
enum TinyASRThreading {
    static var recommendedThreadCount: Int {
        func coreCount(_ name: String) -> Int? {
            var value: Int32 = 0
            var size = MemoryLayout<Int32>.size
            guard sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 else { return nil }
            return Int(value)
        }
        // Intel Macs have no performance level; every core is the same there.
        return coreCount("hw.perflevel0.physicalcpu") ?? coreCount("hw.physicalcpu") ?? 1
    }
}

/// Maps VoiceInk's language codes onto the codes a model file names.
enum TinyASRLanguageResolution {
    /// VoiceInk codes for Norwegian that the model files spell as variants of "no".
    private static let aliases = ["nn": "no-Nynorsk", "nb": "no-Bokmål"]

    /// The model's code for a VoiceInk language, or nil when the model lacks the language. A plain code whose
    /// language has variants ("uz", "no") resolves to the model's first variant, as tinyasr itself does.
    static func modelCode(for requested: String, in modelCodes: [String]) -> String? {
        let requestedBase = normalized(requested).split(separator: "-").first.map(String.init) ?? ""
        let target = normalized(aliases[requestedBase] ?? requested)
        let targetParts = target.split(separator: "-").map(String.init)
        let targetBase = base(of: target)

        if let exact = modelCodes.first(where: { normalized($0) == target }) {
            return exact
        }

        // A script subtag picks the variant written in that script; so does a Chinese region, which implies one.
        var script = targetParts.dropFirst().first { $0.count == 4 }
        if script == nil, requestedBase == "zh", let region = targetParts.last, region.count == 2 {
            script = ["tw", "hk", "mo"].contains(region) ? "hant" : "hans"
        }
        if let script {
            if let variant = modelCodes.first(where: {
                normalized($0).split(separator: "-").dropFirst().contains(Substring(script)) && base(of: $0) == targetBase
            }) {
                return variant
            }
        }

        return modelCodes.first { base(of: $0) == targetBase }
    }

    private static func normalized(_ code: String) -> String {
        code.replacingOccurrences(of: "_", with: "-").lowercased()
    }

    private static func base(of code: String) -> String {
        String(normalized(code).split(separator: "-").first ?? "")
    }
}

/// A loaded tinyasr model, with its languages. Run on one thread at a time.
final class TinyASRRecognizer: @unchecked Sendable {
    private static let errorCapacity = 512
    /// Audio is fed to the recognizer 30 seconds at a time; it never holds more than a few seconds of it.
    private static let pushSampleCount = 16_000 * 30

    private let models: OpaquePointer
    /// The model's language codes, as its file names them ("en", "no-Bokmål", "zh-Hant", ...).
    let languages: [String]

    private init(models: OpaquePointer, languages: [String]) {
        self.models = models
        self.languages = languages
    }

    static func load(modelURL: URL, voiceActivityDetectionURL: URL) throws -> TinyASRRecognizer {
        var error = [CChar](repeating: 0, count: errorCapacity)
        let models: OpaquePointer? = error.withUnsafeMutableBufferPointer { buffer in
            tinyasr_load_file(modelURL.path, voiceActivityDetectionURL.path, buffer.baseAddress, buffer.count)
        }
        guard let models else { throw TinyASRError.modelLoadFailed(message(error)) }

        tinyasr_set_threads(models, UInt32(TinyASRThreading.recommendedThreadCount))
        let languages = (0..<Int(tinyasr_lang_count(models))).map { String(cString: tinyasr_lang(models, UInt32($0))) }
        return TinyASRRecognizer(models: models, languages: languages)
    }

    deinit {
        tinyasr_free(models)
    }

    /// Transcribes a finished recording with the full-context pass. `language` is one of `languages`, or a plain
    /// language the model has variants of. `context` is text whose words recognition should favor, such as a vocabulary.
    func transcribe(
        samples: [Float],
        language: String,
        context: String? = nil,
        isCancelled: () -> Bool = { false }
    ) throws -> [TinyASRWord] {
        var error = [CChar](repeating: 0, count: Self.errorCapacity)
        let file: OpaquePointer? = error.withUnsafeMutableBufferPointer { buffer in
            tinyasr_file_new(models, language, 0, buffer.baseAddress, buffer.count)
        }
        guard let file else { throw TinyASRError.languageUnavailable(Self.message(error)) }
        defer { tinyasr_file_free(file) }

        if let context, !context.isEmpty {
            tinyasr_file_set_context(file, nil, context, nil, 0)
        }

        var words: [TinyASRWord] = []
        var start = 0
        while start < samples.count {
            if isCancelled() { throw CancellationError() }
            let end = min(start + Self.pushSampleCount, samples.count)
            samples[start..<end].withUnsafeBufferPointer { tinyasr_file_push(file, $0.baseAddress, $0.count) }
            words += Self.drain(file)
            start = end
        }
        tinyasr_file_finish(file)
        words += Self.drain(file)
        return words
    }

    /// The pieces the recognizer has decoded so far. Each piece is a JSON array of words with times.
    private static func drain(_ file: OpaquePointer) -> [TinyASRWord] {
        struct EncodedWord: Decodable {
            let text: String
            let start: Double
            let end: Double
            let join: Bool?
        }
        let decoder = JSONDecoder()
        var words: [TinyASRWord] = []
        while let json = tinyasr_file_next(file) {
            guard let data = String(cString: json).data(using: .utf8),
                let piece = try? decoder.decode([EncodedWord].self, from: data)
            else { continue }
            words += piece.map { TinyASRWord(text: $0.text, start: $0.start, end: $0.end, joinsPrevious: $0.join == true) }
        }
        return words
    }

    private static func message(_ error: [CChar]) -> String {
        cString(from: error)
    }
}

/// The spoken language identifier (tinylid) that picks the language for the "auto" setting. Run on one thread
/// at a time, like the recognizer.
final class TinyASRLanguageIdentifier: @unchecked Sendable {
    private let model: OpaquePointer

    private init(model: OpaquePointer) {
        self.model = model
    }

    static func load(modelURL: URL, voiceActivityDetectionURL: URL) throws -> TinyASRLanguageIdentifier {
        let modelData = try Data(contentsOf: modelURL)
        let vadData = try Data(contentsOf: voiceActivityDetectionURL)
        let model: OpaquePointer? = modelData.withUnsafeBytes { raw in
            tinylid_load(raw.bindMemory(to: UInt8.self).baseAddress, raw.count)
        }
        guard let model else { throw TinyASRError.modelLoadFailed("tinylid could not read \(modelURL.lastPathComponent).") }
        let vadStatus = vadData.withUnsafeBytes { raw in
            tinylid_set_vad(model, raw.bindMemory(to: UInt8.self).baseAddress, raw.count)
        }
        guard vadStatus == 0 else {
            tinylid_free(model)
            throw TinyASRError.modelLoadFailed("tinylid could not read \(voiceActivityDetectionURL.lastPathComponent).")
        }
        tinylid_set_threads(model, UInt32(TinyASRThreading.recommendedThreadCount))
        return TinyASRLanguageIdentifier(model: model)
    }

    deinit {
        tinylid_free(model)
    }

    /// Which of `candidates` (codes as the model files name them) is spoken in the audio, or nil without speech.
    func detectLanguage(in samples: [Float], candidates: [String]) -> (code: String, probability: Float)? {
        guard !samples.isEmpty, !candidates.isEmpty else { return nil }
        var code = [CChar](repeating: 0, count: 64)
        var probability: Float = 0
        let result = samples.withUnsafeBufferPointer { audio in
            code.withUnsafeMutableBufferPointer { output in
                candidates.joined(separator: ",").withCString { list in
                    tinylid_detect(model, audio.baseAddress, audio.count, list, output.baseAddress, output.count, &probability)
                }
            }
        }
        guard result == 1 else { return nil }
        return (cString(from: code), probability)
    }
}

/// The text in a buffer the library filled, or "" when it left it empty.
private func cString(from buffer: [CChar]) -> String {
    buffer.withUnsafeBufferPointer { buffer in
        guard let pointer = buffer.baseAddress else { return "" }
        return String(cString: pointer)
    }
}
