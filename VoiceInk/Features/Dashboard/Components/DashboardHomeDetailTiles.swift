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
            // The knob's centre stays inside the track, and the fill always runs under it, so a
            // small share still reads as a short bar rather than a knob hanging off the edge.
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

    @State private var isDrawn = false

    private static let failedColor = Color(nsColor: .systemRed)

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Reliability")

            if let reliability, let rate = reliability.successRate {
                DashboardHugeFigure(value: (rate * 100).formatted(.number.precision(.fractionLength(0...1))), unit: "%")
                    .padding(.top, 6)

                RecordingDots(outcomes: outcomes(reliability), isDrawn: isDrawn)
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
                DashboardHomeEmptyNote(text: "Nothing recorded this week yet.")
                Spacer(minLength: 0)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .accessibilityElement(children: .combine)
    }

    /// The recordings in order, or problems last when older stats have no timings.
    private func outcomes(_ reliability: DashboardHomeDetails.Reliability) -> [DashboardHomeDetails.Reliability.Outcome] {
        guard reliability.outcomes.isEmpty else { return reliability.outcomes }
        return Array(repeating: .finished, count: reliability.completed - reliability.enhancementFailed)
            + Array(repeating: .enhancementFailed, count: reliability.enhancementFailed)
            + Array(repeating: .failed, count: reliability.failed)
    }
}

/// One dot per recording, filling rows from the bottom of the space it's given. With more
/// recordings than dots fit, each dot stands for a few in a row and shows the worst of them.
private struct RecordingDots: View {
    typealias Outcome = DashboardHomeDetails.Reliability.Outcome

    let outcomes: [Outcome]
    let isDrawn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dotSize: CGFloat = 8
    private static let gap: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            let columns = max(Int((proxy.size.width + Self.gap) / (Self.dotSize + Self.gap)), 1)
            let rows = max(Int((proxy.size.height + Self.gap) / (Self.dotSize + Self.gap)), 1)
            let cells = Self.cells(outcomes, capacity: columns * rows)
            let size = (proxy.size.width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
            let usedRows = (cells.count + columns - 1) / columns
            let top = proxy.size.height - CGFloat(usedRows) * (size + Self.gap) + Self.gap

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
                            x: CGFloat(index % columns) * (size + Self.gap) + size / 2,
                            y: top + CGFloat(index / columns) * (size + Self.gap) + size / 2
                        )
                }
            }
            .drawingGroup()
        }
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

// MARK: - Words per dictation

struct DashboardModeLengthTile: View {
    let lengths: [DashboardHomeDetails.ModeLength]

    @State private var isDrawn = false

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Words per dictation")

            if lengths.isEmpty {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "Dictate with a mode to compare lengths.")
                Spacer(minLength: 0)
            } else {
                let longest = Double(max(lengths.first?.wordsPerDictation ?? 1, 1))
                VStack(spacing: 12) {
                    ForEach(lengths) { mode in
                        row(mode, fraction: Double(mode.wordsPerDictation) / longest, isShortest: mode.id == lengths.last?.id && lengths.count > 1)
                    }
                }
                .padding(.top, 16)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
    }

    private func row(_ mode: DashboardHomeDetails.ModeLength, fraction: Double, isShortest: Bool) -> some View {
        HStack(spacing: 8) {
            Text(mode.name)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 120, alignment: .leading)
                .help(mode.name)

            GeometryReader { proxy in
                let x = max(proxy.size.width * fraction * (isDrawn ? 1 : 0), 5.5)
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.Dashboard.groove).frame(height: 2)
                    Capsule().fill(AppTheme.Dashboard.blue).frame(width: x, height: 2)
                    Circle()
                        .fill(isShortest ? AppTheme.Dashboard.lime : AppTheme.Dashboard.blue)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(AppTheme.GroupedCard.fill, lineWidth: 2.5))
                        .offset(x: x - 5.5)
                }
                .frame(height: proxy.size.height)
            }
            .frame(height: 12)

            Text(Formatters.formattedNumber(mode.wordsPerDictation))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(AppTheme.Text.secondary)
                .frame(minWidth: 26, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(mode.name), \(mode.wordsPerDictation) words per dictation"))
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
