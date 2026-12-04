import Foundation

/// Brings saved prompts and modes up to the variables format: built-ins are self-contained,
/// prompts refer to data with placeholders, and context lives in the prompt instead of the mode.
extension AIEnhancementService {
    private static let promptFormatKey = "promptFormatVersion"
    // 1: variables and self-contained built-ins.
    private static let currentPromptFormat = 1

    /// Runs once per install; `force` reruns the text updates, e.g. after importing an older backup.
    func migratePromptsIfNeeded(force: Bool = false) {
        let defaults = UserDefaults.standard
        let needsFormatUpdate = force || defaults.integer(forKey: Self.promptFormatKey) < Self.currentPromptFormat
        let modeManager = ModeManager.shared

        var prompts = customPrompts
        var configurations = modeManager.configurations
        var didChangePrompts = false
        var didChangeModes = false

        // Built-ins still on the text shipped before variables take the current version.
        if needsFormatUpdate {
            for template in PromptTemplates.all {
                guard let index = prompts.firstIndex(where: { $0.id == template.id }),
                    LegacyBuiltInPrompts.isShippedText(prompts[index].promptText, for: template.id)
                else { continue }

                prompts[index] = CustomPrompt(
                    id: template.id,
                    title: prompts[index].title,
                    promptText: template.promptText
                )
                didChangePrompts = true
            }
        }

        // Built-ins on their current text, just updated or already current (e.g. when importing an old
        // backup), keep their own variables; modes using them follow the built-in.
        let currentBuiltInIds = Set(
            PromptTemplates.all.compactMap { template in
                prompts.first { $0.id == template.id && $0.promptText == template.promptText }?.id
            })

        // Old tag names become placeholders first, so the context step sees what each prompt already uses.
        if needsFormatUpdate {
            for index in prompts.indices where !currentBuiltInIds.contains(prompts[index].id) {
                let text = Self.replacingLegacyTags(in: prompts[index].promptText)
                guard text != prompts[index].promptText else { continue }
                prompts[index] = prompts[index].withPromptText(text)
                didChangePrompts = true
            }
        }

        // Context switches saved on AI modes become placeholders in their prompt; modes with AI off never
        // used them. The first mode decides; a later mode wanting different context gets its own copy.
        var contextByPrompt: [UUID: Set<PromptVariable>] = [:]
        var originalTextByPrompt: [UUID: String] = [:]
        var copyIds: [String: UUID] = [:]

        for modeIndex in configurations.indices {
            guard let legacyContext = configurations[modeIndex].legacyContext else { continue }
            configurations[modeIndex].legacyContext = nil
            didChangeModes = true

            guard configurations[modeIndex].isAIEnhancementEnabled,
                configurations[modeIndex].selectedAIProvider != AIProvider.voiceInkRefine.rawValue,
                let promptId = configurations[modeIndex].selectedPrompt.flatMap(UUID.init(uuidString:)),
                !currentBuiltInIds.contains(promptId),
                let promptIndex = prompts.firstIndex(where: { $0.id == promptId })
            else { continue }

            let prompt = prompts[promptIndex]

            guard let assignedContext = contextByPrompt[promptId] else {
                originalTextByPrompt[promptId] = prompt.promptText
                contextByPrompt[promptId] = legacyContext
                let missing = legacyContext.subtracting(prompt.variables)
                if !missing.isEmpty {
                    prompts[promptIndex] = prompt.withPromptText(Self.appending(missing, to: prompt.promptText))
                    didChangePrompts = true
                }
                continue
            }

            guard assignedContext != legacyContext else { continue }

            let copyKey = promptId.uuidString + "|" + legacyContext.map(\.rawValue).sorted().joined(separator: ",")
            if let copyId = copyIds[copyKey] {
                configurations[modeIndex].selectedPrompt = copyId.uuidString
                continue
            }

            let originalText = originalTextByPrompt[promptId] ?? prompt.promptText
            var copy = CustomPrompt(
                title: Self.copyTitle(for: prompt.title, context: legacyContext),
                promptText: Self.appending(
                    legacyContext.subtracting(PromptVariable.variables(in: originalText)), to: originalText)
            )
            copy.usesLegacyTemplate = prompt.usesLegacyTemplate
            prompts.append(copy)
            copyIds[copyKey] = copy.id
            configurations[modeIndex].selectedPrompt = copy.id.uuidString
            didChangePrompts = true
        }

        // Prompts written for the removed shared template get its essential rules once.
        if needsFormatUpdate {
            for index in prompts.indices
            where prompts[index].usesLegacyTemplate && !currentBuiltInIds.contains(prompts[index].id) {
                let prompt = prompts[index]
                prompts[index] = CustomPrompt(
                    id: prompt.id,
                    title: prompt.title,
                    promptText: PromptTemplates.userPromptPreamble + "\n" + prompt.promptText
                )
                didChangePrompts = true
            }
        }

        if didChangePrompts {
            customPrompts = prompts
        }
        if didChangeModes {
            modeManager.replaceConfigurations(configurations)
        }
        if needsFormatUpdate {
            defaults.set(Self.currentPromptFormat, forKey: Self.promptFormatKey)
        }
    }

    private static func appending(_ variables: Set<PromptVariable>, to text: String) -> String {
        guard !variables.isEmpty else { return text }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let block = PromptVariable.placeholderBlock(for: variables)
        return trimmed.isEmpty ? block : trimmed + "\n\n" + block
    }

    private static func copyTitle(for title: String, context: Set<PromptVariable>) -> String {
        let names = PromptVariable.contextCases.filter(context.contains).map(\.title)
        let suffix = names.isEmpty ? String(localized: "No Context") : names.joined(separator: ", ")
        return "\(title) (\(suffix))"
    }

    /// The old system message named context by these tags; the variables now cover them,
    /// and the vocabulary box is now lowercase.
    private static func replacingLegacyTags(in text: String) -> String {
        text.replacingOccurrences(of: "<CURRENTLY_SELECTED_TEXT>", with: PromptVariable.selectedText.placeholder)
            .replacingOccurrences(of: "<CLIPBOARD_CONTEXT>", with: PromptVariable.clipboard.placeholder)
            .replacingOccurrences(of: "<CURRENT_WINDOW_CONTEXT>", with: PromptVariable.screen.placeholder)
            .replacingOccurrences(of: "<CUSTOM_VOCABULARY>", with: "<custom_vocabulary>")
            .replacingOccurrences(of: "</CUSTOM_VOCABULARY>", with: "</custom_vocabulary>")
    }
}

extension CustomPrompt {
    func withPromptText(_ text: String) -> CustomPrompt {
        var prompt = CustomPrompt(id: id, title: title, promptText: text)
        prompt.usesLegacyTemplate = usesLegacyTemplate
        return prompt
    }
}
