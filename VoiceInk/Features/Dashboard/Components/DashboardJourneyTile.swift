import SwiftUI

struct DashboardJourneyTile: View {
    let journey: DashboardHomeDetails.Journey?

    private static let summaryWidth: CGFloat = 250

    var body: some View {
        DashboardHomeTile(padding: 0) {
            HStack(alignment: .top, spacing: 0) {
                summary
                    .padding(20)
                    .frame(width: Self.summaryWidth, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)

                MilestoneHand(journey: journey)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            DashboardHomeTileLabel("Since you started")

            if let journey {
                DashboardHomeFigure(
                    value: Formatters.formattedNumber(journey.dayCount),
                    unit: journey.dayCount == 1 ? String(localized: "day") : String(localized: "days"),
                    size: 52
                )
                .padding(.top, 12)

                Text("\(Formatters.formattedNumber(journey.totalWords)) words since \(Self.dateText(journey.firstDay))")
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                Spacer(minLength: 16)

                if let days = journey.daysToNext {
                    nextChip(milestone: journey.next, days: days)
                }

                if let gap = journey.averageMilestoneGap, gap > 0 {
                    Text("Lately you've earned a card about every \(Self.durationText(days: gap)).")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
            } else {
                DashboardHomeEmptyNote(text: "Your first dictation starts the journey.")
                    .padding(.top, 12)
            }
        }
    }

    private func nextChip(milestone: Int, days: Int) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(AppTheme.Dashboard.lime)
                .overlay(Circle().strokeBorder(AppTheme.Dashboard.ink, lineWidth: 2))
                .frame(width: 13, height: 13)
            Text("\(Self.milestoneText(milestone)) in about \(Self.durationText(days: days))")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Dashboard.accentText)
                .lineLimit(1)
        }
        .padding(.vertical, 6)
        .padding(.leading, 7)
        .padding(.trailing, 10)
        .background(Capsule().fill(AppTheme.Dashboard.groove))
    }

    /// "300K", "1.5M", "1.2B".
    static func milestoneText(_ words: Int) -> String {
        guard words >= 1_000_000_000 else { return Formatters.formattedCompactNumber(words) }
        let billions = (Double(words) / 100_000_000).rounded() / 10
        return billions.formatted(.number.precision(.fractionLength(0...1))) + "B"
    }

    static func dateText(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private static let spanFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.year, .month, .weekOfMonth, .day]
        return formatter
    }()

    /// "3 days", "2 weeks", "5 months".
    static func durationText(days: Int) -> String {
        let start = Date()
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
        return spanFormatter.string(from: start, to: end) ?? ""
    }

    static func spanText(from: Date, to: Date) -> String {
        guard to.timeIntervalSince(from) >= 86_400 else { return String(localized: "same day") }
        return spanFormatter.string(from: from, to: to) ?? ""
    }
}

// MARK: - Hand

private enum HandMetrics {
    static let cardSize = CGSize(width: 124, height: 178)
    /// How much of each card shows from under the next one.
    static let visibleStrip: CGFloat = 88
    /// Room above the cards for a lifted card, and below for the tilted corners.
    static let topRoom: CGFloat = 24
    static let bottomRoom: CGFloat = 26
    /// The insets leave room for a tilted card's top corner, which swings about 25 points out
    /// from its resting place at the edges of the fan.
    static let leadingInset: CGFloat = 60
    static let trailingInset: CGFloat = 52
    /// Where the leading deck squares up, a little inside the first card's resting place.
    static let deckEdge: CGFloat = 52
    /// How far each card in a deck sits out and down from the one above it, so the pile shows
    /// a clean edge for every card.
    static let deckPeek: CGFloat = 4
    static let deckDrop: CGFloat = 2.5
    /// Cards a deck shows edges for; deeper ones fade out underneath.
    static let deckLayers: CGFloat = 3
    /// Degrees between the cards at the two edges of the view.
    static let fanSpread = 14.0
    /// The point the cards fan around, well below each card.
    static let pivot = UnitPoint(x: 0.5, y: 1.75)
    static let dealtCards = 7

