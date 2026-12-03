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
        AppTheme.Dashboard.blue, AppTheme.Dashboard.blueSoft, AppTheme.Dashboard.violet,
        AppTheme.Dashboard.sky, AppTheme.Dashboard.mint, AppTheme.Dashboard.slate,
    ]
    static let enhancement: [Color] = [
        AppTheme.Dashboard.limeDeep, AppTheme.Dashboard.amber, AppTheme.Dashboard.coral,
        AppTheme.Dashboard.pink, AppTheme.Dashboard.mint, AppTheme.Dashboard.slate,
    ]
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

/// Shared ring proportions. Radii are fractions of the half-size; gaps and corners are points.
enum InsightRingMetrics {
    static let outerBand: ClosedRange<CGFloat> = 0.79...0.95
    static let innerBand: ClosedRange<CGFloat> = 0.58...0.72
    /// Groove behind both rings.
    static let plate: ClosedRange<CGFloat> = 0.555...0.975
    static let hole: CGFloat = 0.555

    static let segmentGap: CGFloat = 3
    static let cornerRadius: CGFloat = AppTheme.Radius.small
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

/// Color key.
struct InsightSwatch: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(color)
            .frame(width: 9, height: 9)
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
                    .fill(AppTheme.Dashboard.groove, style: FillStyle(eoFill: true))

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
        .background(Capsule().fill(AppTheme.Dashboard.groove))
        .accessibilityHidden(true)
    }
}

// MARK: - Wait with and without AI

/// Wait times without and with AI, as two humps on a log time axis, each pinned at its median.
struct InsightWaitHumps: View {
    fileprivate struct Hump {
        let kind: Kind
        let count: Int
        let median: TimeInterval
        /// Smoothed counts sampled evenly across the axis, scaled to 0...1.
        let heights: [Double]

        enum Kind { case plain, enhanced }
    }

    private let plain: Hump?
    private let enhanced: Hump?
    private let lowerBound: TimeInterval
    private let upperBound: TimeInterval
    private let ticks: [TimeInterval]
    /// Enhanced dictations out of all dictations, counted the same way as the AI enhancement tile.
    private let enhancedFraction: Double

    private static let sampleCount = 120
    /// Smoothing width, in histogram bins.
    private static let smoothing = 1.3
    /// Minimum height of the smaller hump, so a rarely used path stays visible.
    private static let minimumHumpHeight = 0.55
    private static let niceTicks: [TimeInterval] = [0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 60]

    private static let pinFontSize: CGFloat = 11.5
    private static let pinHeight: CGFloat = 22
    private static let pinSpacing: CGFloat = 8
    private static let leaderRoom: CGFloat = 14
    private static let axisHeight: CGFloat = 18
    private static let bracketHeight: CGFloat = 30
    private static let minimumTickSpacing: CGFloat = 46

    /// Nil when the period has no timed dictations, or the snapshot predates the wait histograms.
    init?(activity: DashboardPeriodActivity) {
        let binCount = ModelTimeHistogram.binCount
        let plainBins = activity.plainWaitHistogram ?? []
        let enhancedBins = activity.enhancedWaitHistogram ?? []
        let combined = activity.allWaitHistogram
        let total = combined.reduce(0, +)
        guard total > 0 else { return nil }

        // Frame the axis around the middle 96% of waits, so a few stray dictations don't squash it.
        var running = 0
        var lowBin = 0
        var highBin = binCount - 1
        var foundLow = false
        for (bin, count) in combined.enumerated() {
            running += count
            if !foundLow && Double(running) >= Double(total) * 0.02 {
                lowBin = bin
                foundLow = true
            }
            if Double(running) >= Double(total) * 0.98 {
                highBin = bin
                break
            }
        }

        var lower = max(ModelTimeHistogram.center(of: lowBin) / 1.4, ModelTimeHistogram.lowerBound)
        var upper = min(ModelTimeHistogram.center(of: highBin) * 1.4, ModelTimeHistogram.upperBound)
        // At least most of a decade, widened evenly on both sides.
        let minimumRatio = 8.0
        if upper / lower < minimumRatio {
            let widen = (minimumRatio / (upper / lower)).squareRoot()
            lower = max(lower / widen, ModelTimeHistogram.lowerBound)
            upper = min(lower * minimumRatio, ModelTimeHistogram.upperBound)
        }
        self.lowerBound = lower
        self.upperBound = upper
        self.ticks = Self.niceTicks.filter { $0 >= lower && $0 <= upper }
        self.enhancedFraction = activity.sessionCount > 0
            ? Double(activity.enhancedSessionCount) / Double(activity.sessionCount)
            : 0

        let start = ModelTimeHistogram.position(of: lower)
        let end = ModelTimeHistogram.position(of: upper)
        func smoothed(_ bins: [Int]) -> [Double] {
            let filled = bins.enumerated().filter { $0.element > 0 }
            return (0..<Self.sampleCount).map { sample in
                // Positions count from bin edges; bin centers sit at +0.5.
                let position = start + (end - start) * Double(sample) / Double(Self.sampleCount - 1) - 0.5
                return filled.reduce(0) { sum, entry in
                    let distance = (position - Double(entry.offset)) / Self.smoothing
                    return sum + Double(entry.element) * exp(-0.5 * distance * distance)
                }
            }
        }

        let plainCount = plainBins.reduce(0, +)
        let enhancedCount = enhancedBins.reduce(0, +)
        let largest = Double(max(plainCount, enhancedCount))
        func makeHump(_ kind: Hump.Kind, _ bins: [Int], count: Int) -> Hump? {
            guard count > 0, let median = ModelTimeHistogram.median(of: bins) else { return nil }
            let curve = smoothed(bins)
            let peak = curve.max() ?? 0
            guard peak > 0 else { return nil }
            let scale = Self.minimumHumpHeight + (1 - Self.minimumHumpHeight) * Double(count) / largest
            return Hump(kind: kind, count: count, median: median, heights: curve.map { $0 / peak * scale })
        }

        self.plain = makeHump(.plain, plainBins, count: plainCount)
        self.enhanced = makeHump(.enhanced, enhancedBins, count: enhancedCount)
        guard plain != nil || enhanced != nil else { return nil }
    }

