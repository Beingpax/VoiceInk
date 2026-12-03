import SwiftUI

// MARK: - Tile

extension EnvironmentValues {
    /// The least height for home tiles in a row, so short rows still line up.
    @Entry var dashboardTileMinHeight: CGFloat = 0
}

enum DashboardHomeTileStyle {
    case plain
    case blue
}

struct DashboardHomeTile<Content: View>: View {
    var style: DashboardHomeTileStyle = .plain
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    @Environment(\.dashboardTileMinHeight) private var minHeight

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppTheme.Radius.xlarge, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(shape)
        .background(background)
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .plain:
            AppGroupedCardBackground(cornerRadius: AppTheme.Radius.xlarge)
        case .blue:
            shape
                .fill(LinearGradient(
                    colors: [AppTheme.Dashboard.blue, AppTheme.Dashboard.blueDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(RadialGradient(
                            colors: [AppTheme.OnDark.fillStrong, .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 130
                        ))
                        .frame(width: 260, height: 260)
                        .offset(x: 80, y: -100)
                        .allowsHitTesting(false)
                }
                .clipShape(shape)
                .shadow(color: AppTheme.Dashboard.blue.opacity(0.28), radius: 14, y: 8)
        }
    }
}

struct DashboardHomeTileLabel: View {
    let title: LocalizedStringKey
    var color: Color = AppTheme.Text.secondary

    init(_ title: LocalizedStringKey, color: Color = AppTheme.Text.secondary) {
        self.title = title
        self.color = color
    }

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A coloured dot and a short figure, matching the dot to its part of a bar or chart.
struct DashboardLegendKey: View {
    let color: Color
    let text: String
    var dotSize: CGFloat = 6

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: dotSize, height: dotSize)
            Text(text)
                .monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

struct DashboardHomeFigure: View {
    let value: String
    var unit: String? = nil
    var size: CGFloat = 40
    var color: Color = AppTheme.Text.primary
    var unitColor: Color = AppTheme.Text.secondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.08) {
            Text(value)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .tracking(-size * 0.035)
                .monospacedDigit()
                .foregroundStyle(color)
            if let unit {
                Text(unit)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(unitColor)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

struct DashboardHomeEmptyNote: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(AppTheme.Text.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension LinearGradient {
    static var dashboardBar: LinearGradient {
        LinearGradient(colors: [AppTheme.Dashboard.blueSoft, AppTheme.Dashboard.blue], startPoint: .top, endPoint: .bottom)
    }

    static var dashboardLimeBar: LinearGradient {
        LinearGradient(colors: [AppTheme.Dashboard.lime, AppTheme.Dashboard.limeDeep], startPoint: .top, endPoint: .bottom)
    }
}

/// Grows charts in once when they first appear, unless Reduce Motion is on.
struct DashboardDrawIn: ViewModifier {
    @Binding var isDrawn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.onAppear {
            guard !isDrawn else { return }
            if reduceMotion {
                isDrawn = true
            } else {
                withAnimation(.spring(response: 0.75, dampingFraction: 0.86).delay(0.05)) {
                    isDrawn = true
                }
            }
        }
    }
}

// MARK: - Words per day

/// Words per day, each bar with the same day one week earlier behind it.
struct DashboardWeekChartTile: View {
    let days: [DashboardHomeModel.Day]
    var title: LocalizedStringKey = "Words per day"
    var currentLegend: LocalizedStringKey? = "Last 7 days"
    var previousLegend: LocalizedStringKey? = "Week before"

    @State private var isDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Many bars drop their value labels and label only every few columns.
    private var isDense: Bool { days.count > 12 }
    private var labelStride: Int { isDense ? Int((Double(days.count) / 8).rounded(.up)) : 1 }

    private var showsComparison: Bool {
        currentLegend != nil && previousLegend != nil && days.contains { $0.previousWords > 0 }
    }

    private var maximum: Double {
        let largest = days.map { max($0.words, showsComparison ? $0.previousWords : 0) }.max() ?? 0
        return Double(max(largest, 1))
    }

    var body: some View {
        DashboardHomeTile {
            HStack(spacing: 8) {
                DashboardHomeTileLabel(title)
                Spacer(minLength: 8)
                if showsComparison, let currentLegend, let previousLegend {
                    legend(current: currentLegend, previous: previousLegend)
                }
            }

            HStack(alignment: .bottom, spacing: isDense ? 3 : 8) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    column(day, showsLabel: (days.count - 1 - index) % labelStride == 0)
                }
            }
            .padding(.top, 16)
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: days.map(\.words))
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(accessibilitySummary))
    }

