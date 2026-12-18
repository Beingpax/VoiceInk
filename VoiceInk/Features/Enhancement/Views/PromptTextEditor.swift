import AppKit
import SwiftUI

/// Lets controls outside the editor insert or remove variables.
@MainActor
final class PromptTextEditorController: ObservableObject {
    fileprivate weak var textView: PromptTextView?

    /// Focuses the editor with the cursor at the start and the top in view.
    func focus() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scroll(.zero)
    }

    /// Adds the variable at the cursor, or removes it when the prompt already uses it.
    func toggle(_ variable: PromptVariable) {
        guard let textView else { return }
        if PromptVariable.variables(in: textView.string).contains(variable) {
            textView.removeVariable(variable)
        } else {
            textView.insertVariable(variable)
        }
    }
}

/// Plain-text prompt editor that highlights `{{variables}}` and dims section tags.
struct PromptTextEditor: NSViewRepresentable {
    @Binding var text: String
    let controller: PromptTextEditorController
    var placeholder: String = ""
    /// Starter text that still counts as empty, so the placeholder shows over it.
    var blankText: String = ""

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = PromptTextView.make()
        textView.delegate = context.coordinator
        textView.placeholderString = placeholder
        textView.blankText = blankText
        textView.setText(text)
        controller.textView = textView

        let scrollView = NSScrollView()
        // Sheets add safe-area insets that push the first line under the edge.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = textView
        DispatchQueue.main.async { textView.scroll(.zero) }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? PromptTextView else { return }
        controller.textView = textView
        textView.placeholderString = placeholder
        textView.blankText = blankText
        if textView.string != text {
            textView.setText(text)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? PromptTextView else { return }
            textView.refreshHighlighting()
            text.wrappedValue = textView.string
        }
    }
}

// MARK: - Text view

final class PromptTextView: NSTextView {
    static let editorFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    private static let tagRegex = try! NSRegularExpression(pattern: "</?[A-Z][A-Z0-9_]*>")

    var placeholderString = "" {
        didSet { if placeholderString != oldValue { needsDisplay = true } }
    }

    var blankText = "" {
        didSet { if blankText != oldValue { needsDisplay = true } }
    }

    /// Builds a TextKit 1 text view so highlighting can use the layout manager's temporary attributes.
    static func make() -> PromptTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4

        let textView = PromptTextView(frame: .zero, textContainer: container)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 7, height: 16)
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = editorFont
        textView.textColor = .labelColor
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [.font: editorFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        return textView
    }

    func setText(_ text: String) {
        string = text
        setSelectedRange(NSRange(location: 0, length: 0))
        refreshHighlighting()
    }

    func insertVariable(_ variable: PromptVariable) {
        window?.makeFirstResponder(self)
        insertText(variable.placeholder, replacementRange: selectedRange())
    }

    func removeVariable(_ variable: PromptVariable) {
        if variable == .vocabulary, let range = vocabularyLineRange(),
            shouldChangeText(in: range, replacementString: "")
        {
            textStorage?.replaceCharacters(in: range, with: "")
            didChangeText()
        }
        for match in PromptVariable.matches(in: string).reversed() where match.variable == variable {
            guard shouldChangeText(in: match.range, replacementString: "") else { continue }
            textStorage?.replaceCharacters(in: match.range, with: "")
            didChangeText()
        }
    }

    /// The line holding the standard vocabulary instruction, so removing the variable removes its sentence too.
    private func vocabularyLineRange() -> NSRange? {
        let text = string as NSString
        let found = text.range(of: PromptTemplates.vocabularyInstruction)
        guard found.location != NSNotFound else { return nil }
        var line = text.lineRange(for: found)
        let lineText = text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard lineText == PromptTemplates.vocabularyInstruction || lineText == "- " + PromptTemplates.vocabularyInstruction
        else { return nil }
        // A last line also takes the blank lines before it, so no gap is left at the end.
        if NSMaxRange(line) == text.length {
            while line.location > 0,
                let previous = Unicode.Scalar(text.character(at: line.location - 1)),
                CharacterSet.whitespacesAndNewlines.contains(previous)
            {
                line = NSRange(location: line.location - 1, length: line.length + 1)
            }
        }
        return line
    }

    /// Highlights variables and dims XML-style tags like <TASK>; display only, the text stays plain.
    func refreshHighlighting() {
        guard let layoutManager else { return }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)

        for match in Self.tagRegex.matches(in: string, range: fullRange) {
            layoutManager.addTemporaryAttribute(
                .foregroundColor, value: NSColor.secondaryLabelColor, forCharacterRange: match.range)
        }
        // One neutral look for every variable.
        for match in PromptVariable.matches(in: string) {
            layoutManager.addTemporaryAttributes(
                [.foregroundColor: NSColor.labelColor, .backgroundColor: NSColor.quaternaryLabelColor],
                forCharacterRange: match.range
            )
        }
    }

    // MARK: Placeholder

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty || string == blankText, !placeholderString.isEmpty else { return }
        let origin = NSPoint(
            x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0),
            y: textContainerOrigin.y
        )
        (placeholderString as NSString).draw(
            at: origin,
            withAttributes: [.font: Self.editorFont, .foregroundColor: NSColor.placeholderTextColor]
        )
    }
}
