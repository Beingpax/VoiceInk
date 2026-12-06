import SwiftUI

struct RingExplorerPanel: View {
    let usage: ModelUsageSummary
    let colors: InsightModelColors
    let onClose: () -> Void

    var body: some View {
        QuickPanelScaffold {
            Group {
                if usage.hasData {
                    ScrollView {
                        RingExplorerContent(usage: usage, colors: colors)
                            .padding(.horizontal, 18)
                            .padding(.top, 76)
                            .padding(.bottom, 24)
                    }
                } else {
                    ModelInsightPanelEmptyState(title: "No model usage for this period")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } header: {
            ModelInsightPanelHeader(title: "AI Model Usage", onClose: onClose)
        }
    }
}

private struct RingExplorerSelection: Hashable {
    let kind: ModelInsightKind
    let name: String

    var id: String { "\(kind.rawValue):\(name)" }
}

private struct RingExplorerContent: View {
    let usage: ModelUsageSummary
    let colors: InsightModelColors

    @State private var selection: RingExplorerSelection?

    private var activeSelection: RingExplorerSelection? {
        if let selection, contains(selection) {
            return selection
        }
        if let first = transcriptionModels.first {
            return RingExplorerSelection(kind: .transcription, name: first.name)
        }
        if let first = usage.enhancementModels.first {
            return RingExplorerSelection(kind: .enhancement, name: first.name)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            rings
                .frame(width: 236, height: 236)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(AppGroupedCardBackground(cornerRadius: AppTheme.Radius.xlarge))

            if let activeSelection {
                profile(activeSelection)
            }

            allModels
        }
    }

    // MARK: Rings

    /// One measure per kind: sessions for transcription, tokens for enhancement.
    private func value(_ model: TranscriptionModelUsage) -> Double {
        Double(model.sessionCount)
    }

    private var transcriptionModels: [TranscriptionModelUsage] {
        usage.transcriptionModels.sorted {
            $0.sessionCount == $1.sessionCount ? $0.name < $1.name : $0.sessionCount > $1.sessionCount
        }
    }

    private var transcriptionTotal: Double {
        usage.transcriptionModels.reduce(0) { $0 + value($1) }
    }

    private var tokenTotal: Int {
        usage.enhancementModels.reduce(0) { $0 + $1.estimatedTokens }
    }

    private var rings: some View {
        let selected = activeSelection
        return InsightDoubleRing(
            outer: transcriptionModels.map {
                InsightRingSegment(
                    id: RingExplorerSelection(kind: .transcription, name: $0.name).id,
                    value: value($0),
                    color: colors.color(for: $0.name, kind: .transcription)
                )
            },
            inner: usage.enhancementModels.map {
                InsightRingSegment(
                    id: RingExplorerSelection(kind: .enhancement, name: $0.name).id,
                    value: Double($0.estimatedTokens),
                    color: colors.color(for: $0.name, kind: .enhancement)
                )
            },
            selectedID: selected?.id,
            onSelect: select(id:)
        ) {
            if let selected {
                VStack(spacing: 3) {
                    InsightSelectedName(name: selected.name, color: colors.color(for: selected.name, kind: selected.kind))
                    Text(InsightsFormat.percent(share(of: selected)))
                        .font(.system(size: DisplayFontSize.small, weight: .heavy, design: .rounded))
                        .tracking(-1)
                        .foregroundStyle(AppTheme.Text.primary)
                    Text(shareCaption(for: selected))
                        .font(.caption)
                        .foregroundStyle(AppTheme.Text.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Share of each model. Select a model below to see its details.")
    }

    private func share(of selection: RingExplorerSelection) -> Double {
        switch selection.kind {
        case .transcription:
            guard let model = usage.transcriptionModels.first(where: { $0.name == selection.name }), transcriptionTotal > 0
            else { return 0 }
            return value(model) / transcriptionTotal
        case .enhancement:
            guard let model = usage.enhancementModels.first(where: { $0.name == selection.name }), tokenTotal > 0
            else { return 0 }
            return Double(model.estimatedTokens) / Double(tokenTotal)
        }
    }

    private func shareCaption(for selection: RingExplorerSelection) -> LocalizedStringKey {
        selection.kind == .transcription ? "of sessions" : "of tokens"
    }

    // MARK: Profile

    private func profile(_ selection: RingExplorerSelection) -> some View {
        let color = colors.color(for: selection.name, kind: selection.kind)

        return InsightModelProfileCard(name: selection.name, kind: selection.kind, facts: facts(for: selection)) {
            InsightModelUsageExtras(usage: usage, kind: selection.kind, name: selection.name, color: color) { kind, name in
                select(id: RingExplorerSelection(kind: kind, name: name).id)
            }
        }
    }

    private func facts(for selection: RingExplorerSelection) -> [InsightProfileFact] {
        switch selection.kind {
        case .transcription:
            guard let model = usage.transcriptionModels.first(where: { $0.name == selection.name }) else { return [] }
            let average = model.sessionCount > 0 ? model.totalAudioDuration / Double(model.sessionCount) : 0
            return [
                InsightProfileFact(value: Formatters.formattedNumber(model.sessionCount), label: String(localized: "sessions")),
                InsightProfileFact(value: Formatters.formattedCompactNumber(model.wordCount ?? 0), label: String(localized: "words")),
                InsightProfileFact(value: InsightsFormat.audio(average), label: String(localized: "avg recording")),
            ]
        case .enhancement:
            guard let model = usage.enhancementModels.first(where: { $0.name == selection.name }) else { return [] }
            let perSession = model.sessionCount > 0 ? model.estimatedTokens / model.sessionCount : 0
            return [
                InsightProfileFact(value: Formatters.formattedNumber(model.sessionCount), label: String(localized: "sessions")),
                InsightProfileFact(value: InsightsFormat.tokens(model.estimatedTokens), label: String(localized: "est. tokens")),
                InsightProfileFact(value: Formatters.formattedNumber(perSession), label: String(localized: "tokens per session")),
            ]
        }
    }

    // MARK: All models

    private var allModels: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardHomeTileLabel("All models")

            if !usage.transcriptionModels.isEmpty {
                sectionLabel("Transcription", unit: "Sessions")
                VStack(spacing: 6) {
                    ForEach(transcriptionModels) { model in
                        row(
                            RingExplorerSelection(kind: .transcription, name: model.name),
                            detail: Formatters.formattedNumber(model.sessionCount),
                            share: transcriptionTotal > 0 ? value(model) / transcriptionTotal : 0
                        )
                    }
                }
            }

            if !usage.enhancementModels.isEmpty {
                sectionLabel("Enhancement", unit: "Tokens")
                VStack(spacing: 6) {
                    ForEach(usage.enhancementModels) { model in
                        row(
                            RingExplorerSelection(kind: .enhancement, name: model.name),
                            detail: InsightsFormat.tokens(model.estimatedTokens),
                            share: tokenTotal > 0 ? Double(model.estimatedTokens) / Double(tokenTotal) : 0
                        )
                    }
                }
            }
        }
        .padding(16)
        .background(AppGroupedCardBackground(cornerRadius: AppTheme.Radius.xlarge))
    }

    private func sectionLabel(_ title: LocalizedStringKey, unit: LocalizedStringKey) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(unit)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(AppTheme.Text.secondary)
    }

    private func row(_ selection: RingExplorerSelection, detail: String, share: Double) -> some View {
        let isSelected = activeSelection == selection
        let color = colors.color(for: selection.name, kind: selection.kind)

        return Button {
            select(id: selection.id)
        } label: {
            InsightModelRow(name: selection.name, color: color, isSelected: isSelected) {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.Text.secondary)
                Text(InsightsFormat.percent(share))
                    .font(.system(.callout, design: .monospaced, weight: .semibold))
                    .frame(minWidth: 44, alignment: .trailing)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Selection

    private func contains(_ selection: RingExplorerSelection) -> Bool {
        switch selection.kind {
        case .transcription: return usage.transcriptionModels.contains { $0.name == selection.name }
        case .enhancement: return usage.enhancementModels.contains { $0.name == selection.name }
        }
    }

    private func select(id: String) {
        let candidates =
            usage.transcriptionModels.map { RingExplorerSelection(kind: .transcription, name: $0.name) }
            + usage.enhancementModels.map { RingExplorerSelection(kind: .enhancement, name: $0.name) }
        if let match = candidates.first(where: { $0.id == id }) {
            selection = match
        }
    }
}

// MARK: - Shared panel pieces

struct InsightModelUsageExtras: View {
    let usage: ModelUsageSummary
    let kind: ModelInsightKind
    let name: String
    let color: Color
    let onSelectPartner: (ModelInsightKind, String) -> Void

    private struct Partner {
        let kind: ModelInsightKind
        let name: String
        let count: Int

        var id: String { "\(kind.rawValue):\(name)" }
    }

    var body: some View {
        let modes = modeCounts
        if !modes.isEmpty {
            let total = modes.reduce(0) { $0 + $1.count }
            VStack(alignment: .leading, spacing: 8) {
                DashboardHomeTileLabel("Used most for")
                ForEach(Array(modes.prefix(3).enumerated()), id: \.offset) { _, mode in
                    HStack(spacing: 8) {
                        Text(mode.name)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                            .frame(width: 90, alignment: .leading)
                        InsightSplitBar(
                            segments: [
                                InsightSplitBarSegment(id: "value", value: Double(mode.count), color: color),
                                InsightSplitBarSegment(id: "rest", value: Double(max(total - mode.count, 0)), color: .clear),
                            ],
                            height: 7
                        )
                        Text(InsightsFormat.percent(Double(mode.count) / Double(max(total, 1))))
                            .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }

        let partners = pairedModels
        if !partners.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                DashboardHomeTileLabel("Paired with")
                InsightFlowLayout(spacing: 6) {
                    ForEach(partners.prefix(4), id: \.id) { partner in
                        Button {
                            onSelectPartner(partner.kind, partner.name)
                        } label: {
                            HStack(spacing: 6) {
                                ModelProviderIcon(modelName: partner.name, kind: partner.kind, size: 18)
                                Text("\(partner.name) · \(partner.count)")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .padding(.leading, 4)
                            .padding(.trailing, 10)
                            .frame(height: 28)
                            .background(Capsule().fill(AppTheme.Dashboard.groove))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Show \(partner.name)"))
                    }
                }
            }
        }
    }

    private var modeCounts: [(name: String, count: Int)] {
        let counts: [String: Int]
        switch kind {
        case .transcription:
            counts = usage.transcriptionModels.first(where: { $0.name == name })?.modeSessionCounts ?? [:]
        case .enhancement:
            counts = usage.enhancementModels.first(where: { $0.name == name })?.modeSessionCounts ?? [:]
        }
        return counts
            .map { (name: $0.key, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }

    private var pairedModels: [Partner] {
        switch kind {
        case .transcription:
            let pairs = usage.transcriptionModels.first(where: { $0.name == name })?.pairedEnhancementCounts ?? [:]
            return pairs
                .map { Partner(kind: .enhancement, name: $0.key, count: $0.value) }
                .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
        case .enhancement:
            return usage.transcriptionModels
                .compactMap { model in
                    guard let count = model.pairedEnhancementCounts?[name], count > 0 else { return nil }
                    return Partner(kind: .transcription, name: model.name, count: count)
                }
                .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
        }
    }
}

struct InsightSelectedName: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .truncationMode(.tail)
        }
    }
}

struct InsightModelRow<Trailing: View>: View {
    let name: String
    let color: Color
    let isSelected: Bool
    @ViewBuilder let trailing: () -> Trailing

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            InsightSwatch(color: color)
            Text(name)
                .font(.callout.weight(isSelected ? .semibold : .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                .fill(isSelected ? AppTheme.Dashboard.groove : (isHovered ? AppTheme.Surface.subtle : .clear))
        }
        .contentShape(RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous))
        .onHover { isHovered = $0 }
    }
}

struct InsightProfileFact {
    let value: String
    let label: String
    var help: String? = nil
}

struct InsightModelProfileCard<Extra: View>: View {
    let name: String
    let kind: ModelInsightKind
    let facts: [InsightProfileFact]
    @ViewBuilder let extra: () -> Extra

    init(name: String, kind: ModelInsightKind, facts: [InsightProfileFact], @ViewBuilder extra: @escaping () -> Extra) {
        self.name = name
        self.kind = kind
        self.facts = facts
        self.extra = extra
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ModelProviderIcon(modelName: name, kind: kind, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.title3.weight(.bold))
                        .tracking(-0.3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(kind.localizedTitle)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.Text.secondary)
                }
                Spacer(minLength: 8)
            }

            // Four facts take two rows, so a long value like "0.15 sec" needn't shrink below the others.
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: facts.count > 3 ? 2 : max(facts.count, 1)),
                spacing: 8
            ) {
                ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fact.value)
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(fact.label)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.Text.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: AppTheme.Radius.large, style: .continuous).fill(AppTheme.Dashboard.groove))
                    .help(fact.help ?? "")
                }
            }

            extra()
        }
        .padding(16)
        .background(AppGroupedCardBackground(cornerRadius: AppTheme.Radius.xlarge))
    }
}

extension InsightModelProfileCard where Extra == EmptyView {
    init(name: String, kind: ModelInsightKind, facts: [InsightProfileFact]) {
        self.init(name: name, kind: kind, facts: facts) { EmptyView() }
    }
}

struct InsightFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }

        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
