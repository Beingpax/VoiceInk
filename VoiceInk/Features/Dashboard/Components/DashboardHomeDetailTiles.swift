import SwiftUI

private enum DetailPalette {
    static var mist: Color { AppTheme.Dashboard.blueSoft.opacity(0.42) }
}

private func percentText(_ fraction: Double) -> String {
    InsightsFormat.percent(fraction)
}

// MARK: - Pages written

struct DashboardPagesTile: View {
    let words: Int

    private var pages: Double { Double(words) / Double(DashboardHomeDetails.wordsPerPage) }

    var body: some View {
        DashboardHomeTile(padding: 0) {
            ZStack(alignment: .topLeading) {
                if words > 0 {
                    PageFan(pages: pages)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 0) {
                    DashboardHomeTileLabel("Pages written")

                    DashboardHomeFigure(
                        value: pages.formatted(.number.precision(.fractionLength(0...1))),
                        unit: pages >= 0.95 && pages < 1.05 ? String(localized: "page") : String(localized: "pages")
                    )
                    .padding(.top, 10)

                    Text(words > 0 ? String(localized: "\(Formatters.formattedNumber(words)) words") : String(localized: "No dictations yet."))
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .padding(.top, 4)
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PageFan: View {
    let pages: Double

    @State private var isOpen = false
    @State private var hovered: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let step = 5.0
    private static let maximumSheets = 21
    private static let lineWidths: [CGFloat] = [20, 32, 26, 30, 22, 28, 31]

    private var fullPages: Int { Int(pages) }
    private var hasPartial: Bool { pages - Double(fullPages) >= 0.05 || fullPages == 0 }
    private var totalSheets: Int { fullPages + (hasPartial ? 1 : 0) }

    var body: some View {
        GeometryReader { proxy in
            // Laid out for a 272-point tile and scaled to fit.
            let scale = min(max(proxy.size.width / 272, 0.7), 1.25)
            let count = min(totalSheets, Self.fittingSheets(width: proxy.size.width, scale: scale))
            let firstPage = totalSheets - count + 1

            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    let isPartial = hasPartial && index == count - 1
                    let angle = (Double(index) - Double(count - 1) / 2) * Self.step

                    sheet(
                        index: index,
                        count: count,
                        page: firstPage + index,
                        isPartial: isPartial,
                        scale: scale
                    )
                    .frame(width: 50 * scale, height: 100 * scale)
                    // Hover follows the sheet itself, before it's rotated and placed in the tile.
                    .contentShape(RoundedRectangle(cornerRadius: 7 * scale, style: .continuous))
                    .onHover { inside in
                        if inside {
                            hovered = index
                        } else if hovered == index {
                            hovered = nil
                        }
                    }
                    .help(Text(helpText(page: firstPage + index, isPartial: isPartial)))
                    .offset(y: isOpen ? (hovered == index ? -12 * scale : 0) : 30 * scale)
                    .rotationEffect(.degrees(isOpen ? angle : 0), anchor: UnitPoint(x: 0.5, y: 1.76))
                    .opacity(isOpen ? 1 : 0)
                    .position(x: proxy.size.width / 2, y: proxy.size.height - 16 * scale)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.8).delay(0.05 + Double(index) * 0.035),
                        value: isOpen
                    )
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.6), value: hovered)
                }
            }
            // One flattened layer instead of a shadowed layer per sheet.
            .drawingGroup()
        }
        .onAppear { isOpen = true }
    }

    /// The most sheets that fit at the design's spacing with the outermost corners inside the tile.
    private static func fittingSheets(width: CGFloat, scale: CGFloat) -> Int {
        let reach = 176 * scale
        let halfSheet = 25 * scale
        let limit = width / 2 - 10
        for count in stride(from: maximumSheets, to: 1, by: -1) {
            let angle = Double(count - 1) / 2 * step * .pi / 180
            if reach * sin(angle) + halfSheet * cos(angle) <= limit {
                return count
            }
        }
        return 1
    }

    private func sheet(index: Int, count: Int, page: Int, isPartial: Bool, scale: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7 * scale, style: .continuous)
        let isMarker = page.isMultiple(of: 5)
        let tint = isPartial ? 0 : (1 - Double(index) / Double(max(count - 2, 1))) * 0.55

        return ZStack(alignment: .topLeading) {
            shape.fill(isPartial ? AppTheme.Dashboard.lime : AppTheme.Dashboard.paper)
            shape.fill(AppTheme.Dashboard.groove.opacity(max(tint, 0)))
            shape.strokeBorder(isPartial ? AppTheme.Dashboard.limeEdge : AppTheme.GroupedCard.border, lineWidth: 1)

            VStack(alignment: .leading, spacing: 4.5 * scale) {
                ForEach(0..<(isPartial ? 3 : 7), id: \.self) { line in
                    Capsule()
                        .fill(lineColor(line: line, isPartial: isPartial, isMarker: isMarker))
                        .frame(width: (isPartial && line == 2 ? 12 : Self.lineWidths[line]) * scale, height: 3 * scale)
                }
            }
            .padding(.leading, 8 * scale)
            .padding(.top, 11 * scale)
        }
        .compositingGroup()
        .shadow(color: AppTheme.Dashboard.ink.opacity(0.10), radius: 1.5, y: 1)
        .shadow(color: AppTheme.Dashboard.ink.opacity(0.06), radius: 8, y: 4)
    }

    private func lineColor(line: Int, isPartial: Bool, isMarker: Bool) -> Color {
        if isPartial { return AppTheme.Dashboard.ink.opacity(0.45) }
        guard line == 0 else { return AppTheme.Dashboard.paperLine }
        return isMarker
            ? AppTheme.Dashboard.blue
            : AppTheme.Dashboard.blueSoft.mix(with: AppTheme.Dashboard.groove, by: 0.45)
    }

    private func helpText(page: Int, isPartial: Bool) -> String {
        guard isPartial else { return String(localized: "Page \(page)") }
        let written = InsightsFormat.percent(pages - Double(fullPages))
        return String(localized: "Page \(page) · \(written) written")
    }
}

