import SwiftUI

struct CodexSettingsView: View {
    @EnvironmentObject private var service: AIService
    @AppStorage("CodexReasoningEffort") private var effort: String?
    @AppStorage("CodexFast") private var fast = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Uses your Codex CLI login. Dictations and enabled context go to OpenAI. Choose Codex in a mode to use it.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(service.codexModels.isEmpty ? "Check Connection" : "Refresh Models") {
                    Task { await service.refreshCodex() }
                }
                .disabled(service.checkingCodex)
                if service.checkingCodex { ProgressView().controlSize(.small) }
                if let error = service.codexError { Text(error).foregroundStyle(.secondary) }
            }
            if !service.codexModels.isEmpty {
                let name = service.selectedModel(for: .codex)
                Picker("Default Model", selection: Binding(get: { name }, set: { service.selectModel($0, for: .codex) })) {
                    ForEach(service.codexModels, id: \.name) { Text($0.name).tag($0.name) }
                    if !service.availableModels(for: .codex).contains(name) { Text("Unavailable — \(name)").tag(name) }
                }
                if let model = service.codexModels.first(where: { $0.name == name }) {
                    Picker("Reasoning", selection: $effort) {
                        Text("Automatic (\(model.defaultEffort))").tag(nil as String?)
                        ForEach(model.efforts, id: \.self) { Text($0).tag(Optional($0)) }
                        if let effort, !model.efforts.contains(effort) { Text("Unavailable — \(effort)").tag(Optional(effort)) }
                    }
                    Toggle("Fast (priority, higher usage)", isOn: $fast).disabled(!model.fast && !fast)
                    Text("Reasoning and Fast apply to all Codex modes. Choose options supported by each model.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
