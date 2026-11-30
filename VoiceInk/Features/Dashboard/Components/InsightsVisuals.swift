import SwiftUI

// MARK: - Formatting

enum InsightsFormat {
    static func latency(_ interval: TimeInterval?) -> String {
        guard let interval, interval > 0 else { return "–" }
        if interval < 10 {
            return String(format: String(localized: "%.2f sec"), interval)
        }
        return Formatters.formattedPreciseDuration(interval)
    }

    static func speed(_ factor: Double?) -> String {
        guard let factor, factor > 0 else { return "–" }
        return factor >= 10 ? String(format: "%.0f×", factor) : String(format: "%.1f×", factor)
    }

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    static func audio(_ interval: TimeInterval) -> String {
        if interval < 3600 {
            return Formatters.formattedDuration(interval, style: .abbreviated, fallback: "0m")
        }
        return Formatters.formattedCompactHoursAndMinutes(interval)
    }

    /// Changes smaller than this read as "about the same".
    static let flatChangeThreshold = 0.03

    static func tokens(_ count: Int) -> String {
        Formatters.formattedCompactNumber(max(0, count))
    }
}

enum ModelUsageText {
    static let estimateInfo: LocalizedStringKey =
        "These estimated tokens are a rough estimate of token usage. They are not exact token counts or provider-reported billing usage."
    static let performanceInfo: LocalizedStringKey =
        "Speed is how many seconds of audio a model transcribes in one second. Reply times are medians, so a single slow request doesn't skew them. Typical wait is the time from the end of a recording to finished text."
}

// MARK: - Colors

enum InsightsPalette {
    static let transcription: [Color] = [
        Color(nsColor: .systemBlue), Color(nsColor: .systemIndigo), Color(nsColor: .systemTeal),
        Color(nsColor: .systemMint), Color(nsColor: .systemCyan), Color(nsColor: .systemGray),
    ]
    static let enhancement: [Color] = [
        Color(nsColor: .systemOrange), Color(nsColor: .systemPink), Color(nsColor: .systemPurple),
        Color(nsColor: .systemYellow), Color(nsColor: .systemBrown), Color(nsColor: .systemRed),
    ]
    static let modes: [Color] = [
        Color(nsColor: .systemBlue), Color(nsColor: .systemTeal), Color(nsColor: .systemYellow),
        Color(nsColor: .systemPurple), Color(nsColor: .systemGreen), Color(nsColor: .systemGray),
    ]
    static let onDevice = Color(nsColor: .systemGreen)

    /// Mode colors follow rank; modes past the palette share its last color.
    static func modeColor(at index: Int) -> Color {
        modes[min(max(index, 0), modes.count - 1)]
    }

    static let enhanced = Color(nsColor: .systemPurple)
    static let transcribeStep = Color(nsColor: .systemBlue)
    static let enhanceStep = Color(nsColor: .systemOrange)
    static let streak = Color(nsColor: .systemOrange)
    static let warning = Color(nsColor: .systemRed)
}

/// One stable color per model, assigned in usage order.
struct InsightModelColors {
    private var transcription: [String: Color] = [:]
    private var enhancement: [String: Color] = [:]

    init(usage: ModelUsageSummary, performance: [ModelPerformanceSummary]) {
        var transcriptionNames = usage.transcriptionModels.map(\.name)
        var enhancementNames = usage.enhancementModels.map(\.name)

        for summary in performance {
            switch summary.kind {
            case .transcription where !transcriptionNames.contains(summary.name):
                transcriptionNames.append(summary.name)
            case .enhancement where !enhancementNames.contains(summary.name):
                enhancementNames.append(summary.name)
            default:
                break
            }
        }

        for (index, name) in transcriptionNames.enumerated() {
            transcription[name] = InsightsPalette.transcription[index % InsightsPalette.transcription.count]
        }
        for (index, name) in enhancementNames.enumerated() {
            enhancement[name] = InsightsPalette.enhancement[index % InsightsPalette.enhancement.count]
        }
    }

    func color(for name: String, kind: ModelInsightKind) -> Color {
        switch kind {
        case .transcription:
            return transcription[name] ?? InsightsPalette.transcription.last ?? .gray
        case .enhancement:
            return enhancement[name] ?? InsightsPalette.enhancement.last ?? .gray
        }
    }
}

