import Foundation

enum DocsLink {
    static let home = "https://tryvoiceink.com/docs"
    static let modes = page("modes")
    static let modeTriggers = page("mode-triggers")
    static let modeAIEnhancement = page("mode-settings#ai-enhancement")
    static let promptVariables = page("custom-prompts#prompt-variables")
    static let customCommands = page("custom-commands")
    static let recommendedModels = page("recommended-models")
    static let localCLI = page("local-cli")
    static let customModels = page("custom-models")
    static let clipboardIssues = page("clipboard-issues")
    static let vocabularyOrReplacement = page("vocabulary#vocabulary-or-word-replacement")
    static let autoLearnDictionary = page("auto-learn-dictionary")

    private static func page(_ path: String) -> String {
        "\(home)/\(path)"
    }
}
