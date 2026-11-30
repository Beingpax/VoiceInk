import AppKit
import SwiftUI

// MARK: - Model

/// Apps dictations were pasted into for one period: mosaic tiles, the top app and the fastest grower.
struct InsightsAppsModel {
    struct Tile: Identifiable, Equatable {
        /// Nil for the grouped "other apps" tile.
        let bundleID: String?
        let name: String
        let words: Int
        let sessions: Int
        let share: Double

        var id: String { bundleID ?? "other" }
    }

    struct Growth {
        let tile: Tile
        let change: Double
        let comparison: String
    }

    /// The largest apps get their own tile; the rest share one.
    static let maximumTiles = 8
    /// Minimum share of words to count as growing.
    private static let minimumGrowthShare = 0.05
    /// Minimum words in the previous window, so a tiny base can't look like a big jump.
    private static let minimumPreviousWords = 100
    private static let minimumGrowth = 0.1

    let tiles: [Tile]
    let leader: Tile
    let growth: Growth?

    init?(summary: DashboardStatsSummary, period: DashboardInsightPeriod, now: Date = Date()) {
        let activity = summary.activity(for: period)
        let apps = (activity.appUsage ?? [:]).values
            .filter { $0.words > 0 }
            .sorted { $0.words == $1.words ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : $0.words > $1.words }
        let totalWords = apps.reduce(0) { $0 + $1.words }
        guard totalWords > 0 else { return nil }

        func share(_ words: Int) -> Double { Double(words) / Double(totalWords) }

        var tiles = apps.prefix(Self.maximumTiles).map {
            Tile(bundleID: $0.bundleID, name: $0.name, words: $0.words, sessions: $0.sessions, share: share($0.words))
        }
        let rest = apps.dropFirst(Self.maximumTiles)
        if !rest.isEmpty {
            let words = rest.reduce(0) { $0 + $1.words }
            tiles.append(Tile(
                bundleID: nil,
                name: String(localized: "\(rest.count) other apps"),
                words: words,
                sessions: rest.reduce(0) { $0 + $1.sessions },
                share: share(words)
            ))
        }
        guard let leader = tiles.first else { return nil }

        self.tiles = tiles
        self.leader = leader

        growth = Self.growth(
            tiles: tiles,
            leader: leader,
            previousWords: activity.previousAppWords,
            period: period,
            windows: DashboardPeriodWindows(now: now),
            trackingStart: summary.appTrackingStart
        )
    }

    /// Only for 7 and 30 days, and only once the whole window before was tracked.
    private static func growth(
        tiles: [Tile],
        leader: Tile,
        previousWords: [String: Int]?,
        period: DashboardInsightPeriod,
        windows: DashboardPeriodWindows,
        trackingStart: Date?
    ) -> Growth? {
        let previousStart: Date
        let comparison: String
        switch period {
        case .lastSevenDays:
            previousStart = windows.previousSevenDayInterval.start
            comparison = String(localized: "the 7 days before")
        case .lastThirtyDays:
            previousStart = windows.previousThirtyDayInterval.start
            comparison = String(localized: "the 30 days before")
        case .today, .thisYear, .allTime:
            return nil
        }
        guard let previousWords, let trackingStart, trackingStart <= previousStart else { return nil }

        return tiles
            .filter { $0.bundleID != nil && $0.id != leader.id && $0.share >= minimumGrowthShare }
            .compactMap { tile -> Growth? in
                guard let bundleID = tile.bundleID, let before = previousWords[bundleID], before >= minimumPreviousWords
                else {
                    return nil
                }
                let change = Double(tile.words) / Double(before) - 1
                return change >= minimumGrowth ? Growth(tile: tile, change: change, comparison: comparison) : nil
            }
            .max { $0.change < $1.change }
    }
}

// MARK: - Card

/// "Where you use VoiceInk": apps sized by their share of words.
struct InsightsAppsCard: View {
    let model: InsightsAppsModel

    /// Icons and tile colors, loaded off the main thread.
    @State private var loadedVisuals: [String: InsightsAppVisual] = [:]

    private var bundleIDs: [String] { model.tiles.compactMap(\.bundleID) }