// MARK: - Ring metrics

/// Shared ring and dial proportions. Radii are fractions of the half-size; gaps and corners are points.
enum InsightRingMetrics {
    static let outerBand: ClosedRange<CGFloat> = 0.79...0.95
    static let innerBand: ClosedRange<CGFloat> = 0.58...0.72
    /// Groove behind both rings.
    static let plate: ClosedRange<CGFloat> = 0.555...0.975
    static let hole: CGFloat = 0.555

    static let dialOuterBand: ClosedRange<CGFloat> = 0.80...0.95
    static let dialInnerBand: ClosedRange<CGFloat> = 0.56...0.70
    static let dialHole: CGFloat = 0.53
    /// For a dial with no inner track.
    static let soloDialHole: CGFloat = 0.77

    static let segmentGap: CGFloat = 3
    static let groovePadding: CGFloat = 3
    static let cornerRadius: CGFloat = 4
    static let selectionLift: CGFloat = 3

    static let reveal = Animation.easeOut(duration: 0.9)
    static let innerRevealDelay = 0.08
    static let highlight = Animation.easeOut(duration: 0.18)
}

// MARK: - Shapes

/// A ring segment. Angles are radians clockwise from 12 o'clock; radii are fractions of the half-size.
/// `cornerRadius` is in points, capped at half the thickness.
struct InsightAnnularSector: Shape {
    var startAngle: Double
    var endAngle: Double
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var cornerRadius: CGFloat = 0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(startAngle, endAngle) }
        set {
            startAngle = newValue.first
            endAngle = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let inner = radius * innerRadius
        let outer = radius * outerRadius
        let span = endAngle - startAngle
        guard span > 0.0005, outer > inner, inner > 0 else { return Path() }

        func point(_ angle: Double, _ r: CGFloat) -> CGPoint {
            CGPoint(x: center.x + r * CGFloat(sin(angle)), y: center.y - r * CGFloat(cos(angle)))
        }

        func arc(_ path: inout Path, radius r: CGFloat, from: Double, to: Double) {
            let steps = max(1, Int(abs(to - from) / (.pi / 180)))
            for step in 1...steps {
                path.addLine(to: point(from + (to - from) * Double(step) / Double(steps), r))
            }
        }

        let corner = min(cornerRadius, (outer - inner) / 2, CGFloat(span) * inner / 2)
        var path = Path()

        guard corner > 0.5 else {
            path.move(to: point(startAngle, outer))
            arc(&path, radius: outer, from: startAngle, to: endAngle)
            path.addLine(to: point(endAngle, inner))
            arc(&path, radius: inner, from: endAngle, to: startAngle)
            path.closeSubpath()
            return path
        }

        let outerInset = Double(corner / outer)
        let innerInset = Double(corner / inner)
        path.move(to: point(startAngle, outer - corner))
        path.addQuadCurve(to: point(startAngle + outerInset, outer), control: point(startAngle, outer))
        arc(&path, radius: outer, from: startAngle + outerInset, to: endAngle - outerInset)
        path.addQuadCurve(to: point(endAngle, outer - corner), control: point(endAngle, outer))
        path.addLine(to: point(endAngle, inner + corner))
        path.addQuadCurve(to: point(endAngle - innerInset, inner), control: point(endAngle, inner))
        arc(&path, radius: inner, from: endAngle - innerInset, to: startAngle + innerInset)
        path.addQuadCurve(to: point(startAngle, inner + corner), control: point(startAngle, inner))
        path.closeSubpath()
        return path
    }
}

/// A segment revealed clockwise by `progress`, with a fixed gap. `lift` raises the outer edge.
struct InsightRevealedArc: Shape {
    let startAngle: Double
    let endAngle: Double
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    var progress: Double
    var lift: CGFloat

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(progress, lift) }
        set {
            progress = newValue.first
            lift = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        guard radius > 0 else { return Path() }
        let middle = radius * (innerRadius + outerRadius) / 2
        let gap = min(Double(InsightRingMetrics.segmentGap / middle), (endAngle - startAngle) / 3)
        let visibleEnd = min(endAngle, progress * 2 * .pi)

        return InsightAnnularSector(
            startAngle: startAngle + gap / 2,
            endAngle: visibleEnd - gap / 2,
            innerRadius: innerRadius,
            outerRadius: outerRadius + lift / radius,
            cornerRadius: InsightRingMetrics.cornerRadius
        )
        .path(in: rect)
    }
}