    static var height: CGFloat { cardSize.height + topRoom + bottomRoom }
}

/// The tilt for a card centered at `midX` in a hand `width` wide: the fan runs from
/// -spread/2 at the leading edge to +spread/2 at the trailing edge.
private func handTilt(midX: CGFloat, width: CGFloat) -> Angle {
    guard width > 0 else { return .zero }
    let position = min(max(midX / width * 2 - 1, -1), 1)
    return .degrees(position * HandMetrics.fanSpread / 2)
}

/// How a scrolling card is moved when it reaches an edge of the hand. Past the leading edge, cards
/// square up into a deck. Past the trailing edge, they tuck under the pinned next card. Each card
/// in a deck sits a little further out and lower than the one above it, so the pile shows its
/// edges. `depth` counts how many card-widths of scrolling the card has been pushed into its deck.
private struct DeckPlacement {
    var offset: CGSize = .zero
    var depth: CGFloat = 0

    /// How many layers down the pile the card shows, up to `deckLayers`.
    var layers: CGFloat { min(depth, HandMetrics.deckLayers) }

    init(minX: CGFloat, viewWidth: CGFloat) {
        guard viewWidth > 0 else { return }
        let metrics = HandMetrics.self
        let leadingEdge = metrics.deckEdge
        // Where a card sits exactly under the pinned next card.
        let trailingEdge = viewWidth - metrics.trailingInset - metrics.cardSize.width

        if minX < leadingEdge {
            depth = (leadingEdge - minX) / metrics.visibleStrip
            offset.width = leadingEdge - metrics.deckPeek * layers - minX
        } else if minX > trailingEdge {
            depth = (minX - trailingEdge) / metrics.visibleStrip
            offset.width = trailingEdge + metrics.deckPeek * layers - minX
        }
        offset.height = metrics.deckDrop * layers
    }
}

/// The milestone cards in an overlapping row that scrolls sideways, with the next milestone pinned
/// on top at the trailing end. It opens on the newest cards. Cards scrolled past either end stack
/// into a deck instead of being cut off, and each card tilts by where it sits, so the visible cards
/// always fan out like a hand.
///
/// The stack is eager because the decks' cards sit outside the visible frame; there are only a
/// few dozen cards even after years of use.
private struct MilestoneHand: View {
    let journey: DashboardHomeDetails.Journey?
    private let cards: [MilestoneCardContent]

    @State private var isDealt = false
    @State private var hovered: Int?
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(journey: DashboardHomeDetails.Journey?) {
        self.journey = journey
        self.cards = MilestoneCardContent.cards(for: journey)
    }

    var body: some View {
        let metrics = HandMetrics.self
        let nextIndex = cards.count
        let firstMilestone = DashboardHomeDetails.milestone(at: 0)

        ZStack(alignment: .bottomTrailing) {
            ScrollView(.horizontal) {
                HStack(spacing: metrics.visibleStrip - metrics.cardSize.width) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        PassedMilestoneCard(content: card, isLifted: hovered == index)
                            .modifier(dealAndHover(index: index))
                            .visualEffect { content, proxy in
                                let frame = proxy.frame(in: .scrollView(axis: .horizontal))
                                let viewWidth = proxy.bounds(of: .scrollView(axis: .horizontal))?.width ?? 0
                                let deck = DeckPlacement(minX: frame.minX, viewWidth: viewWidth)
                                return content
                                    .scaleEffect(1 - 0.01 * deck.layers)
                                    .rotationEffect(handTilt(midX: frame.midX + deck.offset.width, width: viewWidth), anchor: HandMetrics.pivot)
                                    .offset(deck.offset)
                                    .opacity(1 - min(max(deck.depth - HandMetrics.deckLayers, 0), 1))
                            }
                    }
                }
                .padding(.top, metrics.topRoom)
                .padding(.bottom, metrics.bottomRoom)
                .padding(.leading, metrics.leadingInset)
                // The newest card rests partly under the pinned next card.
                .padding(.trailing, metrics.trailingInset + metrics.visibleStrip)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.trailing)
            .defaultScrollAnchor(.trailing, for: .sizeChanges)
            // A short hand still sits against the next card.
            .defaultScrollAnchor(.trailing, for: .alignment)