    private var humps: [Hump] { [plain, enhanced].compactMap { $0 } }

    private var aiCost: TimeInterval? {
        guard let plain, let enhanced, enhanced.median > plain.median else { return nil }
        return enhanced.median - plain.median
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headline
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.Text.primary)
                .fixedSize(horizontal: false, vertical: true)

            Text(caption)
                .font(.system(size: 11.5))
                .foregroundStyle(AppTheme.Text.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)

            GeometryReader { proxy in
                chart(size: proxy.size)
            }
            .frame(minHeight: 120)
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    // MARK: Text

    private var headline: Text {
        if let plain, let enhanced {
            return Text("\(emphasis(plain.median)) without AI, \(emphasis(enhanced.median)) with it.")
        }
        if let plain {
            return Text("Text appears in \(emphasis(plain.median)).")
        }
        if let enhanced {
            return Text("Text appears in \(emphasis(enhanced.median)).")
        }
        return Text(verbatim: "")
    }

    private var caption: String {
        switch enhancedFraction {
        case 1...:
            return String(localized: "You enhanced every dictation in this period.")
        case ...0:
            return String(localized: "You didn't enhance any dictations in this period.")
        default:
            return String(localized: "You enhanced \(InsightsFormat.percent(enhancedFraction)) of your dictations.")
        }
    }

    private func emphasis(_ interval: TimeInterval) -> Text {
        Text(InsightsFormat.latency(interval)).foregroundStyle(AppTheme.Dashboard.accentText)
    }

    private func pinText(_ hump: Hump) -> String {
        let time = InsightsFormat.latency(hump.median)
        switch hump.kind {
        case .plain: return String(localized: "No AI · \(time)")
        case .enhanced: return String(localized: "With AI · \(time)")
        }
    }

    private var accessibilityText: String {
        var parts: [String] = []
        if let plain {
            parts.append(String(localized: "Typical wait without AI: \(InsightsFormat.latency(plain.median))."))
        }
        if let enhanced {
            parts.append(String(localized: "With AI: \(InsightsFormat.latency(enhanced.median))."))
        }
        parts.append(caption)
        return parts.joined(separator: " ")
    }

    // MARK: Colors

    private static func stroke(_ kind: Hump.Kind) -> Color {
        kind == .plain ? AppTheme.Dashboard.blue : AppTheme.Dashboard.limeEdge
    }

    private static func fill(_ kind: Hump.Kind) -> Color {
        kind == .plain ? AppTheme.Dashboard.blue.opacity(0.15) : AppTheme.Dashboard.lime.opacity(0.34)
    }

    private static func pinFill(_ kind: Hump.Kind) -> Color {
        kind == .plain ? AppTheme.Dashboard.blue : AppTheme.Dashboard.limeDeep
    }

    private static func pinInk(_ kind: Hump.Kind) -> Color {
        kind == .plain ? .white : AppTheme.Dashboard.ink
    }

    // MARK: Chart

    private struct Pin {
        let hump: Hump
        let text: String
        let rect: CGRect
        let fontSize: CGFloat
        /// Where the hump's median sits on its curve.
        let target: CGPoint
    }