/// A full ring between two fractional radii.
struct InsightAnnulus: Shape {
    let innerRadius: CGFloat
    let outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: InsightCenteredCircle(radius: outerRadius).bounds(in: rect))
        path.addEllipse(in: InsightCenteredCircle(radius: innerRadius).bounds(in: rect))
        return path
    }
}

/// A centered circle with a fractional radius.
struct InsightCenteredCircle: Shape {
    let radius: CGFloat

    func bounds(in rect: CGRect) -> CGRect {
        let r = min(rect.width, rect.height) / 2 * radius
        return CGRect(x: rect.midX - r, y: rect.midY - r, width: r * 2, height: r * 2)
    }

    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: bounds(in: rect))
    }
}

/// Fits content inside a ring's open middle, shrinking text instead of spilling over.
struct InsightRingHole<Content: View>: View {
    let innerRadius: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            let diameter = min(geometry.size.width, geometry.size.height) * innerRadius
            // Keeps the box's corners inside the circle.
            content()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: diameter * 0.76, height: diameter * 0.6)
                .clipped()
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .allowsHitTesting(false)
    }
}

/// Small caps label above a ring's center value.
struct InsightRingCenterLabel: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .textCase(.uppercase)
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(AppTheme.Text.muted)
    }
}

/// Color key shaped like a ring segment.
struct InsightSwatch: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(color.opacity(0.4))
            .overlay {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .strokeBorder(color, lineWidth: 1.25)
            }
            .frame(width: 11, height: 8)
    }
}

struct InsightRingSegment: Identifiable {
    let id: String
    let value: Double
    let color: Color
}

/// Transcription (outer) and enhancement (inner) rings that sweep in on appear.
struct InsightDoubleRing<Center: View>: View {
    let outer: [InsightRingSegment]
    let inner: [InsightRingSegment]
    var selectedID: String? = nil
    var onSelect: ((String) -> Void)? = nil
    /// The hovered segment, or nil.
    var onHover: ((String?) -> Void)? = nil
    @ViewBuilder let center: () -> Center

    @State private var outerProgress: Double = 0
    @State private var innerProgress: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias Metrics = InsightRingMetrics

