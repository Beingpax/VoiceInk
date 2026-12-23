import AppKit
import Metal

enum YearInReviewArtwork {
    /// Matches `ArtPoint` in the shader. Intel Macs have no `Float16`.
    private struct Point {
        var place = SIMD4<Float>()
        var color = SIMD4<Float>()
    }

    /// Matches `ART_COUNT` in the shader.
    private static let pointsPerPicture = 65_536

    static func makeBuffer(for data: YearInReviewData, device: MTLDevice) -> MTLBuffer? {
        let length = pointsPerPicture * 3 * MemoryLayout<Point>.stride
        guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else { return nil }
        let points = buffer.contents().bindMemory(to: Point.self, capacity: pointsPerPicture * 3)
        points.initialize(repeating: Point(), count: pointsPerPicture * 3)
        var random = SystemRandomNumberGenerator()

        autoreleasepool {
            fill(points, size: CGSize(width: 1_200, height: 460), worldWidth: 3.7, using: &random) { rect in
                draw(String(data.year), size: 440, maxWidth: 1_160, at: CGPoint(x: rect.midX, y: rect.midY))
            }
        }
        if data.topWords.count >= 5 {
            autoreleasepool { fillWords(points + pointsPerPicture, words: data.topWords, using: &random) }
        }
        if let app = data.topApp {
            autoreleasepool {
                fill(
                    points + pointsPerPicture * 2, size: CGSize(width: 512, height: 512), worldWidth: 1.9, usesColor: true,
                    using: &random
                ) { rect in
                    drawIcon(of: app, in: rect)
                }
            }
        }
        return buffer
    }

    // MARK: - Words

    private struct PlacedWord {
        let text: String
        let size: CGFloat
        let frame: CGRect
    }

    private static func fillWords(
        _ points: UnsafeMutablePointer<Point>, words: [YearInReviewData.Item], using random: inout SystemRandomNumberGenerator
    ) {
        let canvas = CGSize(width: 1_760, height: 900)
        let palette: [SIMD3<Float>] = [
            [1, 1, 1], [0.70, 0.73, 1], [0.96, 0.35, 0.62], [0.30, 0.79, 0.94], [0.48, 0.30, 1], [1, 0.56, 0.10],
            [0.70, 0.73, 1], [0.96, 0.35, 0.62], [0.30, 0.79, 0.94],
        ]
        let placed = place(words, in: canvas)
        let areas = placed.enumerated().map { $0.offset == 0 ? 0 : $0.element.frame.width * $0.element.frame.height }
        let otherArea = max(areas.reduce(0, +), 1)
        var next = 0
        for (index, word) in placed.enumerated() {
            let share = index == 0 ? 0.2 : 0.8 * areas[index] / otherArea
            let isLast = index == placed.count - 1
            let count = isLast ? pointsPerPicture - next : Int(share * Double(pointsPerPicture))
            fill(
                points + next, count: count, size: canvas, area: word.frame.insetBy(dx: -10, dy: -word.size * 0.2), worldWidth: 4.4,
                layer: Float(index), color: palette[index % palette.count], using: &random
            ) { _ in
                draw(word.text, size: word.size, at: CGPoint(x: word.frame.midX, y: word.frame.midY))
            }
            next += count
        }
        var mixed = UnsafeMutableBufferPointer(start: points, count: pointsPerPicture)
        mixed.shuffle(using: &random)
    }

    private static func place(_ words: [YearInReviewData.Item], in canvas: CGSize) -> [PlacedWord] {
        let bounds = CGRect(origin: .zero, size: canvas).insetBy(dx: 10, dy: 10)
        let scale: CGFloat = words.count < 20 ? 1.25 : 1
        var placed: [PlacedWord] = []
        for (index, word) in words.enumerated() {
            // Japanese characters need more room to stay readable.
            let smallest: CGFloat = word.name.unicodeScalars.contains { $0.value >= 0x3041 } ? 74 : 46
            var size = scale * (index == 0 ? 220 : max(smallest, 190 * pow(CGFloat(index + 1), -0.42)))
            let natural = measure(word.name, size: size)
            let limit = canvas.width * (index == 0 ? 0.94 : 0.42)
            if natural.width > limit { size *= limit / natural.width }
            // A word that finds no room gets smaller.
            for shrink in [1, 0.85, 0.7, 0.55] as [CGFloat] {
                guard let frame = freeFrame(for: measure(word.name, size: size * shrink), index: index, among: placed, in: bounds)
                else { continue }
                placed.append(PlacedWord(text: word.name, size: size * shrink, frame: frame))
                break
            }
        }
        return placed
    }

