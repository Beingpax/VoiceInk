import SwiftUI

struct ModelComparisonView: View {
    let audio: URL
    let engine: VoiceInkEngine
    @ObservedObject var models: TranscriptionModelManager
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<String>()
    @State private var language = ""
    @State private var appleLocale: (requested: String, installed: String)?
    @State private var reference = ""
    @State private var results = [ModelTrial]()
    @State private var running: Task<Void, Never>?
    @State private var progress = ""

    private var installed: [any TranscriptionModel] {
        models.installedTranscriptionModels
    }

    private var languages: [String] {
        Array(Set(installed.flatMap { $0.supportedLanguages.keys })).sorted()
    }

    private func effectiveLanguage(_ model: any TranscriptionModel) -> String? {
        if model.provider == .nativeApple {
            return appleLocale?.requested == language ? appleLocale?.installed : nil
        }
        return ModelTrial.language(language, supported: Array(model.supportedLanguages.keys))
    }

    private var eligible: [any TranscriptionModel] {
        installed.filter { effectiveLanguage($0) != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compare Local Models").font(.title2.bold())
            Text("Each model transcribes this recording once. Results stay here and do not change History.")
                .foregroundStyle(.secondary)
            Form {
                Section("Available models") {
                    Picker("Language", selection: $language) {
                        if language.isEmpty { Text("Select a language").tag("") }
                        ForEach(languages, id: \.self) { code in
                            Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                        }
                    }
                    ForEach(eligible, id: \.selectionKey) { model in
                        Toggle(ModelTrial.displayName(model) + " (" + (effectiveLanguage(model) ?? "") + ")", isOn: Binding(
                            get: { selected.contains(model.selectionKey) },
                            set: { enabled in
                                if enabled { selected.insert(model.selectionKey) }
                                else { selected.remove(model.selectionKey) }
                            }))
                    }
                    if eligible.contains(where: ModelTrial.usesStreaming) {
                        Text("Parakeet Unified uses streaming for comparisons. Its text and metrics may differ from batch transcription.")
                            .foregroundStyle(.secondary)
                    }
                    if installed.count < 2 {
                        Text("Install at least two local models in Models.")
                    } else if eligible.count < 2 {
                        Text("Choose a language supported by at least two models.")
                    }
                }
                .disabled(running != nil)
                Section("Reference transcript (optional)") {
                    TextField("Enter the correct wording to measure word error rate", text: $reference, axis: .vertical)
                        .lineLimit(2...5)
                        .disabled(running != nil)
                }
                if !results.isEmpty {
                    Section("Results") {
                        ForEach(results) { trial in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(trial.name).font(.headline)
                                HStack {
                                    Text("\(trial.seconds, specifier: "%.2f") s")
                                    if let memory = trial.footprint { Text("\(memory) MiB") }
                                    if let rate = trial.errorRate { Text("WER \(rate.formatted(.percent.precision(.fractionLength(1))))") }
                                }.foregroundStyle(.secondary).monospacedDigit()
                                if let failure = trial.failure {
                                    Text(failure).foregroundStyle(.red)
                                } else {
                                    Text(trial.text).textSelection(.enabled)
                                    if let differences = trial.differences {
                                        Text("Changes from first result: \(differences)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    Text("Time includes loading and queueing. Memory is the whole app after each run. Word error rate ignores case and punctuation and is omitted for large comparisons.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
            HStack {
                if running != nil {
                    ProgressView().controlSize(.small)
                    Text(progress)
                    Button("Stop") { running?.cancel() }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Compare") { compare() }
                    .buttonStyle(.borderedProminent)
                    .disabled(running != nil || eligible.filter { selected.contains($0.selectionKey) }.count < 2)
            }
        }
        .padding(20)
        .frame(width: 580, height: 560)
        .onAppear {
            let preferred = UserDefaults.standard.selectedTranscriptionLanguages
            language = preferred.compactMap { ModelTrial.language($0, supported: languages) }.first
                ?? languages.first ?? ""
        }
        .task(id: language) {
            appleLocale = nil
            let requested = language
            guard let apple = installed.first(where: { $0.provider == .nativeApple }),
                let code = await ModelTrial.installedAppleLanguage(requested,
                    supported: Array(apple.supportedLanguages.keys), state: NativeAppleSpeechAssetManager.assetState),
                !Task.isCancelled else { return }
            appleLocale = (requested, code)
        }
        .onChange(of: language) { results.removeAll() }
        .onChange(of: reference) { results.removeAll() }
        .onChange(of: selected) { results.removeAll() }
        .onDisappear { running?.cancel() }
    }

    private func compare() {
        let candidates = eligible.filter { selected.contains($0.selectionKey) }
        let vocabulary = CustomVocabularyService.shared.loadSavedVocabulary(from: engine.modelContext)
        let expected = reference
        results.removeAll()
        running = engine.residency.startComparison {
            defer { running = nil }
            await ModelTrial.compare(candidates, reference: expected, transcribe: { model in
                guard let code = effectiveLanguage(model) else { throw CocoaError(.featureUnsupported) }
                if model.provider == .nativeApple,
                    await NativeAppleSpeechAssetManager.assetState(for: code) != .downloaded {
                    appleLocale = nil
                    throw NativeAppleTranscriptionService.ServiceError.assetDownloadRequired(code)
                }
                var context = TranscriptionRequestContext(languages: [code]).withVocabulary(vocabulary)
                context.isModelComparison = true
                progress = ModelTrial.displayName(model)
                return try await engine.transcribeRetainedAudio(audio, model: model, context: context)
            }, publish: { results.append($0) })
        }
    }
}
