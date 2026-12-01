import AppKit
import SwiftUI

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