    private func legend(current: LocalizedStringKey, previous: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            legendItem(fill: AnyShapeStyle(LinearGradient.dashboardBar), title: current)
            legendItem(fill: AnyShapeStyle(AppTheme.Dashboard.groove), title: previous)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private func legendItem(fill: AnyShapeStyle, title: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(fill)
                .frame(width: 8, height: 8)
            Text(title)
        }
    }

    private func column(_ day: DashboardHomeModel.Day, showsLabel: Bool) -> some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let labelSpace: CGFloat = isDense ? 4 : 20
                let plotHeight = max(proxy.size.height - labelSpace, 0)
                let ghostHeight = showsComparison ? plotHeight * Double(day.previousWords) / maximum : 0
                let barHeight = plotHeight * Double(day.words) / maximum * (isDrawn ? 1 : 0)
                let ghostWidth = min(proxy.size.width, 46)
                let barWidth = isDense ? max(proxy.size.width * 0.82, 2) : min(proxy.size.width * 0.64, 30)

                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: min(11, ghostWidth / 3), style: .continuous)
                        .fill(AppTheme.Dashboard.groove)
                        .frame(width: ghostWidth, height: ghostHeight)

                    VStack(spacing: 5) {
                        if !isDense {
                            Text(Self.valueText(day.words))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(day.isToday ? AppTheme.Text.primary : AppTheme.Text.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .fixedSize(horizontal: proxy.size.width > 34, vertical: false)
                                .opacity(isDrawn ? 1 : 0)
                        }

                        RoundedRectangle(cornerRadius: min(10, barWidth / 2.6), style: .continuous)
                            .fill(day.isToday ? LinearGradient.dashboardLimeBar : LinearGradient.dashboardBar)
                            .frame(width: barWidth, height: max(barHeight, day.words > 0 ? 4 : 0))
                            .shadow(
                                color: (day.isToday ? AppTheme.Dashboard.limeEdge : AppTheme.Dashboard.blue).opacity(isDense ? 0 : 0.3),
                                radius: 6,
                                y: 5
                            )
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
            }

            Text(showsLabel ? day.label : " ")
                .font(.system(size: isDense ? 10.5 : 11.5, weight: day.isToday ? .bold : .semibold))
                .foregroundStyle(day.isToday ? AppTheme.Text.primary : AppTheme.Text.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: isDense, vertical: false)
        }
        .frame(maxWidth: .infinity)
        .help(Text(helpText(day)))
    }

    private static func valueText(_ words: Int) -> String {
        words >= 10_000 ? Formatters.formattedCompactNumber(words) : Formatters.formattedNumber(words)
    }

    private func helpText(_ day: DashboardHomeModel.Day) -> String {
        let date = day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return String(localized: "\(date): \(Formatters.formattedNumber(day.words)) words")
    }

    private var accessibilitySummary: String {
        days.map { day in
            String(localized: "\(day.label), \(Formatters.formattedNumber(day.words)) words")
        }
        .joined(separator: ", ")
    }
}

// MARK: - Saved

struct DashboardSavedTile: View {
    let allTimeSaved: TimeInterval
    let weekSaved: TimeInterval
    let totalWords: Int
    let canViewInsights: Bool
    let onViewInsights: () -> Void

    var body: some View {
        DashboardHomeTile(style: .blue, padding: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    DashboardHomeTileLabel("Saved with VoiceInk", color: AppTheme.OnDark.textTertiary)
                    DashboardHomeFigure(
                        value: Formatters.formattedSavedTime(allTimeSaved),
                        size: 46,
                        color: AppTheme.OnDark.text
                    )
                }

                Spacer(minLength: 0)

                if weekSaved >= 60 {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(verbatim: "+\(Formatters.formattedSavedTime(weekSaved))")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .tracking(-0.6)
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.Dashboard.lime)
                            .lineLimit(1)
                        Text("last 7 days")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(AppTheme.OnDark.textTertiary)
                    }
                    .padding(.top, 2)
                    .accessibilityElement(children: .combine)
                }
            }

            Text(caption)
                .font(.system(size: 12.5))
                .foregroundStyle(AppTheme.OnDark.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            Spacer(minLength: 14)

            Button(action: onViewInsights) {
                HStack(spacing: 7) {
                    if !canViewInsights {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11, weight: .bold))
                    }
                    canViewInsights ? Text("View Insights") : Text("Insights Locked")
                    if canViewInsights {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12, weight: .bold))
                    }
                }
            }
            .buttonStyle(DashboardLimeButtonStyle(isLocked: !canViewInsights))
            .disabled(!canViewInsights)
            .help(canViewInsights ? Text("View dashboard insights") : Text("Continue using VoiceInk to unlock these stats."))
        }
    }

    private var caption: String {
        let words = Formatters.formattedCompactNumber(totalWords)
        let speed = Formatters.formattedNumber(Int(DashboardTimeSaving.averageTypingSpeedWordsPerMinute))
        return String(localized: "All time: typing your \(words) words at \(speed) wpm, minus the time spent talking.")
    }
}

