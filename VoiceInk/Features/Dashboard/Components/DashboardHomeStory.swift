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
                    ForEach(Array(unit.enumerated()), id: \.offset) { _, fragment in
                        fragmentView(fragment)
                    }
                }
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

    /// Groups the sentence into unbreakable units: a word, or a highlight with its punctuation.
    fileprivate static func units(from pieces: [DashboardHomeModel.StoryPiece]) -> [[Fragment]] {
        var units: [[Fragment]] = []
        var current: [Fragment] = []

        func flush() {
            guard !current.isEmpty else { return }
            units.append(current)
            current = []
        }

        for piece in pieces {
            switch piece {
            case .token(let token):
                current.append(.token(token))
            case .text(let text):
                let words = text.split(separator: " ", omittingEmptySubsequences: false)
                for (index, word) in words.enumerated() {
                    if index > 0 { flush() }
                    if !word.isEmpty { current.append(.word(String(word))) }
                }
            }
        }
        flush()
        return units
    }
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
                .foregroundStyle(.white)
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
                    // Ends on blue with only a hint of violet, so the far edge doesn't read as purple.
                    colors: [
                        AppTheme.Dashboard.blue,
                        AppTheme.Dashboard.blue.mix(with: AppTheme.Dashboard.violet, by: 0.35),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .shadow(color: AppTheme.Dashboard.blue.opacity(0.35), radius: 8, y: 4)
        case .change(_, let isUp):
            shape.fill(isUp ? AppTheme.Dashboard.lime : AppTheme.Dashboard.groove)
        case .highlight:
            shape.fill(AppTheme.Dashboard.lime)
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

/// Lays views out left to right, wrapping when the next doesn't fit; lines are centred vertically.
struct DashboardFlowLayout: Layout {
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
            for index in line.indices {
                let size = size(of: subviews[index], maxWidth: bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private func size(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > maxWidth else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    private func lines(for subviews: Subviews, maxWidth: CGFloat) -> [Line] {
        var lines: [Line] = []
        var current = Line()

        for index in subviews.indices {
            let size = size(of: subviews[index], maxWidth: maxWidth)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth, !current.indices.isEmpty {
                lines.append(current)
                current = Line()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            lines.append(current)
        }
        return lines
    }
}