    var body: some View {
        let outerArcs = placed(outer)
        let innerArcs = placed(inner)

        GeometryReader { geometry in
            ZStack {
                InsightAnnulus(innerRadius: Metrics.plate.lowerBound, outerRadius: Metrics.plate.upperBound)
                    .fill(AppTheme.Insights.groove, style: FillStyle(eoFill: true))

                ring(outerArcs, band: Metrics.outerBand, progress: outerProgress)
                ring(innerArcs, band: Metrics.innerBand, progress: innerProgress)

                InsightRingHole(innerRadius: Metrics.hole, content: center)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard let onHover else { return }
                switch phase {
                case .active(let location):
                    onHover(segmentID(at: location, in: geometry.size, outer: outerArcs, inner: innerArcs))
                case .ended:
                    onHover(nil)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(Metrics.highlight, value: selectedID)
        .onAppear(perform: reveal)
    }

    private struct PlacedSegment: Identifiable {
        let segment: InsightRingSegment
        let start: Double
        let end: Double
        var id: String { segment.id }
    }

    /// Each segment's share of the circle; the shape cuts the gaps.
    private func placed(_ segments: [InsightRingSegment]) -> [PlacedSegment] {
        let total = segments.reduce(0) { $0 + max($1.value, 0) }
        guard total > 0 else { return [] }

        var result: [PlacedSegment] = []
        var start = 0.0
        for segment in segments where segment.value > 0 {
            let span = segment.value / total * 2 * .pi
            result.append(PlacedSegment(segment: segment, start: start, end: start + span))
            start += span
        }
        return result
    }

    private func ring(_ arcs: [PlacedSegment], band: ClosedRange<CGFloat>, progress: Double) -> some View {
        ZStack {
            ForEach(arcs) { arc in
                let isSelected = selectedID == arc.id
                let shape = InsightRevealedArc(
                    startAngle: arc.start,
                    endAngle: arc.end,
                    innerRadius: band.lowerBound,
                    outerRadius: band.upperBound,
                    progress: progress,
                    lift: isSelected ? Metrics.selectionLift : 0
                )
                shape
                    .fill(arc.segment.color.opacity(0.8))
                    .overlay {
                        // Faint inner glow.
                        shape
                            .stroke(arc.segment.color, lineWidth: 5)
                            .blur(radius: 2.2)
                            .clipShape(shape)
                    }
                    .opacity(selectedID == nil || isSelected ? 1 : 0.3)
                    .contentShape(shape)
                    .onTapGesture { onSelect?(arc.id) }
                    // Only selectable in the detail panels.
                    .allowsHitTesting(onSelect != nil)
            }
        }
    }

    private func segmentID(at location: CGPoint, in size: CGSize, outer: [PlacedSegment], inner: [PlacedSegment]) -> String? {
        let radius = min(size.width, size.height) / 2
        guard radius > 0 else { return nil }
        let dx = Double(location.x - size.width / 2)
        let dy = Double(location.y - size.height / 2)
        let distance = CGFloat((dx * dx + dy * dy).squareRoot()) / radius
        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }

        let slack: CGFloat = 0.03
        let arcs: [PlacedSegment]
        if (Metrics.outerBand.lowerBound - slack...Metrics.outerBand.upperBound + slack).contains(distance) {
            arcs = outer
        } else if (Metrics.innerBand.lowerBound - slack...Metrics.innerBand.upperBound + slack).contains(distance) {
            arcs = inner
        } else {
            return nil
        }
        return arcs.first { angle >= $0.start && angle < $0.end }?.id
    }

    private func reveal() {
        guard outerProgress < 1 else { return }
        if reduceMotion {
            outerProgress = 1
            innerProgress = 1
            return
        }
        withAnimation(Metrics.reveal) { outerProgress = 1 }
        withAnimation(Metrics.reveal.delay(Metrics.innerRevealDelay)) { innerProgress = 1 }
    }
}

/// Maps transcription speed and enhancement response time onto a 270° dial.
enum InsightDialScale {
    static let startAngle = -Double.pi * 0.75
    static let endAngle = Double.pi * 0.75

    /// 5× to 100× real time, logarithmic.
    static func transcription(_ speedFactor: Double) -> Double {
        clamp((log(max(speedFactor, 0.01)) - log(5)) / (log(100) - log(5)))
    }

    /// 6 seconds (empty) to 0.2 seconds (full), logarithmic. Fuller is faster.
    static func enhancement(_ seconds: TimeInterval) -> Double {
        clamp(1 - (log(max(seconds, 0.01)) - log(0.2)) / (log(6) - log(0.2)))
    }

    static func angle(_ fraction: Double) -> Double {
        startAngle + (endAngle - startAngle) * clamp(fraction)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

struct InsightDialMarker: Identifiable {
    let id: String
    let position: Double
    let color: Color
}

/// A 270° track with a gradient fill and dots for other models. The fill sweeps in on appear.
struct InsightDialTrack: View {
    let fill: Double
    let colors: [Color]
    let markers: [InsightDialMarker]
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    var selectedMarkerID: String? = nil
    var slowTick: Double? = nil
    var markerSize: CGFloat = 9
    /// Fades the track while the selection is on the other one.
    var isDimmed = false
    var revealDelay: Double = 0
    var onSelect: ((String) -> Void)? = nil
    /// The hovered marker, or nil.
    var onHover: ((String?) -> Void)? = nil

    @State private var progress: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let radius = size / 2
            let middle = radius * (innerRadius + outerRadius) / 2
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            let padding = InsightRingMetrics.groovePadding
            let hasSelection = markers.contains { $0.id == selectedMarkerID }

            ZStack {
                InsightAnnularSector(
                    startAngle: InsightDialScale.startAngle - Double(padding / max(middle, 1)),
                    endAngle: InsightDialScale.endAngle + Double(padding / max(middle, 1)),
                    innerRadius: innerRadius - padding / max(radius, 1),
                    outerRadius: outerRadius + padding / max(radius, 1),
                    cornerRadius: .greatestFiniteMagnitude
                )
                .fill(AppTheme.Insights.groove)

                if fill > 0 {
                    InsightAnnularSector(
                        startAngle: InsightDialScale.startAngle,
                        endAngle: InsightDialScale.angle(fill * progress),
                        innerRadius: innerRadius,
                        outerRadius: outerRadius,
                        cornerRadius: .greatestFiniteMagnitude
                    )
                    .fill(
                        // SwiftUI angles start at 3 o'clock, the dial's at 12.
                        AngularGradient(
                            colors: colors,
                            center: .center,
                            startAngle: .radians(InsightDialScale.startAngle - .pi / 2),
                            endAngle: .radians(max(InsightDialScale.angle(fill), InsightDialScale.startAngle + 0.01) - .pi / 2)
                        )
                    )
                    .opacity(isDimmed ? 0.3 : 1)
                }

                if let slowTick {
                    let angle = InsightDialScale.angle(slowTick)
                    Path { path in
                        path.move(to: point(center, radius * (innerRadius - 0.05), angle))
                        path.addLine(to: point(center, radius * (outerRadius + 0.05), angle))
                    }
                    .stroke(AppTheme.Text.primary.opacity(0.5), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }

                ForEach(markers) { marker in
                    let isSelected = selectedMarkerID == marker.id
                    let diameter = isSelected ? markerSize * 1.6 : markerSize
                    ZStack {
                        // The halo keeps the selected dot visible on a fill of the same color.
                        if isSelected {
                            Circle()
                                .stroke(marker.color.opacity(0.35), lineWidth: 4)
                                .frame(width: diameter + 8, height: diameter + 8)
                        }
                        Circle()
                            .fill(marker.color)
                            .overlay(Circle().strokeBorder(AppTheme.Insights.elevated, lineWidth: isSelected ? 2.5 : 2))
                            .frame(width: diameter, height: diameter)
                            .shadow(color: .black.opacity(isSelected ? 0.2 : 0), radius: 2, y: 1)
                    }
                        .onHover { inside in
                            if inside {
                                onHover?(marker.id)
                            } else if selectedMarkerID == marker.id {
                                onHover?(nil)
                            }
                        }
                        .opacity((isSelected || (!hasSelection && !isDimmed) ? 1 : 0.35) * progress)
                        .position(point(center, middle, InsightDialScale.angle(marker.position)))
                        .onTapGesture { onSelect?(marker.id) }
                        .allowsHitTesting(onSelect != nil || onHover != nil)
                }
            }
            .animation(InsightRingMetrics.highlight, value: selectedMarkerID)
            .animation(InsightRingMetrics.highlight, value: isDimmed)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear(perform: reveal)
    }

    private func point(_ center: CGPoint, _ radius: CGFloat, _ angle: Double) -> CGPoint {
        CGPoint(x: center.x + radius * CGFloat(sin(angle)), y: center.y - radius * CGFloat(cos(angle)))
    }

    private func reveal() {
        guard progress < 1 else { return }
        if reduceMotion {
            progress = 1
            return
        }
        withAnimation(InsightRingMetrics.reveal.delay(revealDelay)) { progress = 1 }
    }
}

// MARK: - Small charts

struct InsightSplitBarSegment: Identifiable {
    let id: String
    let value: Double
    let color: Color
}

/// A rounded bar split into proportional colored parts.
struct InsightSplitBar: View {
    let segments: [InsightSplitBarSegment]
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let visible = segments.filter { $0.value > 0 }
            let total = visible.reduce(0) { $0 + $1.value }
            let spacing: CGFloat = 2
            let available = max(geometry.size.width - spacing * CGFloat(max(visible.count - 1, 0)), 0)
            HStack(spacing: spacing) {
                ForEach(visible) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: total > 0 ? max(2, available * CGFloat(segment.value / total)) : 0)
                }
            }
            .frame(width: geometry.size.width, alignment: .leading)
            .clipShape(Capsule())
        }
        .frame(height: height)
        .background(Capsule().fill(AppTheme.Insights.grid))
        .accessibilityHidden(true)
    }
}

