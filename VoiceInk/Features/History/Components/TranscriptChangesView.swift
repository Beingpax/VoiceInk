import SwiftUI

/// Line-by-line diff between two versions of a transcript, with a Removed/Added legend.
struct TranscriptChangesView: View {
    let changes: [HistoryDiffLine]
    var isFinal: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(changes) { line in
                    diffRow(line)
                }
            }
            .textSelection(.enabled)
            .padding(.top, isFinal ? 2 : 0)

            HStack(spacing: 14) {
                legend(AppTheme.Status.error, "Removed")
                legend(AppTheme.Status.positive, "Added")
            }
        }
    }

    private func diffRow(_ line: HistoryDiffLine) -> some View {
        let tint: Color? = switch line.kind {
        case .removed: AppTheme.Status.error
        case .added: AppTheme.Status.positive
        case .same, .changed: nil
        }
        let marker = switch line.kind {
        case .removed: "−"
        case .added: "+"
        case .same, .changed: ""
        }
        let isBlank = line.text.characters.allSatisfy(\.isWhitespace)
        // A blank line keeps its height; a blank added or removed line shows where the break was.
        let text: AttributedString = isBlank ? AttributedString(tint == nil ? " " : "¶") : line.text

        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: marker)
                .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                .foregroundStyle(tint ?? .clear)
                .frame(width: 8)
                .accessibilityHidden(true)

            Text(text)
                .font(isFinal ? .title3 : .body)
                .lineSpacing(isFinal ? 4 : 3)
                .foregroundStyle(
                    line.kind == .removed || isBlank || !isFinal ? AppTheme.Text.secondary : AppTheme.Text.primary
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                .fill((tint ?? .clear).opacity(0.09))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(diffAccessibilityLabel(line))
    }

    private func diffAccessibilityLabel(_ line: HistoryDiffLine) -> Text {
        let text = Text(String(line.text.characters))
        switch line.kind {
        case .removed: return Text("Removed") + Text(verbatim: ": ") + text
        case .added: return Text("Added") + Text(verbatim: ": ") + text
        case .same, .changed: return text
        }
    }

    private func legend(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color.opacity(0.28))
                .frame(width: 10, height: 10)
            Text(label)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(AppTheme.Text.muted)
    }
}

// MARK: - Diff

struct HistoryDiffLine: Identifiable {
    enum Kind {
        case same
        case changed
        case removed
        case added
    }

    let id: Int
    let kind: Kind
    let text: AttributedString
}

enum HistoryTextDiff {
    /// Share of a run's words that must survive for a word-by-word diff. Short runs always get one.
    private static let editedSimilarity = 0.4
    private static let alwaysEditedWordCount = 3
    /// Past these sizes the comparison gives up and shows rows whole, to stay responsive.
    private static let maximumLineComparisons = 1_000_000
    private static let maximumWordComparisons = 250_000

    private static let lineBreak = "\n"
    private static let removedBreakMark = "¶"

    private struct Row {
        let kind: HistoryDiffLine.Kind
        let text: AttributedString

        init(_ kind: HistoryDiffLine.Kind, _ text: AttributedString) {
            self.kind = kind
            self.text = text
        }
    }

    static func lines(from original: String, to revised: String) -> [HistoryDiffLine] {
        let oldLines = lines(in: original)
        let newLines = lines(in: revised)
        guard oldLines.count * newLines.count <= maximumLineComparisons else {
            return numbered(newLines.map { Row(.same, AttributedString($0)) })
        }

        var rows: [Row] = []
        var removed: [String] = []
        var added: [String] = []
        func flushHunk() {
            rows += hunk(removed: removed, added: added)
            removed = []
            added = []
        }

        for operation in operations(from: oldLines, to: newLines) {
            switch operation {
            case .same(let line):
                flushHunk()
                rows.append(Row(.same, AttributedString(line)))
            case .removed(let line):
                removed.append(line)
            case .added(let line):
                added.append(line)
            }
        }
        flushHunk()
        return numbered(rows)
    }

    // MARK: Hunks

    private static func hunk(removed: [String], added: [String]) -> [Row] {
        guard !removed.isEmpty || !added.isEmpty else { return [] }
        let wholeRows = removed.map { Row(.removed, AttributedString($0)) }
            + added.map { Row(.added, AttributedString($0)) }
        guard !removed.isEmpty, !added.isEmpty else { return wholeRows }

        let oldTokens = tokens(in: removed)
        let newTokens = tokens(in: added)
        guard oldTokens.count * newTokens.count <= maximumWordComparisons else { return wholeRows }

        let edits = operations(from: oldTokens, to: newTokens)
        let oldWordCount = oldTokens.filter { $0 != lineBreak }.count
        let newWordCount = newTokens.filter { $0 != lineBreak }.count
        let longest = max(oldWordCount, newWordCount)
        if longest > alwaysEditedWordCount {
            let kept = edits.filter { $0.isSame && $0.value != lineBreak }.count
            guard Double(kept) / Double(longest) >= editedSimilarity else { return wholeRows }
        }
        return editedRows(readable(edits))
    }