// MARK: - AI enhancement

struct DashboardEnhancementTile: View {
    let enhanced: Int
    let sessions: Int

    @State private var isDrawn = false

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("AI enhancement")

            if sessions > 0 {
                let fraction = Double(enhanced) / Double(sessions)

                DashboardHugeFigure(value: Formatters.formattedNumber(Int((fraction * 100).rounded())), unit: "%")
                    .padding(.top, 6)

                Spacer(minLength: 12)

                DashboardFatBar(fraction: fraction * (isDrawn ? 1 : 0))

                DashboardBarFooter {
                    DashboardCount(value: enhanced, label: "enhanced")
                } trailing: {
                    DashboardCount(value: sessions - enhanced, label: "raw")
                }
            } else {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "No dictations yet.")
                Spacer(minLength: 0)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .accessibilityElement(children: .combine)
    }
}

struct DashboardHugeFigure: View {
    let value: String
    let unit: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .tracking(-3)
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.primary)
            Text(unit)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .tracking(-0.5)
                .foregroundStyle(AppTheme.Text.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

private struct DashboardFatBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            let knob: CGFloat = 18
            let width = proxy.size.width * min(max(fraction, 0), 1)
            // Keep the knob inside the track with the fill under it, so small shares still read as a bar.
            let knobX = min(max(width, knob / 2), proxy.size.width - knob / 2)
            let fillWidth = fraction > 0 ? max(width, knobX) : 0
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(AppTheme.Dashboard.groove)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(
                        colors: [AppTheme.Dashboard.blueSoft, AppTheme.Dashboard.blue],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .frame(width: fillWidth)
                    .shadow(color: AppTheme.Dashboard.blue.opacity(0.4), radius: 6, y: 4)
                Circle()
                    .fill(AppTheme.Dashboard.lime)
                    .overlay(Circle().strokeBorder(AppTheme.Dashboard.ink, lineWidth: 3))
                    .frame(width: knob, height: knob)
                    .offset(x: knobX - knob / 2)
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

private struct DashboardBarFooter<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack {
            leading()
            Spacer(minLength: 6)
            trailing()
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .padding(.top, 10)
    }
}

private struct DashboardCount: View {
    let value: Int
    let label: LocalizedStringKey
    var color: Color = AppTheme.Text.primary

    var body: some View {
        HStack(spacing: 3) {
            Text(Formatters.formattedNumber(value))
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
            Text(label)
        }
    }
}

// MARK: - Reliability

struct DashboardReliabilityTile: View {
    let reliability: DashboardHomeDetails.Reliability?
    var emptyText: LocalizedStringKey = "Nothing recorded in the last 7 days."

    @State private var isDrawn = false

    private static let failedColor = Color(nsColor: .systemRed)

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Reliability")

            if let reliability, let rate = reliability.successRate {
                DashboardHugeFigure(value: (rate * 100).formatted(.number.precision(.fractionLength(0...1))), unit: "%")
                    .padding(.top, 6)

                RecordingDots(source: source(reliability), isDrawn: isDrawn)
                    .frame(maxHeight: .infinity)
                    .padding(.top, 12)
                    .accessibilityHidden(true)

                DashboardBarFooter {
                    DashboardCount(
                        value: reliability.problems,
                        label: "failed",
                        color: reliability.problems > 0 ? Self.failedColor : AppTheme.Text.primary
                    )
                    .help(Text("\(reliability.failed) in transcription, \(reliability.enhancementFailed) in AI enhancement"))
                } trailing: {
                    if reliability.canceled > 0 {
                        Text("\(reliability.canceled) cancelled")
                    }
                }
            } else {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: emptyText)
                Spacer(minLength: 0)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .accessibilityElement(children: .combine)
    }

    /// The recordings in order when their times are known, else just how many of each.
    private func source(_ reliability: DashboardHomeDetails.Reliability) -> RecordingDots.Source {
        guard reliability.outcomes.isEmpty else { return .timeline(reliability.outcomes) }
        return .counts(
            finished: max(reliability.completed - reliability.enhancementFailed, 0),
            enhancementFailed: reliability.enhancementFailed,
            failed: reliability.failed
        )
    }
}