            NextMilestoneCard(
                words: journey?.next ?? firstMilestone,
                wordsToGo: journey?.wordsToNext ?? firstMilestone,
                progress: isDealt ? (journey?.progressToNext ?? 0) : 0,
                isLifted: hovered == nextIndex
            )
            .modifier(dealAndHover(index: nextIndex))
            .rotationEffect(
                handTilt(midX: width - metrics.trailingInset - metrics.cardSize.width / 2, width: width),
                anchor: metrics.pivot
            )
            .padding(.trailing, metrics.trailingInset)
            .padding(.bottom, metrics.bottomRoom)
        }
        .frame(height: metrics.height)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Milestones"))
        .onAppear(perform: deal)
    }

    private func dealAndHover(index: Int) -> DealAndHover {
        let fromEnd = cards.count - index
        return DealAndHover(
            index: index,
            hovered: $hovered,
            isDealt: isDealt,
            dealDelay: Double(max(HandMetrics.dealtCards - fromEnd, 0)) * 0.06,
            reduceMotion: reduceMotion
        )
    }

    private func deal() {
        guard !isDealt else { return }
        if reduceMotion {
            isDealt = true
        } else {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.82).delay(0.05)) {
                isDealt = true
            }
        }
    }
}

/// Hover and the deal-in. The newest cards arrive last, the next card after them.
private struct DealAndHover: ViewModifier {
    let index: Int
    @Binding var hovered: Int?
    let isDealt: Bool
    let dealDelay: Double
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .contentShape(MilestoneCardShape.shape)
            .onHover { inside in
                // Cards overlap, so the card entered last wins.
                if inside {
                    hovered = index
                } else if hovered == index {
                    hovered = nil
                }
            }
            .opacity(isDealt ? 1 : 0)
            .offset(x: isDealt ? 0 : 40, y: isDealt ? 0 : 24)
            .animation(reduceMotion ? nil : .spring(response: 0.8, dampingFraction: 0.8).delay(dealDelay), value: isDealt)
    }
}

// MARK: - Cards

/// A passed milestone's text, formatted once when the hand is built rather than on every hover.
private struct MilestoneCardContent: Identifiable {
    let words: Int
    let date: String
    let footer: String
    let help: String

    var id: Int { words }

    static func cards(for journey: DashboardHomeDetails.Journey?) -> [MilestoneCardContent] {
        guard let journey else { return [] }
        let passed = journey.passed
        return passed.indices.map { index in
            let milestone = passed[index]
            let date = DashboardJourneyTile.dateText(milestone.date)
            let footer: String
            if index == 0 {
                let day = (Calendar.current.dateComponents([.day], from: journey.firstDay, to: milestone.date).day ?? 0) + 1
                footer = String(localized: "on day \(max(day, 1))", comment: "When the first milestone card was earned, such as 'on day 12'.")
            } else {
                let span = DashboardJourneyTile.spanText(from: passed[index - 1].date, to: milestone.date)
                footer = String(localized: "in \(span)", comment: "Time since the milestone before, such as 'in 2 weeks'.")
            }
            return MilestoneCardContent(
                words: milestone.words,
                date: date,
                footer: footer,
                help: String(localized: "\(Formatters.formattedNumber(milestone.words)) words on \(date)")
            )
        }
    }
}

private enum MilestoneCardShape {
    static let radius: CGFloat = 16

    static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}