// MARK: - Controls

/// A capsule segmented control that matches the Insights cards.
struct InsightsSegmentedControl<Value: Hashable>: View {
    enum Size {
        case small
        case regular

        var height: CGFloat { self == .small ? 24 : 30 }
        var fontSize: CGFloat { self == .small ? 11.5 : 12.5 }
        var horizontalPadding: CGFloat { self == .small ? 11 : 14 }
    }

    @Binding var selection: Value
    let options: [(value: Value, title: LocalizedStringKey)]
    var size: Size = .small
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                InsightsSegment(
                    title: option.title,
                    isSelected: option.value == selection,
                    size: size,
                    namespace: namespace
                ) {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        selection = option.value
                    }
                }
            }
        }
        .padding(3)
        .background(Capsule().fill(AppTheme.Insights.hover))
        .fixedSize()
    }
}

private struct InsightsSegment<Value: Hashable>: View {
    let title: LocalizedStringKey
    let isSelected: Bool
    let size: InsightsSegmentedControl<Value>.Size
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size.fontSize, weight: .semibold))
                .foregroundStyle(isSelected || isHovered ? AppTheme.Text.primary : AppTheme.Text.secondary)
                .lineLimit(1)
                .padding(.horizontal, size.horizontalPadding)
                .frame(height: size.height)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(AppTheme.Insights.elevated)
                            .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Legend

