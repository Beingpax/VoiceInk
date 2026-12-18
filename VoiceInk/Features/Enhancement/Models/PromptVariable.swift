import Foundation

/// Data a prompt refers to by name, e.g. `{{selected_text}}`. The prompt only names it; the data
/// itself is sent in the user message, each piece in its own tagged box.
enum PromptVariable: String, CaseIterable, Identifiable, Sendable {
    case transcript
    case selectedText = "selected_text"
    case clipboard = "clipboard_context"
    case screen = "screen_context"
    case vocabulary

    var id: String { rawValue }

    /// Context sent alongside the transcript, in the order its boxes are sent; vocabulary first as it rarely changes.
    static let contextCases: [PromptVariable] = [.vocabulary, .selectedText, .clipboard, .screen]

    var placeholder: String { "{{\(rawValue)}}" }

    var title: String {
        switch self {
        case .transcript: return String(localized: "Transcript")
        case .selectedText: return String(localized: "Selected Text")
        case .clipboard: return String(localized: "Clipboard Context")
        case .screen: return String(localized: "Screen Context")
        case .vocabulary: return String(localized: "Vocabulary")
        }
    }

    var systemImage: String {
        switch self {
        case .transcript: return "waveform"
        case .selectedText: return "text.cursor"
        case .clipboard: return "doc.on.clipboard"
        case .screen: return "macwindow"
        case .vocabulary: return "character.book.closed"
        }
    }

    var helpText: String {
        switch self {
        case .transcript: return String(localized: "Adds what you said. It's always sent.")
        case .selectedText: return String(localized: "Adds the text selected in the active app.")
        case .clipboard: return String(localized: "Adds the text on the clipboard when recording started.")
        case .screen: return String(localized: "Adds text read from the active window.")
        case .vocabulary: return String(localized: "Adds your vocabulary words, when you have any.")
        }
    }

    /// Name of the box the data is sent in; the placeholder becomes this tag in the instructions.
    var tagName: String {
        switch self {
        case .transcript: return "TRANSCRIPT"
        case .selectedText: return "SELECTED_TEXT"
        case .clipboard: return "CLIPBOARD"
        case .screen: return "SCREEN"
        case .vocabulary: return "VOCABULARY"
        }
    }

    private static let regex = try! NSRegularExpression(
        pattern: "\\{\\{\\s*(transcript|selected_text|clipboard_context|screen_context|vocabulary)\\s*\\}\\}",
        options: [.caseInsensitive]
    )

    /// Placeholder occurrences in `text`, in order.
    static func matches(in text: String) -> [(range: NSRange, variable: PromptVariable)] {
        let nsText = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)).compactMap { match in
            let name = nsText.substring(with: match.range(at: 1)).lowercased()
            guard let variable = PromptVariable(rawValue: name) else { return nil }
            return (match.range, variable)
        }
    }

    static func variables(in text: String) -> Set<PromptVariable> {
        Set(matches(in: text).map(\.variable))
    }

    /// Replaces each placeholder with its tag name, e.g. `{{transcript}}` with `<TRANSCRIPT>`.
    static func referencingTags(in text: String) -> String {
        let result = NSMutableString(string: text)
        for match in matches(in: text).reversed() {
            result.replaceCharacters(in: match.range, with: "<\(match.variable.tagName)>")
        }
        return result as String
    }

    /// One tagged box per context the prompt refers to, then the transcript last.
    /// A referenced box is sent even when empty, so the model can tell nothing was captured;
    /// vocabulary is left out when there are no words.
    static func userMessage(
        transcript: String,
        referencing variables: Set<PromptVariable>,
        context: [PromptVariable: String]
    ) -> String {
        var boxes: [String] = contextCases.filter(variables.contains).compactMap { variable in
            let value = escaped(context[variable]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            if value.isEmpty, variable == .vocabulary { return nil }
            return value.isEmpty
                ? "<\(variable.tagName)></\(variable.tagName)>"
                : "<\(variable.tagName)>\n\(value)\n</\(variable.tagName)>"
        }
        boxes.append("<TRANSCRIPT>\n\(transcript)\n</TRANSCRIPT>")
        return boxes.joined(separator: "\n\n")
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

extension CustomPrompt {
    var variables: Set<PromptVariable> {
        PromptVariable.variables(in: promptText)
    }

    func uses(_ variable: PromptVariable) -> Bool {
        variables.contains(variable)
    }

    /// The instructions as sent: placeholders become the names of the boxes in the user message.
    var systemText: String {
        PromptVariable.referencingTags(in: promptText)
    }
}