    private static func editedRows(_ edits: [Operation<String>]) -> [Row] {
        var rows: [Row] = []
        var current: [Operation<String>] = []

        func endRow(breakKind: OperationKind?) {
            let kinds = Set(current.map(\.kind))
            let kind: HistoryDiffLine.Kind
            if current.isEmpty {
                kind = breakKind == .added ? .added : .same
            } else if kinds == [.added] {
                kind = .added
            } else if kinds == [.removed] {
                kind = .removed
            } else if kinds == [.same] {
                kind = .same
            } else {
                kind = .changed
            }
            rows.append(Row(kind, rendered(current, marked: kind == .changed)))
            current = []
        }

        for edit in edits {
            if edit.value == lineBreak {
                if edit.kind == .removed {
                    current.append(.removed(removedBreakMark))
                } else {
                    endRow(breakKind: edit.kind)
                }
            } else {
                current.append(edit)
            }
        }
        if !current.isEmpty {
            endRow(breakKind: nil)
        }
        return rows
    }

    private static func lines(in text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0) }
    }

    private static func tokens(in lines: [String]) -> [String] {
        var tokens: [String] = []
        for (index, line) in lines.enumerated() {
            if index > 0 { tokens.append(lineBreak) }
            tokens += line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        }
        return tokens
    }

    private static func numbered(_ rows: [Row]) -> [HistoryDiffLine] {
        rows.enumerated().map { HistoryDiffLine(id: $0.offset, kind: $0.element.kind, text: $0.element.text) }
    }

    // MARK: Words

    /// Merges changes split by one short kept word, like diff-match-patch's semantic cleanup.
    private static func readable(_ edits: [Operation<String>]) -> [Operation<String>] {
        var runs: [[Operation<String>]] = []
        for edit in edits {
            if let last = runs.last, last[0].isSame == edit.isSame {
                runs[runs.count - 1].append(edit)
            } else {
                runs.append([edit])
            }
        }

        var merged = runs
        for index in runs.indices where index > 0 && index < runs.count - 1 {
            guard runs[index].count == 1, case .same(let word) = runs[index][0], word != lineBreak else { continue }
            if word.count <= changeSize(runs[index - 1]) && word.count <= changeSize(runs[index + 1]) {
                merged[index] = [.removed(word), .added(word)]
            }
        }

        var result: [Operation<String>] = []
        var removed: [String] = []
        var added: [String] = []
        func flush() {
            result += removed.map { Operation<String>.removed($0) }
            result += added.map { Operation<String>.added($0) }
            removed = []
            added = []
        }
        for edit in merged.joined() {
            switch edit {
            case .same:
                flush()
                result.append(edit)
            case .removed(let word):
                removed.append(word)
            case .added(let word):
                added.append(word)
            }
        }
        flush()
        return result
    }

    private static func changeSize(_ run: [Operation<String>]) -> Int {
        let removed = run.filter { $0.kind == .removed }.reduce(0) { $0 + $1.value.count }
        let added = run.filter { $0.kind == .added }.reduce(0) { $0 + $1.value.count }
        return max(removed, added)
    }

    private static func rendered(_ edits: [Operation<String>], marked: Bool) -> AttributedString {
        var result = AttributedString()
        var previous: Operation<String>?
        for edit in edits {
            if let previous {
                var space = AttributedString(" ")
                // A space inside a run of changes is marked too, so the run reads as one block.
                if marked && previous.kind == edit.kind { style(&space, edit.kind) }
                result += space
            }
            var word = AttributedString(edit.value)
            if marked { style(&word, edit.kind) }
            result += word
            previous = edit
        }
        return result
    }

    private static func style(_ run: inout AttributedString, _ kind: OperationKind) {
        switch kind {
        case .same:
            break
        case .removed:
            run.foregroundColor = AppTheme.Status.error
            run.strikethroughStyle = .single
            run.backgroundColor = AppTheme.Status.error.opacity(0.14)
        case .added:
            run.backgroundColor = AppTheme.Status.positive.opacity(0.22)
        }
    }

    // MARK: Operations

    private enum OperationKind: Hashable {
        case same
        case removed
        case added
    }

    private enum Operation<Element: Hashable> {
        case same(Element)
        case removed(Element)
        case added(Element)

        var isSame: Bool { kind == .same }

        var kind: OperationKind {
            switch self {
            case .same: .same
            case .removed: .removed
            case .added: .added
            }
        }

        var value: Element {
            switch self {
            case .same(let value), .removed(let value), .added(let value): value
            }
        }
    }

    private static func operations<Element: Hashable>(from old: [Element], to new: [Element]) -> [Operation<Element>] {
        var removedOffsets = Set<Int>()
        var insertedOffsets = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removedOffsets.insert(offset)
            case .insert(let offset, _, _): insertedOffsets.insert(offset)
            }
        }

        var result: [Operation<Element>] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < old.count || newIndex < new.count {
            if oldIndex < old.count, removedOffsets.contains(oldIndex) {
                result.append(.removed(old[oldIndex]))
                oldIndex += 1
            } else if newIndex < new.count, insertedOffsets.contains(newIndex) {
                result.append(.added(new[newIndex]))
                newIndex += 1
            } else if oldIndex < old.count, newIndex < new.count {
                result.append(.same(new[newIndex]))
                oldIndex += 1
                newIndex += 1
            } else if oldIndex < old.count {
                result.append(.removed(old[oldIndex]))
                oldIndex += 1
            } else {
                result.append(.added(new[newIndex]))
                newIndex += 1
            }
        }
        return result
    }
}
