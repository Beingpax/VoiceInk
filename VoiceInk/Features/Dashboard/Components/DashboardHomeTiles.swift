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
            .font(.callout.weight(.semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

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
        .font(.subheadline.weight(.medium))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

struct DashboardHomeFigure: View {
    let value: String
    var unit: String? = nil
    var size: CGFloat = DisplayFontSize.medium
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
            .font(.callout)
            .foregroundStyle(AppTheme.Text.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension LinearGradient {
    static var dashboardBar: LinearGradient {
        LinearGradient(colors: [AppTheme.Dashboard.blueSoft, AppTheme.Dashboard.blue], startPoint: .top, endPoint: .bottom)
    }

    static var dashboardHighlightBar: LinearGradient {
        LinearGradient(colors: [AppTheme.Dashboard.highlight, AppTheme.Dashboard.highlightDeep], startPoint: .top, endPoint: .bottom)
    }
}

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
                    .font(.title2.weight(.semibold))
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
                            .font(.caption.weight(.semibold))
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
                shape.fill(AppTheme.Dashboard.highlight)
                    .overlay(shape.strokeBorder(AppTheme.Dashboard.highlightEdge, lineWidth: 1.5))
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
                size: DisplayFontSize.medium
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
                .font(.caption.weight(.medium))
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
                    .fill(AppTheme.Dashboard.highlight)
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
    /// All-time words with a known app; below the minimum the tile shows a placeholder.
    let trackedWords: Int

    @State private var visuals: [String: InsightsAppVisual] = [:]
    @State private var isDrawn = false

    private var bundleIDs: [String] { apps.map(\.bundleID) }

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Where your words went")

            if trackedWords < DashboardHomeModel.minimumTrackedWords {
                collecting
            } else if apps.isEmpty {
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

    /// Faded rows and progress toward the minimum, since older dictations have no app.
    private var collecting: some View {
        let minimum = DashboardHomeModel.minimumTrackedWords
        let progress = min(Double(trackedWords) / Double(minimum), 1)

        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 10) {
                ForEach([0.9, 0.55, 0.3], id: \.self) { fraction in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                            .fill(AppTheme.Dashboard.groove)
                            .frame(width: 22, height: 22)
                        Capsule()
                            .fill(AppTheme.Dashboard.groove)
                            .frame(width: 78, height: 9)
                        GeometryReader { proxy in
                            Capsule()
                                .fill(AppTheme.Dashboard.groove)
                                .frame(width: proxy.size.width * fraction, height: 9)
                        }
                        .frame(height: 9)
                    }
                }
            }
            .padding(.top, 14)
            .accessibilityHidden(true)

            Spacer(minLength: 14)

            Text("Keep dictating to see where your words go.")
                .font(.callout)
                .foregroundStyle(AppTheme.Text.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Capsule()
                    .fill(AppTheme.Dashboard.groove)
                    .frame(height: 6)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(AppTheme.Dashboard.blue)
                                .frame(width: max(proxy.size.width * progress * (isDrawn ? 1 : 0), 6))
                        }
                    }
                Text("\(Formatters.formattedNumber(trackedWords)) of \(Formatters.formattedNumber(minimum)) words")
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.top, 8)
        }
        .accessibilityElement(children: .combine)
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
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(AppTheme.OnDark.text)
                        )
                        .padding(1)
                }
            }
            .frame(width: 22, height: 22)

            Text(app.name)
                .font(.callout.weight(.medium))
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
                .font(.system(.subheadline, design: .monospaced, weight: .semibold))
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
                        DashboardLegendKey(color: AppTheme.Dashboard.highlightDeep, text: String(localized: "With AI \(InsightsFormat.latency(withAI))"))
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

    /// The whole bar is the wait with AI and the blue part without, so the highlight is what AI adds.
    private func comparisonBar(_ wait: DashboardHomeModel.Wait) -> some View {
        GeometryReader { proxy in
            if let withoutAI = wait.withoutAI, let withAI = wait.withAI, withAI > withoutAI {
                let gap: CGFloat = 2
                let width = max(proxy.size.width - gap, 0)
                HStack(spacing: gap) {
                    Capsule().fill(AppTheme.Dashboard.blue)
                        .frame(width: max(width * withoutAI / withAI, 4))
                    Capsule().fill(AppTheme.Dashboard.highlight)
                        .frame(minWidth: 4)
                }
            } else {
                Capsule().fill(wait.withoutAI == nil ? AppTheme.Dashboard.highlight : AppTheme.Dashboard.blue)
            }
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}
