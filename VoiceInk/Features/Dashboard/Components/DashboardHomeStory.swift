import AppKit
import SwiftUI

struct DashboardHomeStory: View {
    let pieces: [DashboardHomeModel.StoryPiece]
    let accessibilityText: String
    var fontSize: CGFloat = 30

    @State private var appVisuals: [String: InsightsAppVisual] = [:]

    private var bundleIDs: [String] {
        pieces.compactMap { piece in
            if case .token(.app(let bundleID, _)) = piece { return bundleID }
            return nil
        }
    }

    var body: some View {
        DashboardFlowLayout(spacing: fontSize * 0.26, lineSpacing: fontSize * 0.2) {
            ForEach(Array(Self.units(from: pieces).enumerated()), id: \.offset) { _, unit in
                HStack(spacing: 0) {
                    ForEach(Array(unit.fragments.enumerated()), id: \.offset) { _, fragment in
                        fragmentView(fragment)
                    }
                }
                .layoutValue(key: DashboardFlowLayout.SpaceBefore.self, value: unit.hasSpaceBefore)
            }
        }
        .font(.system(size: fontSize, weight: .bold))
        .tracking(-fontSize * 0.032)
        .foregroundStyle(AppTheme.Text.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isHeader)
        .task(id: bundleIDs) {
            appVisuals = InsightsAppVisuals.cached(bundleIDs)
            appVisuals = await InsightsAppVisuals.load(bundleIDs)
        }
    }

    @ViewBuilder
    private func fragmentView(_ fragment: Fragment) -> some View {
        switch fragment {
        case .word(let word):
            Text(word)
        case .token(let token):
            DashboardStoryTokenView(token: token, fontSize: fontSize, visuals: appVisuals)
        }
    }

    // MARK: Line breaking

    fileprivate enum Fragment {
        case word(String)
        case token(DashboardHomeModel.StoryToken)
    }

    /// A part the line never breaks inside: a word, a highlight with its punctuation, or a Chinese or Japanese character.
    fileprivate struct Unit {
        var fragments: [Fragment] = []
        var hasSpaceBefore = false
    }

    fileprivate static func units(from pieces: [DashboardHomeModel.StoryPiece]) -> [Unit] {
        var units: [Unit] = []
        var current = Unit()
        var word = ""
        var previous: DashboardLineBreak.Kind?
        var sawSpace = false

        func flushWord() {
            guard !word.isEmpty else { return }
            current.fragments.append(.word(word))
            word = ""
        }

        // Starts a new unit at a space, or where Chinese and Japanese allow a break without one.
        func begin(_ kind: DashboardLineBreak.Kind) {
            if sawSpace || previous.map({ DashboardLineBreak.allowsBreak(between: $0, and: kind) }) == true {
                flushWord()
                if !current.fragments.isEmpty { units.append(current) }
                current = Unit(hasSpaceBefore: sawSpace)
            }
            sawSpace = false
            previous = kind
        }

        for piece in pieces {
            switch piece {
            case .token(let token):
                begin(.token)
                flushWord()
                current.fragments.append(.token(token))
            case .text(let text):
                for character in text {
                    if DashboardLineBreak.isSpace(character) {
                        sawSpace = true
                    } else {
                        begin(DashboardLineBreak.Kind(character))
                        word.append(character)
                    }
                }
            }
        }
        flushWord()
        if !current.fragments.isEmpty { units.append(current) }
        return units
    }
}

// MARK: - Line break rules

/// Latin text breaks at spaces. Chinese and Japanese break between characters, but never before
/// closing punctuation or small kana, and never after an opening bracket.
enum DashboardLineBreak {
    enum Kind: Equatable {
        case other
        case token
        case ideographic
        /// Can't start a line. A line may break after the wide Chinese and Japanese forms.
        case closing(isWide: Bool)
        /// Can't end a line.
        case opening(isWide: Bool)

        init(_ character: Character) {
            if Self.wideClosing.contains(character) {
                self = .closing(isWide: true)
            } else if Self.wideOpening.contains(character) {
                self = .opening(isWide: true)
            } else if Self.closing.contains(character) {
                self = .closing(isWide: false)
            } else if Self.opening.contains(character) {
                self = .opening(isWide: false)
            } else if let scalar = character.unicodeScalars.first, Self.isIdeographic(scalar) {
                self = .ideographic
            } else {
                self = .other
            }
        }

        private static let wideClosing = Set("、。，．・：；？！ー゛゜ゝゞヽヾ々〻）］｝」』】〕〉》〙〗〟ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶ…‥％")
        private static let wideOpening = Set("（［｛「『【〔〈《〘〖〝")
        private static let closing = Set(",.!?;:)]}%’”")
        private static let opening = Set("([{‘“")

        private static func isIdeographic(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.value {
            case 0x2E80...0x2FDF, 0x3000...0x303F, 0x3040...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF,
                0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF01...0xFF9F, 0x20000...0x3FFFF:
                return true
            default:
                return false
            }
        }
    }

    static func allowsBreak(between before: Kind, and after: Kind) -> Bool {
        switch (before, after) {
        case (_, .closing), (.opening, _):
            return false
        case (.ideographic, _), (.closing(isWide: true), _), (_, .ideographic), (_, .opening(isWide: true)):
            return true
        default:
            return false
        }
    }

