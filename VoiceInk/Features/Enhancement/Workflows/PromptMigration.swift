import Foundation

/// Brings saved prompts up to the variables format; context is never added, each prompt chooses its own.
/// Vocabulary is the exception: every prompt used to receive it, so prompts keep it via {{vocabulary}}.
extension AIEnhancementService {
    nonisolated static let promptFormatKey = "promptFormatVersion"
    // 1: variables and self-contained built-ins. 2: vocabulary is a variable.
    static let currentPromptFormat = 2

    /// Runs once per install; `importedFormat` reruns it for prompts just imported in that format.
    func migratePromptsIfNeeded(importedFormat: Int? = nil) {
        let defaults = UserDefaults.standard
        let format = importedFormat ?? defaults.integer(forKey: Self.promptFormatKey)
        guard format < Self.currentPromptFormat else { return }

        let templates = PromptTemplates.all
        var prompts = customPrompts
        var didChange = false
        for index in prompts.indices {
            guard let updated = Self.migrated(prompts[index], templates: templates) else { continue }
            prompts[index] = updated
            didChange = true
        }

        if didChange {
            customPrompts = prompts
        }
        defaults.set(Self.currentPromptFormat, forKey: Self.promptFormatKey)
    }

    /// The prompt in the current format, or nil when it needs no change.
    private static func migrated(_ prompt: CustomPrompt, templates: [TemplatePrompt]) -> CustomPrompt? {
        // Unedited built-ins take the current version; edited ones are the user's and migrate like any prompt.
        if let template = templates.first(where: { $0.id == prompt.id }),
            prompt.promptText == template.promptText
                || LegacyBuiltInPrompts.isShippedText(prompt.promptText, for: template.id)
        {
            guard prompt.promptText != template.promptText || prompt.usesLegacyTemplate else { return nil }
            return CustomPrompt(id: prompt.id, title: prompt.title, promptText: template.promptText)
        }

        var text = replacingLegacyTags(in: prompt.promptText)
        // Prompts written for the removed shared template get its essential rules; the new prompt clears the flag.
        if prompt.usesLegacyTemplate {
            text = PromptTemplates.userPromptPreamble + "\n" + text
        }
        if !PromptVariable.variables(in: text).contains(.vocabulary) {
            text = text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + PromptTemplates.vocabularyInstruction
        }
        guard text != prompt.promptText else { return nil }
        return CustomPrompt(id: prompt.id, title: prompt.title, promptText: text)
    }

    /// Prompts that named context with the old tags, e.g. an edited Rewrite, keep receiving it.
    private static func replacingLegacyTags(in text: String) -> String {
        text.replacingOccurrences(of: "<CURRENTLY_SELECTED_TEXT>", with: PromptVariable.selectedText.placeholder)
            .replacingOccurrences(of: "<CLIPBOARD_CONTEXT>", with: PromptVariable.clipboard.placeholder)
            .replacingOccurrences(of: "<CURRENT_WINDOW_CONTEXT>", with: PromptVariable.screen.placeholder)
            // Format 1 wrote this tag in lowercase.
            .replacingOccurrences(of: "<CUSTOM_VOCABULARY>", with: PromptVariable.vocabulary.placeholder, options: .caseInsensitive)
            .replacingOccurrences(
                of: "</CUSTOM_VOCABULARY>", with: "</\(PromptVariable.vocabulary.tagName)>", options: .caseInsensitive)
    }
}