    private static func freeFrame(for size: CGSize, index: Int, among placed: [PlacedWord], in bounds: CGRect) -> CGRect? {
        let gap = max(18, min(36, size.height * 0.34))
        for step in 0..<700 {
            let turn = CGFloat(step) * 0.31 + CGFloat(index) * 2.4, radius = CGFloat(step) * 1.15
            let center = CGPoint(x: bounds.midX + cos(turn) * radius * 1.9, y: bounds.midY + sin(turn) * radius)
            let frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
            if bounds.contains(frame), !placed.contains(where: { $0.frame.insetBy(dx: -gap, dy: -2).intersects(frame) }) { return frame }
        }
        return nil
    }

    // MARK: - Drawing

    private static func font(_ size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .heavy)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    private static func measure(_ text: String, size: CGFloat) -> CGSize {
        let width = (text as NSString).size(withAttributes: [.font: font(size)]).width
        return CGSize(width: width, height: size * 0.98)
    }

    private static func draw(_ text: String, size: CGFloat, maxWidth: CGFloat = .infinity, at center: CGPoint) {
        var size = size
        let width = (text as NSString).size(withAttributes: [.font: font(size)]).width
        if width > maxWidth { size *= maxWidth / width }
        let string = NSAttributedString(string: text, attributes: [.font: font(size), .foregroundColor: NSColor.white])
        let bounds = string.size()
        string.draw(at: CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2))
    }

    private static func drawIcon(of app: YearInReviewData.TopApp, in rect: CGRect) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            NSWorkspace.shared.icon(forFile: url.path).draw(in: rect)
            return
        }
        // The app was removed, so use its initial.
        NSColor(srgbRed: 0.26, green: 0.32, blue: 1, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: 50, dy: 50), xRadius: 95, yRadius: 95).fill()
        draw(String(app.name.prefix(1)).uppercased(), size: 280, at: CGPoint(x: rect.midX, y: rect.midY))
    }

    // MARK: - Sampling

    private static func fill(
        _ points: UnsafeMutablePointer<Point>, count: Int = pointsPerPicture, size: CGSize, area: CGRect? = nil,
        worldWidth: Float, layer: Float = 0, color: SIMD3<Float> = [1, 1, 1], usesColor: Bool = false,
        using random: inout SystemRandomNumberGenerator, drawing: (CGRect) -> Void
    ) {
        // Drawing only the needed area keeps many small words fast.
        let canvas = CGRect(origin: .zero, size: size), area = (area ?? canvas).integral.intersection(canvas)
        let width = Int(area.width), height = Int(area.height)
        guard count > 0, width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.translateBy(x: -area.minX, y: -area.minY)
        drawing(canvas)
        NSGraphicsContext.restoreGraphicsState()

        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return }
        var inside: [Int32] = []
        inside.reserveCapacity(width * height / 8)
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) where pixels[(y * width + x) * 4 + 3] > 128 {
                inside.append(Int32(y * width + x))
            }
        }
        guard !inside.isEmpty else { return }

        let left = Float(area.minX - size.width / 2), top = Float(area.maxY - size.height / 2)
        for index in 0..<count {
            let pixel = Int(inside[Int.random(in: 0..<inside.count, using: &random)])
            let x = Float(pixel % width) + Float.random(in: 0..<2, using: &random)
            let y = Float(pixel / width) + Float.random(in: 0..<2, using: &random)
            var tone = color
            if usesColor {
                // Roughly sRGB to linear.
                let raw = SIMD3<Float>(Float(pixels[pixel * 4]), Float(pixels[pixel * 4 + 1]), Float(pixels[pixel * 4 + 2])) / 255
                tone = raw * raw + SIMD3<Float>(0.012, 0.014, 0.035)
            }
            points[index].place = SIMD4<Float>(
                (x + left) / Float(size.width) * worldWidth, (top - y) / Float(size.width) * worldWidth, layer, 0)
            points[index].color = SIMD4<Float>(tone, 1)
        }
    }
}
