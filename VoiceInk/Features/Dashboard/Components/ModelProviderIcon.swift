import AppKit
import Foundation
import SwiftUI

/// The provider behind a model: its brand logo, the VoiceInk icon for VoiceInk Refine, or the
/// first letter of the name for custom and unknown providers.
struct ModelProviderIcon: View {
    let modelName: String
    let kind: ModelInsightKind
    var size: CGFloat = 24

    var body: some View {
        let identity = ModelProviderIdentity.resolve(modelName: modelName, kind: kind)

        Group {
            switch identity.mark {
            case .brand(let descriptor, let fallbackSystemImage):
                ProviderBrandIcon(
                    descriptor: descriptor,
                    fallbackSystemImage: fallbackSystemImage,
                    isSelected: false,
                    size: size,
                    iconSize: max(12, size * 0.54)
                )
            case .appIcon:
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            case .initial(let letter):
                RoundedRectangle(cornerRadius: max(7, size * 0.25))
                    .fill(AppTheme.Dashboard.groove)
                    .overlay(
                        Text(verbatim: letter)
                            .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.Dashboard.accentText)
                    )
                    .frame(width: size, height: size)
            }
        }
        .help(identity.providerName)
    }
}

private struct ModelProviderIdentity {
    enum Mark {
        case brand(ProviderDescriptor, fallbackSystemImage: String)
        case appIcon
        case initial(String)
    }

    let providerName: String
    let mark: Mark

