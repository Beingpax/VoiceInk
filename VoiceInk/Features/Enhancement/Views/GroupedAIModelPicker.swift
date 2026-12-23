import SwiftUI

/// One menu of every connected provider's models. "Other Model…" takes an unlisted model ID.
struct GroupedAIModelPicker: View {
    let connectedProviders: [AIProvider]
    let models: (AIProvider) -> [String]
    let savedCustomModelID: (AIProvider) -> String
    /// The saved choice, which may belong to a provider that is no longer connected.
    let provider: AIProvider?
    let model: String
    let onSelect: (AIProvider, String) -> Void
    /// Adds a first option for using no AI model.
    var noModelTitle: String?
    var onSelectNoModel: () -> Void = {}

    @State private var isEnteringModelID = false
    @State private var typedProvider: AIProvider?
    @State private var typedModelID = ""
    /// The ID last filled in for the user, so switching provider never replaces one they typed.
    @State private var prefilledModelID = ""
    @State private var prefilledModelIDs: [AIProvider: String] = [:]

    private enum Option: Hashable {
        case noModel
        case model(AIProvider, String)
        case other
    }

    private static let providerOrder: [AIProvider] = [
        .voiceInkRefine, .ollama, .localCLI,
        .cerebras, .groq, .gemini, .anthropic, .openAI, .mistral,
        .custom,
    ]

    private var customIDProviders: [AIProvider] {
        Self.providerOrder.filter { $0.supportsCustomModelID && connectedProviders.contains($0) }
    }

    private var isShowingModelIDFields: Bool {
        // An empty model means an ID was never typed.
        guard isEnteringModelID || model.isEmpty, let provider else { return false }
        return customIDProviders.contains(provider)
    }

    private var trimmedModelID: String {
        typedModelID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isUnavailable: Bool {
        provider.map { !connectedProviders.contains($0) } ?? false
    }

    private var options: [Option] {
        var options = Self.providerOrder.flatMap { modelOptions(for: $0) }
        if !customIDProviders.isEmpty {
            options.append(.other)
        }
        options += modelOptions(for: .openRouter)

        if isUnavailable, let provider {
            options.insert(.model(provider, model), at: 0)
        }
        if noModelTitle != nil {
            options.insert(.noModel, at: 0)
        }
        return options
    }

    private func modelOptions(for provider: AIProvider) -> [Option] {
        guard connectedProviders.contains(provider) else { return [] }
        if provider == .localCLI { return [.model(provider, "")] }

        var names = models(provider)
        // Keep a typed or no longer listed model visible under its provider.
        if provider == self.provider, !isShowingModelIDFields, !model.isEmpty, !names.contains(model) {
            names.append(model)
        }
        return names.map { .model(provider, $0) }
    }

    private var selection: Binding<Option> {
        Binding(
            get: {
                if isShowingModelIDFields { return .other }
                guard let provider else { return noModelTitle == nil ? .other : .noModel }
                return .model(provider, model)
            },
            set: { option in
                switch option {
                case .noModel:
                    rememberTypedModel()
                    isEnteringModelID = false
                    onSelectNoModel()
                case .model(let provider, let model):
                    rememberTypedModel()
                    isEnteringModelID = false
                    onSelect(provider, model)
                case .other:
                    startEnteringModelID()
                }
            }
        )
    }

    var body: some View {
        SettingsPicker(
            "AI Model",
            selection: selection,
            options: options,
            title: title(for:),
            section: section(for:)
        )

        if isShowingModelIDFields, let provider {
            SettingsPicker(
                "AI Provider",
                selection: Binding(get: { provider }, set: { switchCustomProvider(from: provider, to: $0) }),
                options: customIDProviders,
                title: { $0.rawValue }
            )

            TextField(
                "Model ID",
                text: Binding(
                    get: { typedModelID },
                    set: { newValue in
                        typedModelID = newValue
                        isEnteringModelID = true
                        onSelect(provider, trimmedModelID)
                    }
                )
            )
            .appTextField()
        }
    }

    private func title(for option: Option) -> String {
        switch option {
        case .noModel:
            return noModelTitle ?? ""
        case .other:
            return String(localized: "Other Model…")
        case .model(let provider, let model):
            let name = model.isEmpty ? provider.rawValue : model
            return connectedProviders.contains(provider) ? name : String(localized: "\(name) (unavailable)")
        }
    }

    private func section(for option: Option) -> String? {
        guard case .model(let provider, _) = option, connectedProviders.contains(provider) else { return nil }
        switch provider {
        case .voiceInkRefine, .ollama, .localCLI: return String(localized: "Local")
        case .custom: return String(localized: "Custom")
        default: return provider.rawValue
        }
    }

    private func rememberTypedModel() {
        guard let provider, customIDProviders.contains(provider), !model.isEmpty,
            !models(provider).contains(model)
        else { return }
        typedProvider = provider
        typedModelID = model
    }

    private func startEnteringModelID() {
        guard !isShowingModelIDFields else { return }
        rememberTypedModel()

        let target: AIProvider
        if let typedProvider, !typedModelID.isEmpty, customIDProviders.contains(typedProvider) {
            target = typedProvider
        } else {
            guard let fallback = customIDProviders.first(where: { $0 == provider }) ?? customIDProviders.first
            else { return }
            target = fallback
            typedModelID = savedCustomModelID(fallback)
        }

        prefilledModelID = typedModelID
        isEnteringModelID = true
        onSelect(target, trimmedModelID)
    }

    private func switchCustomProvider(from oldProvider: AIProvider, to newProvider: AIProvider) {
        if trimmedModelID.isEmpty || typedModelID == prefilledModelID {
            prefilledModelIDs[oldProvider] = trimmedModelID
            typedModelID = prefilledModelIDs[newProvider] ?? savedCustomModelID(newProvider)
            prefilledModelID = typedModelID
        }
        isEnteringModelID = true
        onSelect(newProvider, trimmedModelID)
    }
}
