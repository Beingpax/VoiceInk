import Foundation

struct CustomPrompt: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let promptText: String
    /// Written for the removed shared template; the prompt migration reads it once, then it's saved as false.
    var usesLegacyTemplate = false

    init(id: UUID = UUID(), title: String, promptText: String) {
        self.id = id
        self.title = title
        self.promptText = promptText
    }

    enum CodingKeys: String, CodingKey {
        case id, title, promptText
        case usesLegacyTemplate = "useSystemInstructions"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        promptText = try container.decode(String.self, forKey: .promptText)
        // Prompts saved before the flag existed all used the shared template.
        usesLegacyTemplate = try container.decodeIfPresent(Bool.self, forKey: .usesLegacyTemplate) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(promptText, forKey: .promptText)
        // Always written, so a missing key keeps meaning an old prompt.
        try container.encode(usesLegacyTemplate, forKey: .usesLegacyTemplate)
    }
}