/// Modes with session counts in one horizontally scrolling row.
struct InsightsModeLegend: View {
    let modes: [InsightModeCount]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(Array(modes.enumerated()), id: \.offset) { index, mode in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(InsightsPalette.modeColor(at: index))
                            .frame(width: 7, height: 7)
                        Text(mode.name)
                            .foregroundStyle(AppTheme.Text.primary)
                        Text(Formatters.formattedNumber(mode.count))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.Text.secondary)
                    }
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.vertical, 2)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 16)
            }
        }
    }
}

struct InsightLegendRow: Identifiable {
    let id: String
    let color: Color
    let title: String
    let detail: String
    let value: String
}

/// A legend list that shows the first rows and expands in place to show the rest.
struct InsightLegendSection: View {
    let title: LocalizedStringKey
    let unit: LocalizedStringKey
    let rows: [InsightLegendRow]
    var visibleCount = 3
    /// Emphasized row; the others fade.
    var highlightedID: String? = nil
    /// The hovered row, or nil.
    var onHover: ((String?) -> Void)? = nil
    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                Text(unit)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)

            ForEach(isExpanded ? rows : Array(rows.prefix(visibleCount))) { row in
                let isHighlighted = highlightedID == row.id
                HStack(spacing: 8) {
                    InsightSwatch(color: row.color)
                    Text(row.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(row.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                    Text(row.value)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .frame(minWidth: 44, alignment: .trailing)
                }
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHighlighted ? AppTheme.Insights.hover : .clear)
                        .padding(.horizontal, -6)
                        .padding(.vertical, -3)
                }
                .opacity(highlightedID == nil || isHighlighted ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside {
                        onHover?(row.id)
                    } else if isHighlighted {
                        onHover?(nil)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            if rows.count > visibleCount {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Group {
                        if isExpanded {
                            Text("Show less")
                        } else {
                            Text("+ \(rows.count - visibleCount) more")
                        }
                    }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .padding(.leading, 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isExpanded ? Text("Hides the extra models") : Text("Shows the remaining models"))
            }
        }
        .animation(InsightRingMetrics.highlight, value: highlightedID)
    }
}

// MARK: - Card header

struct InsightCardHeader: View {
    let title: LocalizedStringKey
    var infoTip: LocalizedStringKey? = nil
    let viewMoreHelp: String
    let onViewMore: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)

            if let infoTip {
                InfoTip(infoTip)
                    .help(Text(infoTip))
            }

            Spacer(minLength: 0)

            Button(action: onViewMore) {
                ModelDetailActionLabel(title: "View details")
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(viewMoreHelp)
        }
    }
}