/// One dot per recording, filled from the bottom. When crowded, a timeline dot shows the worst
/// of a few recordings, and counts are scaled down to the dots that fit.
private struct RecordingDots: View {
    typealias Outcome = DashboardHomeDetails.Reliability.Outcome

    enum Source {
        /// Every recording in time order.
        case timeline([Outcome])
        /// How many of each, with no order. Problems are spread evenly rather than shown as recent.
        case counts(finished: Int, enhancementFailed: Int, failed: Int)
    }

    let source: Source
    let isDrawn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dotSize: CGFloat = 8
    private static let gap: CGFloat = 5
    /// Room for a problem dot's halo and the spring overshoot, which `drawingGroup` would clip.
    private static let inset: CGFloat = 3.5

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width - Self.inset * 2, 0)
            let height = max(proxy.size.height - Self.inset * 2, 0)
            let columns = max(Int((width + Self.gap) / (Self.dotSize + Self.gap)), 1)
            // Count rows at the stretched dot size, or the top row spills out.
            let size = max(min((width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns), height), 1)
            let rows = max(Int((height + Self.gap) / (size + Self.gap)), 1)
            let cells = Self.cells(source, capacity: columns * rows)
            let usedRows = (cells.count + columns - 1) / columns
            let top = Self.inset + height - CGFloat(usedRows) * (size + Self.gap) + Self.gap

            ZStack(alignment: .topLeading) {
                ForEach(Array(cells.enumerated()), id: \.offset) { index, outcome in
                    dot(outcome, size: size)
                        .scaleEffect(isDrawn ? 1 : 0.3)
                        .opacity(isDrawn ? 1 : 0)
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.6).delay(0.05 + Double(index) * 0.01),
                            value: isDrawn
                        )
                        .position(
                            x: Self.inset + CGFloat(index % columns) * (size + Self.gap) + size / 2,
                            y: top + CGFloat(index / columns) * (size + Self.gap) + size / 2
                        )
                }
            }
            .drawingGroup()
        }
        // Grow past the given space by the inset, so the dots still line up with the text.
        .padding(-Self.inset)
    }

    @ViewBuilder
    private func dot(_ outcome: Outcome, size: CGFloat) -> some View {
        switch outcome {
        case .finished:
            Circle()
                .fill(LinearGradient.dashboardBar)
                .frame(width: size, height: size)
        case .failed, .enhancementFailed:
            let color = outcome == .failed ? Color(nsColor: .systemRed) : Color(nsColor: .systemOrange)
            Circle()
                .fill(color)
                .background(Circle().fill(color.opacity(0.22)).padding(-2.5))
                .frame(width: size, height: size)
        }
    }

    private static func cells(_ source: Source, capacity: Int) -> [Outcome] {
        switch source {
        case .timeline(let outcomes):
            return cells(outcomes, capacity: capacity)
        case .counts(let finished, let enhancementFailed, let failed):
            return cells(finished: finished, enhancementFailed: enhancementFailed, failed: failed, capacity: capacity)
        }
    }

    /// Problems keep at least one dot each, so a single failure among thousands still shows.
    private static func cells(finished: Int, enhancementFailed: Int, failed: Int, capacity: Int) -> [Outcome] {
        let total = finished + enhancementFailed + failed
        guard total > 0, capacity > 0 else { return [] }
        let count = min(total, capacity)

        func scaled(_ value: Int) -> Int {
            value > 0 ? max(Int((Double(value) / Double(total) * Double(count)).rounded()), 1) : 0
        }
        let red = min(scaled(failed), count)
        let orange = min(scaled(enhancementFailed), count - red)
        let problems = Array(repeating: Outcome.failed, count: red) + Array(repeating: .enhancementFailed, count: orange)

        var cells = Array(repeating: Outcome.finished, count: count)
        for (index, problem) in problems.enumerated() {
            let position = Int((Double(index) + 0.5) * Double(count) / Double(problems.count))
            cells[min(position, count - 1)] = problem
        }
        return cells
    }

    private static func cells(_ outcomes: [Outcome], capacity: Int) -> [Outcome] {
        guard outcomes.count > capacity, capacity > 0 else { return outcomes }
        let groupSize = (outcomes.count + capacity - 1) / capacity
        return stride(from: 0, to: outcomes.count, by: groupSize).map { start in
            let group = outcomes[start..<min(start + groupSize, outcomes.count)]
            if group.contains(.failed) { return .failed }
            return group.contains(.enhancementFailed) ? .enhancementFailed : .finished
        }
    }
}

