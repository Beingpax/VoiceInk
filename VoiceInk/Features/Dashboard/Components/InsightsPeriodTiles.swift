import SwiftUI

// MARK: - Time saved

struct InsightsSavedTile: View {
    let saved: TimeInterval
    let words: Int

    var body: some View {
        DashboardHomeTile(style: .blue) {
            DashboardHomeTileLabel("Time saved", color: .white.opacity(0.72))

            DashboardHomeFigure(value: Formatters.formattedSavedTime(saved), size: 36, color: .white)
                .padding(.top, 10)

            Spacer(minLength: 8)

            Text("Against typing \(Formatters.formattedCompactNumber(words)) words at \(Int(DashboardHomeModel.typingWordsPerMinute)) wpm")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Dictations

struct InsightsDictationsTile: View {
    let totals: DashboardMetricTotals

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("Dictations")

            DashboardHomeFigure(value: Formatters.formattedNumber(totals.count), size: 36)
                .padding(.top, 10)

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 3) {
                key(color: AppTheme.Dashboard.blue, text: String(localized: "\(Formatters.formattedNumber(totals.words)) words"))
                key(color: AppTheme.Dashboard.limeDeep, text: String(localized: "\(InsightsFormat.audio(totals.duration)) of talking"))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func key(color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }
}

// MARK: - Modes

struct InsightsModesTile: View {
    let modes: [InsightModeCount]

    @State private var isDrawn = false

    private static let maximumRows = 5
    private static let colors: [Color] = [
        AppTheme.Dashboard.blue,
        AppTheme.Dashboard.blueSoft,
        AppTheme.Dashboard.lime,
        AppTheme.Dashboard.violet,
        Color(nsColor: .systemGray),
    ]

    private struct Row: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    /// The top modes, with the rest folded into the last row.
    private var rows: [Row] {
        let all = modes.filter { $0.count > 0 }.map { Row(name: $0.name, count: $0.count) }
        guard all.count > Self.maximumRows else { return all }
        let rest = all.dropFirst(Self.maximumRows - 1).reduce(0) { $0 + $1.count }
        return Array(all.prefix(Self.maximumRows - 1)) + [Row(name: String(localized: "Other"), count: rest)]
    }

    private var total: Int { rows.reduce(0) { $0 + $1.count } }

    private static func color(at index: Int) -> Color {
        colors[min(max(index, 0), colors.count - 1)]
    }

    var body: some View {
        DashboardHomeTile {
            if rows.isEmpty {
                DashboardHomeTileLabel("Modes")
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "Dictate with a mode to see which one you rely on most.")
                Spacer(minLength: 0)
            } else {
                HStack(spacing: 20) {
                    donut
                        .frame(width: 112, height: 112)

                    VStack(alignment: .leading, spacing: 0) {
                        DashboardHomeTileLabel("Modes")
                            .padding(.bottom, 12)

                        VStack(spacing: 8) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                HStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Self.color(at: index))
                                        .frame(width: 9, height: 9)
                                    Text(row.name)
                                        .foregroundStyle(AppTheme.Text.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(Formatters.formattedNumber(row.count))
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(AppTheme.Text.secondary)
                                    Text(InsightsFormat.percent(Double(row.count) / Double(max(total, 1))))
                                        .font(.system(size: 11))
                                        .foregroundStyle(AppTheme.Text.secondary)
                                        .frame(width: 36, alignment: .trailing)
                                }
                                .font(.system(size: 12.5, weight: .medium))
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
    }

    private var donut: some View {
        let fractions = rows.map { Double($0.count) / Double(max(total, 1)) }
        let gap = rows.count > 1 ? 0.012 : 0

        return ZStack {
            Circle().stroke(AppTheme.Dashboard.groove, lineWidth: 15)

            ForEach(Array(rows.enumerated()), id: \.element.id) { index, _ in
                let start = fractions.prefix(index).reduce(0, +)
                let end = start + fractions[index]
                Circle()
                    .trim(from: start * (isDrawn ? 1 : 0), to: max(end - gap, start) * (isDrawn ? 1 : 0))
                    .stroke(Self.color(at: index), style: StrokeStyle(lineWidth: 15, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }

            VStack(spacing: 2) {
                Text(Formatters.formattedNumber(total))
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .tracking(-0.8)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("dictations")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
            .padding(.horizontal, 20)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("^[\(total) dictation](inflect: true) with a mode"))
    }
}

// MARK: - On this Mac

struct InsightsOnDeviceTile: View {
    let share: InsightsLocalShare?

    @State private var isDrawn = false

    var body: some View {
        DashboardHomeTile {
            DashboardHomeTileLabel("On this Mac")

            if let share {
                DashboardHomeFigure(value: InsightsFormat.percent(share.fraction), unit: String(localized: "of audio"))
                    .padding(.top, 10)

                Text("never left your device")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .padding(.top, 2)

                Spacer(minLength: 12)

                Capsule()
                    .fill(AppTheme.Dashboard.groove)
                    .frame(height: 9)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(LinearGradient.dashboardBar)
                                .frame(width: max(proxy.size.width * share.fraction * (isDrawn ? 1 : 0), share.fraction > 0 ? 9 : 0))
                        }
                    }

                HStack {
                    Text("On this Mac")
                    Spacer(minLength: 6)
                    Text("Cloud \(InsightsFormat.audio(share.cloudAudio))")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.top, 7)
            } else {
                Spacer(minLength: 10)
                DashboardHomeEmptyNote(text: "No transcribed audio in this period.")
                Spacer(minLength: 0)
            }
        }
        .modifier(DashboardDrawIn(isDrawn: $isDrawn))
        .accessibilityElement(children: .combine)
    }
}