    static func resolve(modelName: String, kind: ModelInsightKind) -> ModelProviderIdentity {
        let name = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .transcription:
            return resolveTranscription(name)
        case .enhancement:
            return resolveEnhancement(name)
        }
    }

    private static func resolveTranscription(_ modelName: String) -> ModelProviderIdentity {
        if let model = TranscriptionModelRegistry.models.first(where: {
            namesMatch($0.displayName, modelName) || namesMatch($0.name, modelName)
        }) {
            if let transcribeCppModel = model as? TranscribeCppModel {
                return brand(transcribeCppModel.publisher, fallbackSystemImage: "waveform.badge.magnifyingglass")
            }
            return identity(for: model.provider, modelName: modelName)
        }

        let lowercased = modelName.lowercased()
        if lowercased.contains("parakeet") || lowercased.contains("nemotron") {
            return identity(for: .fluidAudio, modelName: modelName)
        }
        if lowercased.contains("cohere") {
            return brand("Cohere", fallbackSystemImage: "waveform.badge.magnifyingglass")
        }
        if lowercased.contains("apple") {
            return identity(for: .nativeApple, modelName: modelName)
        }
        if lowercased.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains("whisper") {
            return identity(for: .whisper, modelName: modelName)
        }
        return initial(of: modelName, providerName: String(localized: "Transcription Model"))
    }

    /// Custom providers first, then the provider a mode or the AI settings use for this model,
    /// then the built-in model lists and name patterns.
    private static func resolveEnhancement(_ modelName: String) -> ModelProviderIdentity {
        if let custom = CustomAIProviderManager.shared.provider(forModel: modelName) {
            return initial(of: custom.name, providerName: custom.name)
        }
        if let provider = configuredProvider(for: modelName) {
            return identity(for: provider, modelName: modelName)
        }

        let matching = AIProvider.allCases.filter { provider in
            namesMatch(provider.defaultModel, modelName) || provider.availableModels.contains { namesMatch($0, modelName) }
        }
        if matching.count == 1, let provider = matching.first {
            return identity(for: provider, modelName: modelName)
        }
        if matching.isEmpty, isSavedOpenRouterModel(modelName) {
            return identity(for: AIProvider.openRouter, modelName: modelName)
        }
        if matching.isEmpty, let provider = inferredProvider(from: modelName) {
            return identity(for: provider, modelName: modelName)
        }
        return initial(of: modelName, providerName: String(localized: "Enhancement Model"))
    }

    private static func configuredProvider(for modelName: String) -> AIProvider? {
        let mode = ModeManager.shared.configurations.first {
            $0.selectedAIModel.map { namesMatch($0, modelName) } ?? false
        }
        if let rawValue = mode?.selectedAIProvider, let provider = AIProvider(rawValue: rawValue) {
            return provider
        }
        return AIProvider.allCases.first { provider in
            UserDefaults.standard.string(forKey: "\(provider.rawValue)SelectedModel").map { namesMatch($0, modelName) } ?? false
        }
    }

    private static func identity(for provider: ModelProvider, modelName: String) -> ModelProviderIdentity {
        switch provider {
        case .whisper:
            return brand("Whisper", fallbackSystemImage: "captions.bubble.fill")
        case .fluidAudio:
            return brand("Parakeet", fallbackSystemImage: "waveform")
        case .transcribeCpp:
            return brand(
                "On-Device",
                displayName: String(localized: "On-Device", comment: "Tooltip naming the provider of a model that runs locally on this Mac."),
                fallbackSystemImage: "waveform.badge.magnifyingglass"
            )
        case .nativeApple:
            return brand("Native Apple", displayName: "Apple Speech", fallbackSystemImage: "apple.logo")
        case .custom:
            return initial(of: modelName, providerName: String(localized: "Custom"))
        default:
            let cloudProvider = CloudProviderRegistry.provider(for: provider)
            let key = cloudProvider?.providerKey ?? provider.rawValue
            return ModelProviderIdentity(
                providerName: key,
                mark: .brand(
                    ProviderDescriptor(
                        displayName: key,
                        providerKey: key,
                        aiProvider: AIProvider(rawValue: provider.rawValue),
                        cloudProvider: cloudProvider
                    ),
                    fallbackSystemImage: "cloud.fill"
                )
            )
        }
    }

    private static func identity(for provider: AIProvider, modelName: String) -> ModelProviderIdentity {
        switch provider {
        case .voiceInkRefine:
            return ModelProviderIdentity(providerName: provider.rawValue, mark: .appIcon)
        case .custom:
            return initial(of: modelName, providerName: provider.rawValue)
        default:
            let cloudProvider = CloudProviderRegistry.allProviders.first {
                $0.providerKey.caseInsensitiveCompare(provider.rawValue) == .orderedSame
            }
            let fallbackSystemImage = switch provider {
            case .ollama: "server.rack"
            case .localCLI: "terminal"
            default: "cloud.fill"
            }
            return ModelProviderIdentity(
                providerName: provider.rawValue,
                mark: .brand(
                    ProviderDescriptor(
                        displayName: provider.rawValue,
                        providerKey: provider.rawValue,
                        aiProvider: provider,
                        cloudProvider: cloudProvider
                    ),
                    fallbackSystemImage: fallbackSystemImage
                )
            )
        }
    }

    private static func brand(_ key: String, displayName: String? = nil, fallbackSystemImage: String) -> ModelProviderIdentity {
        let name = displayName ?? key
        return ModelProviderIdentity(
            providerName: name,
            mark: .brand(
                ProviderDescriptor(displayName: name, providerKey: key, aiProvider: nil, cloudProvider: nil),
                fallbackSystemImage: fallbackSystemImage
            )
        )
    }

    private static func initial(of name: String, providerName: String) -> ModelProviderIdentity {
        let letter = name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?"
        return ModelProviderIdentity(providerName: providerName, mark: .initial(letter))
    }

    private static func isSavedOpenRouterModel(_ modelName: String) -> Bool {
        let models = UserDefaults.standard.array(forKey: "openRouterModels") as? [String] ?? []
        return models.contains { namesMatch($0, modelName) }
    }

    private static func inferredProvider(from modelName: String) -> AIProvider? {
        let prefixes: [(String, AIProvider)] = [
            ("gemini-", .gemini), ("claude-", .anthropic), ("mistral-", .mistral), ("zai-", .cerebras), ("gpt-", .openAI),
        ]
        let lowercased = modelName.lowercased()
        return prefixes.first { lowercased.hasPrefix($0.0) }?.1
    }

    private static func namesMatch(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(rhs) == .orderedSame
    }
}

/// Whether a transcription model runs on this Mac. Matches `ModelProviderIcon`'s lookup.
enum ModelLocality {
    private static let onDeviceProviders: Set<ModelProvider> = [.whisper, .fluidAudio, .transcribeCpp, .nativeApple]

    static func isOnDevice(transcriptionModelName modelName: String) -> Bool {
        let trimmedName = modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        if let model = TranscriptionModelRegistry.models.first(where: { model in
            matches(model.displayName, trimmedName) || matches(model.name, trimmedName)
        }) {
            if model is TranscribeCppModel {
                return true
            }
            return onDeviceProviders.contains(model.provider)
        }

        let lowercaseName = trimmedName.lowercased()
        if lowercaseName.contains("parakeet") || lowercaseName.contains("nemotron")
            || lowercaseName.contains("cohere") || lowercaseName.contains("apple")
        {
            return true
        }

        let identifierTokens = lowercaseName.split { !$0.isLetter && !$0.isNumber }
        return identifierTokens.contains("whisper")
    }

    private static func matches(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(rhs) == .orderedSame
    }
}