private extension View {
    func milestoneCardFrame(isLifted: Bool, reduceMotion: Bool) -> some View {
        frame(width: HandMetrics.cardSize.width, height: HandMetrics.cardSize.height)
            .offset(y: isLifted ? -14 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.6), value: isLifted)
    }

    /// One soft shadow, put on the card's filled shape only, which is cheaper than shadowing the
    /// whole card with its text.
    func milestoneCardShadow() -> some View {
        shadow(color: AppTheme.Dashboard.ink.opacity(0.24), radius: 9, y: 7)
    }
}

private struct PassedMilestoneCard: View {
    let content: MilestoneCardContent
    let isLifted: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(content.date)
                .font(.system(size: 11, weight: .semibold))
                .opacity(0.75)

            Spacer(minLength: 0)

            MilestoneValue(words: content.words)

            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(height: 1)
                .padding(.top, 12)

            Text(content.footer)
                .font(.system(size: 10.5, weight: .semibold))
                .opacity(0.85)
                .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            let shape = MilestoneCardShape.shape
            shape
                .fill(LinearGradient(
                    colors: [AppTheme.Dashboard.blueSoft, AppTheme.Dashboard.blue, AppTheme.Dashboard.blueDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .milestoneCardShadow()
                .overlay { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
        }
        .milestoneCardFrame(isLifted: isLifted, reduceMotion: reduceMotion)
        .help(Text(content.help))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(content.help))
    }
}

private struct NextMilestoneCard: View {
    let words: Int
    let wordsToGo: Int
    let progress: Double
    let isLifted: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fillHeight: CGFloat { HandMetrics.cardSize.height * progress }

    private var toGoText: String {
        String(
            localized: "\(Formatters.formattedNumber(wordsToGo)) words to \(Formatters.formattedNumber(words))",
            comment: "Words left until the next milestone, such as '12,188 words to 280,000'."
        )
    }

    var body: some View {
        let shape = MilestoneCardShape.shape

        ZStack {
            // Ink over the lime and the usual text color over the paper, split at the fill line.
            labels
                .foregroundStyle(AppTheme.Text.primary)
            labels
                .foregroundStyle(AppTheme.Dashboard.ink)
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: fillHeight)
                }
        }
        .background {
            shape
                .fill(AppTheme.Dashboard.paper)
                .milestoneCardShadow()
                .overlay {
                    // Only the lime fill needs the card's corners cut, so only it is clipped.
                    ZStack(alignment: .bottom) {
                        Color.clear
                        LinearGradient.dashboardLimeBar
                            .frame(height: fillHeight)
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(AppTheme.Dashboard.limeEdge)
                                    .frame(height: 1.5)
                                    .opacity(progress > 0 ? 1 : 0)
                            }
                    }
                    .clipShape(shape)
                }
                .overlay { shape.strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1) }
        }
        .milestoneCardFrame(isLifted: isLifted, reduceMotion: reduceMotion)
        .help(Text(toGoText))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Next milestone"))
        .accessibilityValue(Text(toGoText))
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Up next", comment: "Top of the next milestone card on the dashboard.")
                .font(.system(size: 11, weight: .semibold))
                .opacity(0.6)

            Spacer(minLength: 0)

            MilestoneValue(words: words)

            Rectangle()
                .fill(Color.primary.opacity(0.14))
                .frame(height: 1)
                .padding(.top, 12)

            Text(String(
                localized: "\(Formatters.formattedCompactNumber(wordsToGo)) to go",
                comment: "Words left until the next milestone, such as '37K to go'."
            ))
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.top, 8)
        }
        .lineLimit(1)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MilestoneValue: View {
    let words: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(DashboardJourneyTile.milestoneText(words))
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .tracking(-1.1)
                .minimumScaleFactor(0.7)
            Text("words")
                .font(.system(size: 11.5, weight: .semibold))
                .opacity(0.75)
        }
    }
}