// MARK: - Modes

/// Where the words went by mode: the leading mode, one ribbon split by share, the modes with
/// their words, and which mode has the longest dictations.
struct DashboardModesTile: View {
    let modes: [InsightModeWords]

    @State private var isDrawn = false

    private static let maximumRows = 5
    private static let gap: CGFloat = 3
    private static let minimumSegment: CGFloat = 6
    /// Segments narrower than this don't print their share.
    private static let minimumLabelWidth: CGFloat = 40

    private struct Row: Identifiable {
        let index: Int
        let name: String
        let words: Int

        var id: Int { index }
        /// Lime needs dark text; the blues and greys take white.
        var isLight: Bool { index == 1 }
    }

    /// The modes with the most words, with the rest folded into the last row.
    private var rows: [Row] {
        var all = modes.map { (name: $0.name, words: $0.words) }
        if all.count > Self.maximumRows {
            let rest = all.dropFirst(Self.maximumRows - 1).reduce(0) { $0 + $1.words }
            all = Array(all.prefix(Self.maximumRows - 1)) + [(name: String(localized: "Other"), words: rest)]
        }
        return all.enumerated().map { Row(index: $0.offset, name: $0.element.name, words: $0.element.words) }
    }

    /// The mode with the most words per dictation, once there are at least two to compare.
    private var longest: (name: String, wordsPerDictation: Int)? {
        let timed = modes.filter { $0.sessions > 0 }
        guard timed.count > 1,
              let mode = timed.max(by: { Double($0.words) / Double($0.sessions) < Double($1.words) / Double($1.sessions) })
        else { return nil }
        return (mode.name, Int((Double(mode.words) / Double(mode.sessions)).rounded()))
    }

