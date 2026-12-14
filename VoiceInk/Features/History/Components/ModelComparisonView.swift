import SwiftUI

struct ModelComparisonView: View {
    let audio: URL
    let engine: VoiceInkEngine
    @ObservedObject var models: TranscriptionModelManager
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<String>()
    @State private var language = ""
    @State private var reference = ""
    @State private var results = [ModelTrial]()
    @State private var running: Task<Void, Never>?
    @State private var progress = ""

    private var installed: [any TranscriptionModel] {
        models.usableModels.filter { $0.provider.transcribesLocally }
    }

    private var eligible: [any TranscriptionModel] {
        installed.filter { language.isEmpty || $0.supportedLanguages[language] != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compare Local Models").font(.title2.bold())
            Text("Each model transcribes this recording once. Results stay here and do not change History.")
                .foregroundStyle(.secondary)
            Form {
                Section("Available models") {
                    Picker("Language", selection: $language) {
                        Text("Current settings").tag("")
                        ForEach(Array(Set(installed.flatMap { $0.supportedLanguages.keys })).sorted(), id: \.self) { code in
                            Text(Locale.current.localizedString(forLanguageCode: code) ?? code).tag(code)
                        }
                    }
                    ForEach(eligible, id: \.selectionKey) { model in
                        Toggle(model.displayName, isOn: Binding(
                            get: { selected.contains(model.selectionKey) },
                            set: { enabled in
                                if enabled { selected.insert(model.selectionKey) }
                                else { selected.remove(model.selectionKey) }
                            }))
                    }
                    if eligible.count < 2 { Text("Install at least two local models in Models.") }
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
        .onDisappear { running?.cancel() }
    }

    private func compare() {
        let candidates = eligible.filter { selected.contains($0.selectionKey) }
        let languages = language.isEmpty ? UserDefaults.standard.selectedTranscriptionLanguages : [language]
        let context = TranscriptionRequestContext(languages: languages).withVocabulary(
            CustomVocabularyService.shared.loadSavedVocabulary(from: engine.modelContext))
        let expected = reference
        results.removeAll()
        running = Task { @MainActor in
            defer { running = nil }
            for model in candidates {
                guard !Task.isCancelled else { return }
                progress = model.displayName
                let start = ProcessInfo.processInfo.systemUptime
                do {
                    let text = try await engine.transcribeRetainedAudio(audio, model: model, context: context)
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    let memory = ModelTrial.footprintMiB()
                    let baseline = results.first(where: { $0.failure == nil })?.text
                    let (score, differences) = await Task.detached(priority: .utility) {
                        (ModelTrial.wordErrorRate(reference: expected, result: text),
                         baseline.flatMap { ModelTrial.changes(from: $0, to: text) })
                    }.value
                    guard !Task.isCancelled else { return }
                    results.append(ModelTrial(name: model.displayName, text: text, seconds: elapsed,
                                              footprint: memory, errorRate: score, failure: nil, differences: differences))
                } catch {
                    guard !Task.isCancelled else { return }
                    results.append(ModelTrial(name: model.displayName, text: "",
                                              seconds: ProcessInfo.processInfo.systemUptime - start,
                                              footprint: nil, errorRate: nil, failure: error.localizedDescription))
                }
            }
        }
    }
}