    private var visuals: [String: InsightsAppVisual] {
        loadedVisuals.isEmpty ? InsightsAppVisuals.cached(bundleIDs) : loadedVisuals
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Where you use VoiceInk")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.Text.primary)
                .accessibilityAddTraits(.isHeader)

            headline
                .font(.system(size: 20, weight: .semibold))
                .tracking(-0.3)
                .foregroundStyle(AppTheme.Text.primary)
                .fixedSize(horizontal: false, vertical: true)

            InsightsAppsMosaic(tiles: model.tiles, visuals: visuals)
                .frame(height: 300)
                .animation(.easeOut(duration: 0.25), value: loadedVisuals.count)
        }
        .fixedSize(horizontal: false, vertical: true)
        .dashboardInsightCardStyle(padding: 20, alignment: .topLeading)
        .task(id: bundleIDs) {
            loadedVisuals = await InsightsAppVisuals.load(bundleIDs)
        }
    }

    private var headline: Text {
        let leader = model.leader
        let leaderName = Text(leader.name).fontWeight(.bold)
        let leaderShare = InsightsFormat.percent(leader.share)

        if leader.share >= 0.995 {
            return Text("All of your dictations went to \(leaderName).")
        }

        guard let growth = model.growth else {
            return Text("\(leaderName) leads with \(leaderShare) of your words.")
        }

        let growerName = Text(growth.tile.name)
            .fontWeight(.bold)
            .foregroundColor(growth.tile.bundleID.flatMap { visuals[$0]?.tint } ?? AppTheme.Text.primary)
        let amount = InsightsFormat.percent(growth.change)
        return Text("\(leaderName) leads with \(leaderShare), but \(growerName) grew the most: up \(amount) on \(growth.comparison).")
    }
}

// MARK: - Mosaic

private struct InsightsAppsMosaic: View {
    let tiles: [InsightsAppsModel.Tile]
    let visuals: [String: InsightsAppVisual]

    private let gap: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let rects = InsightsTreemap.layout(
                tiles.map { Double($0.words) },
                in: CGRect(origin: .zero, size: proxy.size)
            )

            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                    if rects.indices.contains(index) {
                        let inner = rects[index].insetBy(dx: gap, dy: gap)
                        let size = CGSize(width: max(inner.width, 0), height: max(inner.height, 0))
                        InsightsAppTileView(tile: tile, visual: tile.bundleID.flatMap { visuals[$0] }, size: size)
                            .frame(width: size.width, height: size.height)
                            .offset(x: inner.minX, y: inner.minY)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .padding(-gap)
        .accessibilityElement(children: .contain)
    }
}

private struct InsightsAppTileView: View {
    let tile: InsightsAppsModel.Tile
    let visual: InsightsAppVisual?
    let size: CGSize

    private var isLarge: Bool { size.width > 170 && size.height > 120 }
    private var isMedium: Bool { size.width > 96 && size.height > 66 }
    private var showsShare: Bool { size.width > 34 && size.height > 22 }

    var body: some View {
        let tint = visual?.tint ?? InsightsAppVisuals.placeholderTint
        let share = InsightsFormat.percent(tile.share)

        VStack(alignment: .leading, spacing: 0) {
            if isLarge {
                HStack(spacing: 10) {
                    if let icon = visual?.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 30, height: 30)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    }
                    Text(tile.name)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(share)
                    .font(.system(size: 40, weight: .heavy))
                    .tracking(-1.6)
                    .monospacedDigit()
                Text("\(Formatters.formattedCompactNumber(tile.words)) words · \(tile.sessions) dictations")
                    .font(.system(size: 11.5, weight: .medium))
                    .opacity(0.85)
                    .lineLimit(1)
                    .padding(.top, 4)
            } else if isMedium {
                HStack(spacing: 7) {
                    // Show the icon when there's room.
                    if size.width >= 120, let icon = visual?.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 18, height: 18)
                            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    }
                    Text(tile.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(share)
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.6)
                    .monospacedDigit()
            } else if showsShare {
                Text(share)
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(.white)
        .padding(isLarge ? 14 : isMedium ? 11 : 7)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: isMedium ? 14 : 9, style: .continuous)
                .fill(LinearGradient(
                    colors: [tint.mix(with: .white, by: 0.18), tint],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .clipShape(RoundedRectangle(cornerRadius: isMedium ? 14 : 9, style: .continuous))
        .help("\(tile.name): \(share) of your words")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.name), \(share) of your words, \(tile.sessions) dictations")
    }
}

// MARK: - Treemap layout

/// Squarified treemap. `values` must be sorted largest first.
enum InsightsTreemap {
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else {
            return values.map { _ in .zero }
        }

        let scale = Double(rect.width * rect.height) / total
        let areas = values.map { max($0, 0) * scale }
        var result: [CGRect] = []
        result.reserveCapacity(areas.count)
        var remaining = rect
        var index = 0

