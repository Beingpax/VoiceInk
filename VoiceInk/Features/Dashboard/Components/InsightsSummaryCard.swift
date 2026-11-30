import SwiftUI

/// The summary sentence at the top of Insights. Selecting an underlined fact toggles its detail.
struct InsightsSummaryCard: View {
    let summary: DashboardStatsSummary
    let period: DashboardInsightPeriod
    let colors: InsightModelColors
    let onOpenModelPerformance: () -> Void

    @State private var selectedFact: InsightsSummaryFactKind?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let model = InsightsSummaryModel(summary: summary, period: period) {
                content(model)
            } else {
                emptyContent
            }
        }
        .dashboardInsightCardStyle(padding: 24, alignment: .topLeading)
    }

    // MARK: Content

    private func content(_ model: InsightsSummaryModel) -> some View {
        let fact = selectedFact.flatMap { model.availableFacts.contains($0) ? $0 : nil }

        return VStack(alignment: .leading, spacing: 18) {
            eyebrow(model.eyebrow)

            Text(attributedSentence(model, selected: fact))
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(AppTheme.Text.primary)
                .tint(AppTheme.Text.primary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 680, alignment: .leading)
                .environment(\.openURL, OpenURLAction { url in
                    if let kind = InsightsSummaryFactKind(url: url) {
                        select(kind == fact ? nil : kind)
                    }
                    return .handled
                })
                .accessibilityHint("Select an underlined fact to see the details behind it.")

            if let fact {
                InsightsFactDetailView(
                    model: model,
                    fact: fact,
                    color: color(for: fact, in: model),
                    colors: colors,
                    onOpenModelPerformance: onOpenModelPerformance
                )
                .id(fact)
                .transition(detailTransition)
            }
        }
    }

    private func select(_ fact: InsightsSummaryFactKind?) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.86)) {
            selectedFact = fact
        }
    }

    private var detailTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.97, anchor: .top))
                .combined(with: .offset(y: -10)),
            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
        )
    }

    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            eyebrow(String(localized: "Summary"))

            Text(emptySentence)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var emptySentence: String {
        switch period {
        case .today: return String(localized: "Nothing dictated today yet.")
        case .lastSevenDays: return String(localized: "Nothing dictated in the last 7 days.")
        case .lastThirtyDays: return String(localized: "Nothing dictated in the last 30 days.")
        case .thisYear: return String(localized: "Nothing dictated this year yet.")
        case .allTime: return String(localized: "Your first dictation will show up here.")
        }
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(AppTheme.Text.secondary)
    }

    // MARK: Sentence

    private func attributedSentence(_ model: InsightsSummaryModel, selected: InsightsSummaryFactKind?) -> AttributedString {
        var sentence = AttributedString()
        for segment in model.segments {
            switch segment {
            case .text(let text):
                sentence += AttributedString(text)
            case .emphasis(let text):
                var emphasis = AttributedString(text)
                emphasis.inlinePresentationIntent = .stronglyEmphasized
                sentence += emphasis
            case .fact(let kind, let text):
                let factColor = color(for: kind, in: model)
                var fact = AttributedString(text)
                fact.link = kind.url
                fact.inlinePresentationIntent = .stronglyEmphasized
                let underline: Text.LineStyle = Text.LineStyle(pattern: .solid, color: factColor)
                fact.underlineStyle = underline
                if kind == selected {
                    let highlight: Color = factColor.opacity(0.18)
                    fact.backgroundColor = highlight
                }
                sentence += fact
            }
        }
        return sentence
    }

    private func color(for fact: InsightsSummaryFactKind, in model: InsightsSummaryModel) -> Color {
        switch fact {
        case .mode:
            return InsightsPalette.modeColor(at: 0)
        case .streak:
            return InsightsPalette.streak
        case .speed:
            guard let lead = model.speedLead else { return InsightsPalette.transcribeStep }
            return colors.color(for: lead.name, kind: .transcription)
        }
    }
}

// MARK: - Fact detail

/// The detail under the sentence for the selected fact.
private struct InsightsFactDetailView: View {
    let model: InsightsSummaryModel
    let fact: InsightsSummaryFactKind
    let color: Color
    let colors: InsightModelColors
    let onOpenModelPerformance: () -> Void