    /// No-break spaces, such as French puts before "!" or "%", keep their words together.
    static func isSpace(_ character: Character) -> Bool {
        character.isWhitespace && !noBreakSpaces.contains(character)
    }

    private static let noBreakSpaces: Set<Character> = ["\u{00A0}", "\u{2007}", "\u{202F}"]
}

// MARK: - Highlights

private struct DashboardStoryTokenView: View {
    let token: DashboardHomeModel.StoryToken
    let fontSize: CGFloat
    let visuals: [String: InsightsAppVisual]

    @Environment(\.colorScheme) private var colorScheme

    private var radius: CGFloat { fontSize * 0.3 }

    var body: some View {
        content
            .padding(.horizontal, fontSize * 0.24)
            .padding(.vertical, fontSize * 0.02)
            .background(background)
            .overlay(border)
            .padding(.horizontal, fontSize * 0.03)
    }

    @ViewBuilder
    private var content: some View {
        switch token {
        case .words(let text):
            Text(text)
                .foregroundStyle(AppTheme.OnDark.text)
        case .change(let text, let isUp):
            HStack(spacing: fontSize * 0.14) {
                Image(systemName: isUp ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                    .font(.system(size: fontSize * 0.42, weight: .bold))
                Text(text)
            }
            .foregroundStyle(isUp ? AppTheme.Dashboard.ink : AppTheme.Dashboard.accentText)
        case .app(let bundleID, let name):
            HStack(spacing: fontSize * 0.2) {
                if let icon = visuals[bundleID]?.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: fontSize * 0.82, height: fontSize * 0.82)
                }
                Text(name)
                    .lineLimit(1)
            }
            .foregroundStyle(appText(for: bundleID))
        case .highlight(let text):
            Text(text)
                .foregroundStyle(AppTheme.Dashboard.ink)
        case .time(let text):
            HStack(spacing: fontSize * 0.16) {
                Image(systemName: "clock")
                    .font(.system(size: fontSize * 0.6, weight: .bold))
                    .foregroundStyle(AppTheme.Dashboard.timeTokenIcon)
                Text(text)
            }
            .foregroundStyle(AppTheme.Dashboard.timeTokenText)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    @ViewBuilder
    private var background: some View {
        switch token {
        case .words:
            shape
                .fill(LinearGradient(
                    colors: [
                        AppTheme.Dashboard.blue,
                        AppTheme.Dashboard.blue.mix(with: AppTheme.Dashboard.violet, by: 0.35),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .shadow(color: AppTheme.Dashboard.blue.opacity(0.35), radius: 8, y: 4)
        case .change(_, let isUp):
            shape.fill(isUp ? AppTheme.Dashboard.highlight : AppTheme.Dashboard.groove)
        case .highlight:
            shape.fill(AppTheme.Dashboard.highlight)
        case .app(let bundleID, _):
            shape.fill(appTint(for: bundleID).opacity(colorScheme == .dark ? 0.24 : 0.13))
        case .time:
            shape.fill(AppTheme.Dashboard.timeTokenFill)
        }
    }

    @ViewBuilder
    private var border: some View {
        if case .app(let bundleID, _) = token {
            shape.strokeBorder(appTint(for: bundleID).opacity(colorScheme == .dark ? 0.55 : 0.35), lineWidth: 2)
        }
    }

    private func appTint(for bundleID: String) -> Color {
        visuals[bundleID]?.tint ?? InsightsAppVisuals.placeholderTint
    }

    private func appText(for bundleID: String) -> Color {
        let tint = appTint(for: bundleID)
        return colorScheme == .dark ? tint.mix(with: .white, by: 0.55) : tint.mix(with: .black, by: 0.22)
    }
}

// MARK: - Flow layout

struct DashboardFlowLayout: Layout {
    /// False joins a subview to the one before with no gap, as Chinese and Japanese text needs.
    struct SpaceBefore: LayoutValueKey {
        static let defaultValue = true
    }

    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let lines = lines(for: subviews, maxWidth: maxWidth)
        let height = lines.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        let width = lines.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(for: subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for (position, index) in line.indices.enumerated() {
                if position > 0 {
                    x += gap(before: subviews[index])
                }
                let size = size(of: subviews[index], maxWidth: bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width
            }
            y += line.height + lineSpacing
        }
    }

    private func size(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > maxWidth else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    private func gap(before subview: LayoutSubview) -> CGFloat {
        subview[SpaceBefore.self] ? spacing : 0
    }

    private func lines(for subviews: Subviews, maxWidth: CGFloat) -> [Line] {
        var lines: [Line] = []
        var current = Line()

        for index in subviews.indices {
            let size = size(of: subviews[index], maxWidth: maxWidth)
            var leading = current.indices.isEmpty ? 0 : gap(before: subviews[index])
            if current.width + leading + size.width > maxWidth, !current.indices.isEmpty {
                lines.append(current)
                current = Line()
                leading = 0
            }
            current.width += leading + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            lines.append(current)
        }
        return lines
    }
}