        while index < areas.count {
            let side = Double(min(remaining.width, remaining.height))
            var row = [areas[index]]
            var next = index + 1
            while next < areas.count, worstRatio(row + [areas[next]], side: side) <= worstRatio(row, side: side) {
                row.append(areas[next])
                next += 1
            }

            let rowArea = row.reduce(0, +)
            if remaining.width >= remaining.height {
                let width = remaining.height > 0 ? CGFloat(rowArea) / remaining.height : 0
                var y = remaining.minY
                for area in row {
                    let height = width > 0 ? CGFloat(area) / width : 0
                    result.append(CGRect(x: remaining.minX, y: y, width: width, height: height))
                    y += height
                }
                remaining = CGRect(
                    x: remaining.minX + width,
                    y: remaining.minY,
                    width: max(remaining.width - width, 0),
                    height: remaining.height
                )
            } else {
                let height = remaining.width > 0 ? CGFloat(rowArea) / remaining.width : 0
                var x = remaining.minX
                for area in row {
                    let width = height > 0 ? CGFloat(area) / height : 0
                    result.append(CGRect(x: x, y: remaining.minY, width: width, height: height))
                    x += width
                }
                remaining = CGRect(
                    x: remaining.minX,
                    y: remaining.minY + height,
                    width: remaining.width,
                    height: max(remaining.height - height, 0)
                )
            }
            index = next
        }

        return result
    }

    private static func worstRatio(_ row: [Double], side: Double) -> Double {
        let sum = row.reduce(0, +)
        guard sum > 0, side > 0 else { return .infinity }
        return row.reduce(0) { worst, area in
            guard area > 0 else { return .infinity }
            return max(worst, max(side * side * area / (sum * sum), (sum * sum) / (side * side * area)))
        }
    }
}

// MARK: - App icons and tints

/// An app's icon and tile color. NSImage isn't Sendable, but each one is only read after it's made.
struct InsightsAppVisual: @unchecked Sendable {
    let icon: NSImage?
    let tint: Color
}

/// Loads and caches icons and tile colors off the main thread, only for apps shown in the card.
enum InsightsAppVisuals {
    static let placeholderTint = Color(nsColor: .systemGray)

    private final class Store: @unchecked Sendable {
        private let lock = NSLock()
        private var visuals: [String: InsightsAppVisual] = [:]

        func get(_ id: String) -> InsightsAppVisual? {
            lock.lock()
            defer { lock.unlock() }
            return visuals[id]
        }

        func set(_ visual: InsightsAppVisual, for id: String) {
            lock.lock()
            visuals[id] = visual
            lock.unlock()
        }
    }

    private static let store = Store()

    /// What is already cached. Cheap enough to call while drawing.
    static func cached(_ bundleIDs: [String]) -> [String: InsightsAppVisual] {
        var result: [String: InsightsAppVisual] = [:]
        for id in bundleIDs {
            result[id] = store.get(id)
        }
        return result
    }

    /// Loads anything missing in the background, then returns the visuals for `bundleIDs`.
    static func load(_ bundleIDs: [String]) async -> [String: InsightsAppVisual] {
        let missing = bundleIDs.filter { store.get($0) == nil }
        if !missing.isEmpty {
            await Task.detached(priority: .utility) {
                for id in missing where store.get(id) == nil {
                    store.set(makeVisual(for: id), for: id)
                }
            }.value
        }
        return cached(bundleIDs)
    }

    /// A fresh icon, so no other view draws it while it's sampled.
    private static func makeVisual(for bundleID: String) -> InsightsAppVisual {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return InsightsAppVisual(icon: nil, tint: placeholderTint)
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        return InsightsAppVisual(icon: icon, tint: dominantColor(of: icon) ?? placeholderTint)
    }

    /// The average of the icon's colorful pixels, kept saturated and dark enough for white text.
    private static func dominantColor(of image: NSImage) -> Color? {
        let side = 12
        var proposed = CGRect(x: 0, y: 0, width: 64, height: 64)
        guard let cgImage = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
            let context = CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            return nil
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        for index in 0..<(side * side) {
            let alpha = Double(pixels[index * 4 + 3]) / 255
            guard alpha > 0.5 else { continue }
            let r = Double(pixels[index * 4]) / 255 / alpha
            let g = Double(pixels[index * 4 + 1]) / 255 / alpha
            let b = Double(pixels[index * 4 + 2]) / 255 / alpha
            let maxChannel = max(r, g, b), minChannel = min(r, g, b)
            // Skip greys, whites and blacks.
            guard maxChannel > 0.12, maxChannel - minChannel > 0.12 else { continue }
            red += r
            green += g
            blue += b
            count += 1
        }

        guard count >= 6 else { return Color(nsColor: .systemGray).mix(with: .black, by: 0.15) }

        let average = NSColor(srgbRed: red / count, green: green / count, blue: blue / count, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)

        // Cap yellows lower so white text stays legible.
        let isYellow = hue > 0.1 && hue < 0.2
        let tuned = NSColor(
            hue: hue,
            saturation: min(max(saturation, 0.45), 0.85),
            brightness: min(max(brightness, 0.45), isYellow ? 0.66 : 0.78),
            alpha: 1
        )
        return Color(nsColor: tuned)
    }
}