    private static func fill(at index: Int) -> AnyShapeStyle {
        switch index {
        case 0: return AnyShapeStyle(LinearGradient(
            colors: [AppTheme.Dashboard.blue, AppTheme.Dashboard.blueDeep],
            startPoint: .leading,
            endPoint: .trailing
        ))
        case 1: return AnyShapeStyle(AppTheme.Dashboard.lime)
        case 2: return AnyShapeStyle(AppTheme.Dashboard.blueSoft)
        case 3: return AnyShapeStyle(AppTheme.Dashboard.violet)
        default: return AnyShapeStyle(Color(nsColor: .systemGray))
        }
    }

    var body: some View {
        let rows = self.rows
        let total = rows.reduce(0) { $0 + $1.words }

        DashboardHomeTile {
            HStack(alignment: .firstTextBaseline) {
                DashboardHomeTileLabel("Modes")
                Spacer(minLength: 8)
                if total > 0 {
                    Text(String(localized: "\(Formatters.formattedNumber(total)) words"))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }
            }

            if let lead = rows.first, total > 0 {
                headline(lead, fraction: Double(lead.words) / Double(total))
                    .padding(.top, 8)

                ribbon(rows, total: total)
                    .padding(.top, 14)

                legend(rows, total: total)
                    .padding(.top, 12)

                Spacer(minLength: 12)

                if let longest {
                    footnote(longest)
                }
            } else {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "Dictate with a mode to see where your words go.")
                Spacer(minLength: 0)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
    }

    // MARK: Headline

    private func headline(_ lead: Row, fraction: Double) -> some View {
        let name = Text(lead.name).foregroundStyle(AppTheme.Dashboard.accentText)
        let share = Text(InsightsFormat.percent(fraction))

        return Text(
            "\(name) carries \(share) of what you say",
            comment: "Modes tile headline. The first argument is a mode name such as 'Email', the second a share such as '41%'."
        )
        .font(.system(size: 17, weight: .bold))
        .tracking(-0.3)
        .foregroundStyle(AppTheme.Text.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    // MARK: Ribbon

    private func ribbon(_ rows: [Row], total: Int) -> some View {
        GeometryReader { proxy in
            let available = max(proxy.size.width - Self.gap * CGFloat(rows.count - 1), 0)
            let widths = Self.widths(rows, total: total, available: available)

            HStack(spacing: Self.gap) {
                ForEach(rows) { row in
                    segment(row, fraction: Double(row.words) / Double(total), width: widths[row.index])
                }
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .mask(alignment: .leading) {
                Rectangle().frame(width: proxy.size.width * (isDrawn ? 1 : 0))
            }
        }
        .frame(height: 30)
        .accessibilityHidden(true)
    }

    private func segment(_ row: Row, fraction: Double, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Self.fill(at: row.index))
            .frame(width: width)
            .overlay(alignment: .leading) {
                if width >= Self.minimumLabelWidth {
                    Text(InsightsFormat.percent(fraction))
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(row.isLight ? AppTheme.Dashboard.ink : Color.white)
                        .lineLimit(1)
                        .padding(.leading, 9)
                }
            }
            .help(Text("\(row.name): \(InsightsFormat.percent(fraction)) of your words"))
    }

    /// Each row's share of `available`, with no segment thinner than `minimumSegment`.
    private static func widths(_ rows: [Row], total: Int, available: CGFloat) -> [CGFloat] {
        let raw = rows.map { available * CGFloat($0.words) / CGFloat(max(total, 1)) }
        let deficit = raw.reduce(0) { $0 + max(minimumSegment - $1, 0) }
        let large = raw.filter { $0 >= minimumSegment }.reduce(0, +)
        let shrink = large > 0 ? max(large - deficit, 0) / large : 1
        return raw.map { $0 < minimumSegment ? minimumSegment : $0 * shrink }
    }

    // MARK: Legend

    /// Two columns, filled top to bottom so the order reads like the ribbon.
    private func legend(_ rows: [Row], total: Int) -> some View {
        let split = (rows.count + 1) / 2
        return HStack(alignment: .top, spacing: 36) {
            legendColumn(rows.prefix(split), total: total)
            legendColumn(rows.dropFirst(split), total: total)
        }
    }

    private func legendColumn(_ rows: ArraySlice<Row>, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Self.fill(at: row.index))
                        .frame(width: 9, height: 9)
                    Text(row.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AppTheme.Text.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(row.name)
                    Spacer(minLength: 6)
                    Text(Formatters.formattedCompactNumber(row.words))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(row.name), \(InsightsFormat.percent(Double(row.words) / Double(total))) of your words"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: Footnote

    private func footnote(_ longest: (name: String, wordsPerDictation: Int)) -> some View {
        let name = Text(longest.name).fontWeight(.semibold).foregroundStyle(AppTheme.Text.primary)

        return HStack(spacing: 8) {
            Circle()
                .fill(AppTheme.Dashboard.lime)
                .overlay(Circle().strokeBorder(AppTheme.Dashboard.limeEdge, lineWidth: 2))
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(
                "Longest dictations in \(name), about \(longest.wordsPerDictation) words each.",
                comment: "Modes tile footnote. The first argument is a mode name such as 'Notes', the second the average words per dictation in it."
            )
            .font(.system(size: 12))
            .foregroundStyle(AppTheme.Text.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
    }
}

// MARK: - Dayparts

struct DashboardDaypartsTile: View {
    let dayparts: [DashboardHomeDetails.Daypart]

    @State private var isDrawn = false

    private func fill(for kind: DashboardHomeDetails.Daypart.Kind) -> AnyShapeStyle {
        switch kind {
        case .morning: return AnyShapeStyle(LinearGradient.dashboardBar)
        case .afternoon: return AnyShapeStyle(AppTheme.Dashboard.blueSoft)
        case .evening: return AnyShapeStyle(AppTheme.Dashboard.lime)
        case .night: return AnyShapeStyle(DetailPalette.mist)
        }
    }

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Dayparts")

            if dayparts.isEmpty {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "When you dictate shows up here.")
                Spacer(minLength: 0)
            } else {
                let largest = max(dayparts.map(\.fraction).max() ?? 1, 0.01)
                HStack(spacing: 7) {
                    ForEach(dayparts) { part in
                        column(part, height: part.fraction / largest)
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.top, 12)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
    }

    private func column(_ part: DashboardHomeDetails.Daypart, height: Double) -> some View {
        let isLight = part.kind == .evening || part.kind == .night

        return GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AppTheme.Dashboard.groove)

                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(fill(for: part.kind))
                    .frame(height: proxy.size.height * height * 0.86 * (isDrawn ? 1 : 0))

                VStack {
                    Image(systemName: part.kind.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .padding(.top, 8)
                    Spacer(minLength: 0)
                    Text(percentText(part.fraction))
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            height > 0.2
                                ? (isLight ? AppTheme.Dashboard.ink : Color.white)
                                : AppTheme.Text.primary
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.bottom, 7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .help(Text("\(part.kind.title): \(percentText(part.fraction)) of your words"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(part.kind.title), \(percentText(part.fraction))"))
    }
}