    @ViewBuilder
    private func chart(size: CGSize) -> some View {
        let bottomInset = Self.axisHeight + (aiCost != nil ? Self.bracketHeight : 0)
        let base = size.height - bottomInset
        let plotTop = Self.pinHeight + Self.leaderRoom
        let plotHeight = max(base - plotTop, 1)
        let x: (TimeInterval) -> CGFloat = { seconds in
            let fraction = (log(seconds) - log(lowerBound)) / (log(upperBound) - log(lowerBound))
            return size.width * CGFloat(min(max(fraction, 0), 1))
        }
        let pins = placePins(width: size.width, base: base, plotHeight: plotHeight, x: x)
        // The larger group behind, so the smaller one is never hidden.
        let drawOrder = humps.sorted { $0.count > $1.count }

        ZStack(alignment: .topLeading) {
            ForEach(Array(drawOrder.enumerated()), id: \.offset) { _, hump in
                InsightHumpShape(heights: hump.heights, top: plotTop, bottomInset: bottomInset, closed: true)
                    .fill(Self.fill(hump.kind))
                InsightHumpShape(heights: hump.heights, top: plotTop, bottomInset: bottomInset, closed: false)
                    .stroke(Self.stroke(hump.kind), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }

            Path { path in
                path.move(to: CGPoint(x: 0, y: base))
                path.addLine(to: CGPoint(x: size.width, y: base))
            }
            .stroke(AppTheme.Text.primary.opacity(0.12), lineWidth: 1)

            ForEach(Self.spacedTicks(ticks, x: x), id: \.self) { tick in
                InsightPinLayout(anchor: CGPoint(x: x(tick), y: base + 4), unit: .top) {
                    Text(Self.tickLabel(tick))
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.Text.muted)
                }
            }

            if let aiCost, let plain, let enhanced {
                bracket(from: x(plain.median), to: x(enhanced.median), top: base + Self.axisHeight + 4, cost: aiCost)
            }

            ForEach(Array(pins.enumerated()), id: \.offset) { _, pin in
                leader(for: pin)
                Circle()
                    .fill(Self.stroke(pin.hump.kind))
                    .frame(width: 7, height: 7)
                    .background(Circle().fill(Self.stroke(pin.hump.kind).opacity(0.25)).padding(-3))
                    .position(pin.target)
                Text(pin.text)
                    .font(.system(size: pin.fontSize, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(Self.pinInk(pin.hump.kind))
                    .frame(width: pin.rect.width, height: pin.rect.height)
                    .background(Capsule().fill(Self.pinFill(pin.hump.kind)))
                    .position(x: pin.rect.midX, y: pin.rect.midY)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// Places pins over their medians, pushed apart and inside the chart; text shrinks if needed.
    private func placePins(
        width: CGFloat, base: CGFloat, plotHeight: CGFloat, x: (TimeInterval) -> CGFloat
    ) -> [Pin] {
        let items = humps.map { hump -> (hump: Hump, text: String, anchor: CGFloat, target: CGPoint) in
            let anchor = x(hump.median)
            let index = Int((anchor / max(width, 1) * CGFloat(Self.sampleCount - 1)).rounded())
            let height = hump.heights[min(max(index, 0), hump.heights.count - 1)]
            return (hump, pinText(hump), anchor, CGPoint(x: anchor, y: base - CGFloat(height) * plotHeight))
        }
        .sorted { $0.anchor < $1.anchor }
        guard !items.isEmpty, width > 0 else { return [] }

        let padding: CGFloat = 20
        let font = NSFont.monospacedDigitSystemFont(ofSize: Self.pinFontSize, weight: .bold)
        var widths = items.map { ceil(($0.text as NSString).size(withAttributes: [.font: font]).width) + padding }
        let spacingTotal = Self.pinSpacing * CGFloat(items.count - 1)
        var fontSize = Self.pinFontSize
        let needed = widths.reduce(0, +) + spacingTotal
        if needed > width {
            let textScale = max((width - spacingTotal - padding * CGFloat(items.count)) / (needed - spacingTotal - padding * CGFloat(items.count)), 0.6)
            fontSize = Self.pinFontSize * textScale
            widths = widths.map { min(($0 - padding) * textScale + padding, (width - spacingTotal) / CGFloat(items.count)) }
        }

        var lefts = zip(items, widths).map { $0.anchor - $1 / 2 }
        if items.count == 2 {
            let overlap = lefts[0] + widths[0] + Self.pinSpacing - lefts[1]
            if overlap > 0 {
                lefts[0] -= overlap / 2
                lefts[1] += overlap / 2
            }
        }
        // Keep the row inside the chart, moving pins together so they stay apart.
        for index in lefts.indices {
            lefts[index] = max(lefts[index], index == 0 ? 0 : lefts[index - 1] + widths[index - 1] + Self.pinSpacing)
        }
        for index in lefts.indices.reversed() {
            let limit = index == lefts.count - 1 ? width : lefts[index + 1] - Self.pinSpacing
            lefts[index] = max(min(lefts[index], limit - widths[index]), 0)
        }

        return items.indices.map { index in
            Pin(
                hump: items[index].hump,
                text: items[index].text,
                rect: CGRect(x: lefts[index], y: 0, width: widths[index], height: Self.pinHeight),
                fontSize: fontSize,
                target: items[index].target
            )
        }
    }

    /// A line from the pin down to its median, bending when the pin was moved aside.
    private func leader(for pin: Pin) -> some View {
        let inset = min(pin.rect.height / 2, pin.rect.width / 2)
        let startX = min(max(pin.target.x, pin.rect.minX + inset), pin.rect.maxX - inset)
        let start = CGPoint(x: startX, y: pin.rect.maxY)
        let bend = CGPoint(x: pin.target.x, y: min(pin.rect.maxY + Self.leaderRoom * 0.6, pin.target.y))

        return Path { path in
            path.move(to: start)
            path.addLine(to: bend)
            path.addLine(to: pin.target)
        }
        .stroke(
            Self.stroke(pin.hump.kind),
            style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round, dash: [3, 3])
        )
    }

    private func bracket(from start: CGFloat, to end: CGFloat, top: CGFloat, cost: TimeInterval) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: start, y: top))
                path.addLine(to: CGPoint(x: start, y: top + 5))
                path.addLine(to: CGPoint(x: end, y: top + 5))
                path.addLine(to: CGPoint(x: end, y: top))
            }
            .stroke(AppTheme.Dashboard.limeEdge, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))