    @State private var showsBody = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let detail = model.detail(for: fact)

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(color)
                            .frame(width: 7, height: 7)
                        Text(detail.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.Text.secondary)
                    }

                    Text(detail.value)
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.6)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.Text.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }

                Spacer(minLength: 0)
            }

            // Stagger the chart and caption after the header.
            VStack(alignment: .leading, spacing: 16) {
                visual

                if detail.caption != nil || hasLink {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        if let caption = detail.caption {
                            Text(caption)
                                .font(.system(size: 12.5))
                                .foregroundStyle(AppTheme.Text.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 0)

                        link
                    }
                }
            }
            .opacity(showsBody ? 1 : 0)
            .offset(y: showsBody ? 0 : 8)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.Insights.elevated))
        .accessibilityElement(children: .contain)
        .onAppear {
            guard !reduceMotion else {
                showsBody = true
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85).delay(0.08)) {
                showsBody = true
            }
        }
    }

    // MARK: Visuals

    @ViewBuilder
    private var visual: some View {
        switch fact {
        case .mode:
            modeVisual
        case .streak:
            if let streak = model.streak {
                InsightsActivityGrid(weeks: streak.weeks, color: color)
            }
        case .speed:
            speedVisual
        }
    }

    private var modeVisual: some View {
        VStack(alignment: .leading, spacing: 10) {
            InsightSplitBar(
                segments: model.modes.enumerated().map { index, mode in
                    InsightSplitBarSegment(id: mode.name, value: Double(mode.count), color: InsightsPalette.modeColor(at: index))
                },
                height: 14
            )

            InsightsModeLegend(modes: model.modes)
        }
    }

    private var speedVisual: some View {
        let maximum = model.speedModels.compactMap(\.typicalDuration).max() ?? 1

        return VStack(alignment: .leading, spacing: 9) {
            ForEach(model.speedModels) { summary in
                let typical = summary.typicalDuration ?? 0
                HStack(spacing: 10) {
                    Text(summary.name)
                        .font(.system(size: 12, weight: summary.id == model.speedLead?.id ? .semibold : .regular))
                        .foregroundStyle(AppTheme.Text.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 150, alignment: .leading)

                    InsightSplitBar(
                        segments: [
                            InsightSplitBarSegment(
                                id: "value",
                                value: typical,
                                color: colors.color(for: summary.name, kind: summary.kind)
                            ),
                            InsightSplitBarSegment(id: "rest", value: max(maximum - typical, 0.0001), color: .clear),
                        ],
                        height: 8
                    )

                    Text(InsightsFormat.latency(typical))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.Text.primary)
                        .frame(minWidth: 62, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Link

    private var hasLink: Bool { fact == .speed }

    @ViewBuilder
    private var link: some View {
        switch fact {
        case .speed:
            InsightsDetailLink(title: "AI Model Performance", color: color, action: onOpenModelPerformance)
        case .mode, .streak:
            EmptyView()
        }
    }
}

private struct InsightsDetailLink: View {
    let title: LocalizedStringKey
    let color: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .offset(x: isHovered ? 2 : 0)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
        }
        .accessibilityHint("Opens the details panel")
    }
}

// MARK: - Activity grid

/// Every day of history as a square, one column per week; busier days are brighter.
/// One Canvas with one hover handler keeps a year of days cheap to draw.
private struct InsightsActivityGrid: View {
    let weeks: [[InsightsSummaryModel.ActivityDay]]
    let color: Color

    @State private var hovered: InsightsSummaryModel.ActivityDay?

    private let cellSize: CGFloat = 13
    private let cellSpacing: CGFloat = 4
    private let labelHeight: CGFloat = 18
    private static let levelOpacity: [Double] = [0, 0.3, 0.52, 0.76, 1]

    private var step: CGFloat { cellSize + cellSpacing }
    private var gridWidth: CGFloat { max(CGFloat(weeks.count) * step - cellSpacing, cellSize) }
    private var gridHeight: CGFloat { 7 * step - cellSpacing }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                canvas
            }
            // Open on the latest weeks; a short history still lines up on the left.
            .defaultScrollAnchor(.trailing, for: .initialOffset)
            .defaultScrollAnchor(.leading, for: .alignment)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                // Fixed height, so hovering never shifts the layout.
                Text(hovered.map(caption(for:)) ?? " ")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: 0)
                legend
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var canvas: some View {
        let labels = monthLabelColumns
        let hoveredID = hovered?.id

        return Canvas { context, _ in
            for (week, label) in labels {
                let text = Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(AppTheme.Text.secondary)
                context.draw(text, at: CGPoint(x: CGFloat(week) * step, y: labelHeight / 2 - 2), anchor: .leading)
            }

            for (week, days) in weeks.enumerated() {
                for (weekday, day) in days.enumerated() where !day.isUpcoming {
                    let rect = CGRect(
                        x: CGFloat(week) * step,
                        y: labelHeight + CGFloat(weekday) * step,
                        width: cellSize,
                        height: cellSize
                    )
                    let shape = Path(roundedRect: rect, cornerRadius: 3.5, style: .continuous)
                    context.fill(shape, with: .color(fill(for: day)))

                    if day.isToday || day.id == hoveredID {
                        let outline = Path(roundedRect: rect.insetBy(dx: 0.6, dy: 0.6), cornerRadius: 3, style: .continuous)
                        let opacity = day.id == hoveredID ? 0.85 : 0.65
                        context.stroke(outline, with: .color(AppTheme.Text.primary.opacity(opacity)), lineWidth: 1.2)
                    }
                }
            }
        }
        .frame(width: gridWidth, height: labelHeight + gridHeight)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                let day = day(at: location)
                if day?.id != hovered?.id {
                    hovered = day
                }
            case .ended:
                if hovered != nil {
                    hovered = nil
                }
            }
        }
    }

    private func day(at location: CGPoint) -> InsightsSummaryModel.ActivityDay? {
        let y = location.y - labelHeight
        guard location.x >= 0, y >= 0 else { return nil }
        let week = Int(location.x / step)
        let weekday = Int(y / step)
        // Ignore the gaps between squares.
        guard location.x - CGFloat(week) * step <= cellSize, y - CGFloat(weekday) * step <= cellSize,
            weeks.indices.contains(week), weeks[week].indices.contains(weekday)
        else {
            return nil
        }
        let day = weeks[week][weekday]
        return day.isUpcoming ? nil : day
    }

    /// Month labels, skipping any that would crowd the previous one.
    private var monthLabelColumns: [(Int, String)] {
        let calendar = DashboardPeriodWindows.dashboardCalendar()
        var labels: [(Int, String)] = []
        var lastLabeledWeek = -10
        var previousMonth: Int?
        for (index, week) in weeks.enumerated() {
            guard let first = week.first else { continue }
            let month = calendar.component(.month, from: first.date)
            if month != previousMonth, index - lastLabeledWeek >= 3 {
                labels.append((index, first.date.formatted(.dateTime.month(.abbreviated))))
                lastLabeledWeek = index
            }
            previousMonth = month
        }
        return labels
    }

    private func fill(for day: InsightsSummaryModel.ActivityDay) -> Color {
        guard day.level > 0 else { return AppTheme.Insights.grid }
        return color.opacity(Self.levelOpacity[min(day.level, Self.levelOpacity.count - 1)])
    }

    private func caption(for day: InsightsSummaryModel.ActivityDay) -> String {
        let date = day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return day.sessions == 0
            ? String(localized: "\(date) · No dictations")
            : String(localized: "\(date) · \(day.sessions) dictations")
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Text("Less")
            ForEach(0..<Self.levelOpacity.count, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(level == 0 ? AppTheme.Insights.grid : color.opacity(Self.levelOpacity[level]))
                    .frame(width: 10, height: 10)
            }
            Text("More")
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(AppTheme.Text.secondary)
        .accessibilityHidden(true)
    }

    private var accessibilitySummary: String {
        let days = weeks.joined().filter { !$0.isUpcoming }
        let active = days.filter { $0.sessions > 0 }.count
        return String(localized: "Daily activity: dictations on \(active) of the last \(days.count) days.")
    }
}