private struct DashboardLimeButtonStyle: ButtonStyle {
    var isLocked = false

    func makeBody(configuration: Configuration) -> some View {
        DashboardLimeButtonBody(configuration: configuration, isLocked: isLocked)
    }
}

private struct DashboardLimeButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isLocked: Bool

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(isLocked ? AppTheme.OnDark.textSecondary : AppTheme.Dashboard.ink)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background {
                RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                    .fill(isLocked ? AppTheme.OnDark.fill : AppTheme.Dashboard.lime)
                    .brightness(isHovered && !isLocked ? 0.04 : 0)
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Streak

struct DashboardStreakTile: View {
    let days: Int
    let week: [DashboardHomeModel.StreakDay]

    var body: some View {
        DashboardHomeTile {
            HStack {
                DashboardHomeTileLabel("Streak")
                Spacer(minLength: 4)
                Image(systemName: "flame.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(colors: AppTheme.Dashboard.flame, startPoint: .top, endPoint: .bottom)
                    )
                    .opacity(days > 0 ? 1 : 0.3)
                    .shadow(color: AppTheme.Status.warningStrong.opacity(days > 0 ? 0.35 : 0), radius: 5, y: 3)
                    .accessibilityHidden(true)
            }

            DashboardHomeFigure(
                value: Formatters.formattedNumber(days),
                unit: days == 1 ? String(localized: "day") : String(localized: "days")
            )
            .padding(.top, 10)

            Spacer(minLength: 12)

            HStack(spacing: 5) {
                ForEach(week) { day in
                    VStack(spacing: 5) {
                        square(for: day.state)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 22)
                        Text(day.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.Text.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Streak"))
        .accessibilityValue(Text("^[\(days) day](inflect: true)"))
    }

    @ViewBuilder
    private func square(for state: DashboardHomeModel.StreakDay.State) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
        switch state {
        case .active:
            shape.fill(LinearGradient.dashboardBar)
        case .today(let isActive):
            if isActive {
                shape.fill(AppTheme.Dashboard.lime)
                    .overlay(shape.strokeBorder(AppTheme.Dashboard.limeEdge, lineWidth: 1.5))
            } else {
                shape.fill(AppTheme.Dashboard.groove)
                    .overlay(shape.strokeBorder(AppTheme.Dashboard.accentText.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])))
            }
        case .inactive:
            shape.fill(AppTheme.Dashboard.groove)
        }
    }
}

// MARK: - Today

struct DashboardTodayTile: View {
    let words: Int
    let typicalDay: DashboardHomeDetails.TypicalDay?

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Today")

            DashboardHomeFigure(
                value: Formatters.formattedNumber(words),
                unit: words == 1 ? String(localized: "word") : String(localized: "words"),
                size: 34
            )
            .padding(.top, 10)

            Spacer(minLength: 12)

            if let typicalDay {
                scale(typicalDay)

                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(AppTheme.Text.primary)
                        .frame(width: 2, height: 10)
                    Text("Typical day \(Formatters.formattedNumber(typicalDay.typical))")
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .lineLimit(1)
                .padding(.top, 8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The bar ends at the best day, so a full bar means a record.
    private func scale(_ day: DashboardHomeDetails.TypicalDay) -> some View {
        let best = max(day.best, words, 1)

        return GeometryReader { proxy in
            let x: (Int) -> CGFloat = { proxy.size.width * min(Double($0) / Double(best), 1) }
            let midY = proxy.size.height / 2
            let knobX = min(max(x(words), 7), proxy.size.width - 7)

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(AppTheme.Dashboard.groove)
                    .frame(width: proxy.size.width, height: 9)
                    .position(x: proxy.size.width / 2, y: midY)

                if words > 0 {
                    Capsule()
                        .fill(LinearGradient(
                            colors: [AppTheme.Dashboard.blueSoft, AppTheme.Dashboard.blue],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: knobX, height: 9)
                        .position(x: knobX / 2, y: midY)
                }

                RoundedRectangle(cornerRadius: 1)
                    .fill(AppTheme.Text.primary)
                    .frame(width: 2, height: 20)
                    .position(x: x(day.typical), y: midY)

                Circle()
                    .fill(AppTheme.Dashboard.lime)
                    .overlay(Circle().strokeBorder(AppTheme.Dashboard.ink, lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .position(x: knobX, y: midY)
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}

// MARK: - Apps

struct DashboardAppsTile: View {
    let apps: [DashboardHomeModel.App]

    @State private var visuals: [String: InsightsAppVisual] = [:]
    @State private var isDrawn = false

    private var bundleIDs: [String] { apps.map(\.bundleID) }

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Where your words went")

            if apps.isEmpty {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "The apps you dictate into will show up here.")
                Spacer(minLength: 0)
            } else {
                // Shares of words with a known app, so older dictations don't shrink the bars.
                let top = max(apps.first?.share ?? 1, 0.0001)
                VStack(spacing: 10) {
                    ForEach(apps) { app in
                        row(app, fraction: app.share / top)
                    }
                }
                .padding(.top, 14)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .task(id: bundleIDs) {
            visuals = InsightsAppVisuals.cached(bundleIDs)
            visuals = await InsightsAppVisuals.load(bundleIDs)
        }
    }

    private func row(_ app: DashboardHomeModel.App, fraction: Double) -> some View {
        let visual = visuals[app.bundleID]
        let tint = visual?.tint ?? InsightsAppVisuals.placeholderTint

        return HStack(spacing: 10) {
            Group {
                if let icon = visual?.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                } else {
                    RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                        .fill(tint)
                        .overlay(
                            Text(verbatim: String(app.name.prefix(1)))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.OnDark.text)
                        )
                        .padding(1)
                }
            }
            .frame(width: 22, height: 22)

            Text(app.name)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)
                .frame(width: 78, alignment: .leading)

            Capsule()
                .fill(AppTheme.Dashboard.groove)
                .frame(height: 9)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(tint)
                            .frame(width: max(proxy.size.width * fraction * (isDrawn ? 1 : 0), 9))
                    }
                }

            Text(Self.shareText(app.share))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(AppTheme.Text.secondary)
                .lineLimit(1)
                .frame(minWidth: 38, alignment: .trailing)
                .help(Text("\(Formatters.formattedNumber(app.words)) words"))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(app.name), \(Self.shareText(app.share)) of your words"))
    }

    /// "41%", or "<1%" so a small app never reads as zero.
    private static func shareText(_ share: Double) -> String {
        share > 0 && share < 0.005 ? "<" + InsightsFormat.percent(0.01) : InsightsFormat.percent(share)
    }
}

// MARK: - Typical wait

struct DashboardWaitTile: View {
    let wait: DashboardHomeModel.Wait?

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Typical wait")

            if let wait {
                figure(wait.typical)
                    .padding(.top, 10)

                Spacer(minLength: 12)

                comparisonBar(wait)

                VStack(alignment: .leading, spacing: 3) {
                    if let withoutAI = wait.withoutAI {
                        DashboardLegendKey(color: AppTheme.Dashboard.blue, text: String(localized: "No AI \(InsightsFormat.latency(withoutAI))"))
                    }
                    if let withAI = wait.withAI {
                        DashboardLegendKey(color: AppTheme.Dashboard.limeDeep, text: String(localized: "With AI \(InsightsFormat.latency(withAI))"))
                    }
                }
                .padding(.top, 8)
            } else {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "No timed dictations yet.")
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func figure(_ total: TimeInterval) -> some View {
        if total < 60 {
            DashboardHomeFigure(
                value: total.formatted(.number.precision(.fractionLength(total < 10 ? 2 : 1))),
                unit: String(localized: "sec")
            )
        } else {
            DashboardHomeFigure(value: InsightsFormat.latency(total), size: 26)
        }
    }

    /// The whole bar is the wait with AI and the blue part without, so lime is what AI adds.
    private func comparisonBar(_ wait: DashboardHomeModel.Wait) -> some View {
        GeometryReader { proxy in
            if let withoutAI = wait.withoutAI, let withAI = wait.withAI, withAI > withoutAI {
                let gap: CGFloat = 2
                let width = max(proxy.size.width - gap, 0)
                HStack(spacing: gap) {
                    Capsule().fill(AppTheme.Dashboard.blue)
                        .frame(width: max(width * withoutAI / withAI, 4))
                    Capsule().fill(AppTheme.Dashboard.lime)
                        .frame(minWidth: 4)
                }
            } else {
                Capsule().fill(wait.withoutAI == nil ? AppTheme.Dashboard.lime : AppTheme.Dashboard.blue)
            }
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}