            InsightPinLayout(anchor: CGPoint(x: (start + end) / 2, y: top + 9), unit: .top) {
                Text("+\(InsightsFormat.latency(cost)) for AI enhancement")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// Ticks far enough apart that their labels never touch.
    private static func spacedTicks(_ ticks: [TimeInterval], x: (TimeInterval) -> CGFloat) -> [TimeInterval] {
        var kept: [TimeInterval] = []
        for tick in ticks where kept.last.map({ x(tick) - x($0) >= minimumTickSpacing }) ?? true {
            kept.append(tick)
        }
        return kept
    }

    private static func tickLabel(_ seconds: TimeInterval) -> String {
        let number = seconds.formatted(.number.precision(.significantDigits(1...2)))
        return String(localized: "\(number)s")
    }
}

/// A filled or stroked hump from evenly spaced 0...1 heights, where 1 reaches `top`.
private struct InsightHumpShape: Shape {
    let heights: [Double]
    let top: CGFloat
    let bottomInset: CGFloat
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard heights.count > 1 else { return path }
        let base = rect.height - bottomInset
        let step = rect.width / CGFloat(heights.count - 1)
        let points = heights.enumerated().map { index, value in
            CGPoint(x: CGFloat(index) * step, y: base - CGFloat(value) * max(base - top, 0))
        }
        if closed {
            path.move(to: CGPoint(x: 0, y: base))
            path.addLines(points)
            path.addLine(to: CGPoint(x: rect.width, y: base))
            path.closeSubpath()
        } else {
            path.addLines(points)
        }
        return path
    }
}

/// Places its content so the point `unit` of it sits on `anchor`, kept inside the bounds horizontally.
private struct InsightPinLayout: Layout {
    let anchor: CGPoint
    let unit: UnitPoint

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let proposedX = anchor.x - size.width * unit.x
            let x = min(max(proposedX, 0), max(bounds.width - size.width, 0))
            let y = anchor.y - size.height * unit.y
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
        }
    }
}

// MARK: - Controls

/// A capsule segmented control.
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
        .padding(4)
        .background {
            Capsule()
                .fill(AppTheme.GroupedCard.fill)
                .overlay(Capsule().strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
                .shadow(color: AppTheme.GroupedCard.shadow, radius: 2, y: 1)
        }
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
                .foregroundStyle(
                    isSelected ? AppTheme.Text.onAccent : (isHovered ? AppTheme.Text.primary : AppTheme.Text.secondary)
                )
                .lineLimit(1)
                .padding(.horizontal, size.horizontalPadding)
                .frame(height: size.height)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(AppTheme.Dashboard.blue)
                            .shadow(color: AppTheme.Dashboard.blue.opacity(0.4), radius: 6, y: 3)
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    } else if isHovered {
                        Capsule().fill(AppTheme.Surface.subtle)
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

struct InsightLegendRow: Identifiable {
    let id: String
    let color: Color
    let title: String
    /// A secondary figure before the value, when the row has one.
    var detail: String? = nil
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
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    if let detail = row.detail {
                        Text(detail)
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.Text.secondary)
                            .lineLimit(1)
                    }
                    Text(row.value)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .frame(minWidth: 48, alignment: .trailing)
                }
                .background {
                    RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                        .fill(isHighlighted ? AppTheme.Dashboard.groove : .clear)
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
        HStack(alignment: .center, spacing: 6) {
            DashboardHomeTileLabel(title)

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
