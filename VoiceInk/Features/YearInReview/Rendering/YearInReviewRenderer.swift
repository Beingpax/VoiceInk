import AppKit
import Metal
import os
import simd

enum YearInReviewRenderingError: Error {
    case unavailable
}

struct YearInReviewFrame {
    var from: YearInReviewShape
    var to: YearInReviewShape
    var progress: Float = 1
    var interrupted: (from: YearInReviewShape, progress: Float)?
    var time: Float
    var camera: YearInReviewCamera
    var pointer: SIMD2<Float> = [9, 9]
    var highlightedDay = -1
    var tint: SIMD3<Float>
    var exposure: Float
    /// 0 is dark mode, 1 is light mode.
    var daylight: Float
    /// 1 keeps the app icon's own colors in light mode.
    var trueColor: Float = 0
}

final class YearInReviewRenderer: @unchecked Sendable {
    /// Matches `Uniforms` in the shader.
    private struct Uniforms {
        var matrix: simd_float4x4
        var frame: SIMD4<Float>
        var pointer: SIMD4<Float>
        var days: SIMD4<Float>
        var story: SIMD4<Float>
        var modes: SIMD4<Float>
        var extra: SIMD2<Float>
        var shapes: SIMD4<Int32>
    }

    private struct Finish {
        var tint: SIMD4<Float>
        var frame: SIMD4<Float>
    }

    private struct Targets {
        let lights: MTLTexture
        let glow: (MTLTexture, MTLTexture)
        let haze: (MTLTexture, MTLTexture)
    }

    static let pixelFormat = MTLPixelFormat.bgra8Unorm
    private static let lightFormat = MTLPixelFormat.rgba16Float
    /// The light count the scenes were tuned for.
    private static let designedLights: Float = 412_000

    let device: MTLDevice
    let story: YearInReviewStory
    private let queue: MTLCommandQueue
    private let lightPipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState
    private let finishPipeline: MTLRenderPipelineState
    private let days: MTLBuffer
    private let art: MTLBuffer
    private let loudness: [Float]
    private let modes: SIMD4<Float>
    private let fifthMode: Float
    private let emptyDays: Float
    private let lightCount: Int
    private var drawnLights: Int
    private var targets: Targets?

    private let gpuTime = OSAllocatedUnfairLock(initialState: 0.0)

    /// Slow, so call it off the main thread.
    init(story: YearInReviewStory) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
            let library = device.makeDefaultLibrary()
        else { throw YearInReviewRenderingError.unavailable }

        self.device = device
        self.queue = queue
        self.story = story

        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat, adds: Bool = false) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            if adds {
                descriptor.colorAttachments[0].isBlendingEnabled = true
                descriptor.colorAttachments[0].destinationRGBBlendFactor = .one
                descriptor.colorAttachments[0].destinationAlphaBlendFactor = .one
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        lightPipeline = try pipeline("yearLightVertex", "yearLightFragment", Self.lightFormat, adds: true)
        blurPipeline = try pipeline("yearScreenVertex", "yearBlurFragment", Self.lightFormat)
        finishPipeline = try pipeline("yearScreenVertex", "yearFinishFragment", Self.pixelFormat)

        let data = story.data
        lightCount = max(1, data.totalWords / story.wordsPerLight)
        drawnLights = lightCount
        guard let days = Self.makeDays(data, count: lightCount, wordsPerLight: story.wordsPerLight, device: device),
            let art = YearInReviewArtwork.makeBuffer(for: data, device: device)
        else { throw YearInReviewRenderingError.unavailable }
        self.days = days
        self.art = art

        let loudest = Float(max(data.dailyWords[data.bestDay], 1))
        loudness = data.dailyWords.map { Float($0) / loudest }

        let heights = YearInReviewStory.modeHeights(data)
        func height(_ index: Int) -> Float { heights.indices.contains(index) ? heights[index] : 0 }
        modes = [height(0), height(1), height(2), height(3)]
        fifthMode = height(4)
        emptyDays = Float(YearInReviewCity(data).emptyDays)
    }

    private static func makeDays(_ data: YearInReviewData, count: Int, wordsPerLight: Int, device: MTLDevice) -> MTLBuffer? {
        guard let buffer = device.makeBuffer(length: count * MemoryLayout<UInt16>.stride, options: .storageModeShared) else {
            return nil
        }
        var days = UnsafeMutableBufferPointer(
            start: buffer.contents().bindMemory(to: UInt16.self, capacity: count), count: count)
        var day = 0, wordsThroughDay = data.dailyWords.first ?? 0
        for index in 0..<count {
            while index * wordsPerLight >= wordsThroughDay, day < data.dailyWords.count - 1 {
                day += 1
                wordsThroughDay += data.dailyWords[day]
            }
            days[index] = UInt16(day)
        }
        days.shuffle()
        return buffer
    }

    // MARK: - Drawing

    var averageGPUTime: Double { gpuTime.withLock { $0 } }

    func resetGPUTime() { gpuTime.withLock { $0 = 0 } }

    func reduceLights() -> Bool {
        guard drawnLights > lightCount / 4 else { return false }
        drawnLights /= 2
        return true
    }

    func draw(_ frame: YearInReviewFrame, into pass: MTLRenderPassDescriptor, size: CGSize, presenting drawable: MTLDrawable) {
        guard let targets = targets(for: size), let commands = queue.makeCommandBuffer() else { return }
        encode(frame, targets: targets, pass: pass, commands: commands)
        commands.present(drawable)
        commands.addCompletedHandler { [gpuTime] buffer in
            let seconds = buffer.gpuEndTime - buffer.gpuStartTime
            gpuTime.withLock { $0 = $0 == 0 ? seconds : $0 * 0.95 + seconds * 0.05 }
        }
        commands.commit()
    }

    func image(of frame: YearInReviewFrame, width: Int, height: Int) async -> CGImage? {
        guard let targets = makeTargets(width: width, height: height), let commands = queue.makeCommandBuffer() else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        // Only Apple GPUs can share textures with the CPU.
        descriptor.storageMode = device.supportsFamily(.apple1) ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        encode(frame, targets: targets, pass: pass, commands: commands)
        if descriptor.storageMode == .managed, let blit = commands.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        await withCheckedContinuation { continuation in
            commands.addCompletedHandler { _ in continuation.resume() }
            commands.commit()
        }
        guard commands.status == .completed else { return nil }

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            let bytes = context.data
        else { return nil }
        texture.getBytes(bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }

    private func encode(_ frame: YearInReviewFrame, targets: Targets, pass: MTLRenderPassDescriptor, commands: MTLCommandBuffer) {
        let width = Float(targets.lights.width), height = Float(targets.lights.height), aspect = width / height
        // Fewer lights are drawn larger to fill the same space.
        let sparsity = Self.designedLights / Float(drawnLights)
        var uniforms = Uniforms(
            matrix: frame.camera.matrix,
            frame: [frame.camera.shift.x, frame.camera.shift.y, aspect, max(1.25, height / 900 * 1.45) * pow(sparsity, 0.2)],
            pointer: [frame.pointer.x, frame.pointer.y, frame.time, frame.progress],
            days: [
                Float(story.data.bestDay), Float(frame.highlightedDay), Float(max(story.data.longestStreak.count, 1)), emptyDays,
            ],
            story: [
                story.savedShare, Float(loudness.count), max(1, frame.camera.distance / 4.9), Float(story.daypart.rawValue),
            ],
            modes: modes, extra: [fifthMode, frame.interrupted?.progress ?? 0],
            shapes: [frame.from.rawValue, frame.to.rawValue, frame.interrupted?.from.rawValue ?? -1, 0]
        )

        render(to: targets.lights, commands: commands, clears: true) { encoder in
            encoder.setRenderPipelineState(lightPipeline)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setVertexBuffer(days, offset: 0, index: 1)
            encoder.setVertexBytes(loudness, length: loudness.count * MemoryLayout<Float>.stride, index: 2)
            encoder.setVertexBuffer(art, offset: 0, index: 3)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: drawnLights)
        }

        blur(targets.lights, to: targets.glow.0, by: [1, 0], commands: commands)
        blur(targets.glow.0, to: targets.glow.1, by: [0, 1], commands: commands)
        blur(targets.glow.1, to: targets.haze.0, by: [1, 0], commands: commands)
        blur(targets.haze.0, to: targets.haze.1, by: [0, 1], commands: commands)
        blur(targets.haze.1, to: targets.haze.0, by: [2, 0], commands: commands)
        blur(targets.haze.0, to: targets.haze.1, by: [0, 2], commands: commands)

        let area = min(2.2, max(0.6, pow(width * height / 1.3e6, 0.35)))
        let exposure = frame.exposure * area * pow(sparsity, 0.6) * (aspect < 1 ? 0.7 : 1)
        var finish = Finish(
            tint: SIMD4<Float>(frame.tint, exposure),
            frame: [aspect, frame.time.truncatingRemainder(dividingBy: 10), frame.daylight, frame.trueColor])
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(finishPipeline)
        encoder.setFragmentBytes(&finish, length: MemoryLayout<Finish>.stride, index: 0)
        encoder.setFragmentTexture(targets.lights, index: 0)
        encoder.setFragmentTexture(targets.glow.1, index: 1)
        encoder.setFragmentTexture(targets.haze.1, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func blur(_ source: MTLTexture, to target: MTLTexture, by direction: SIMD2<Float>, commands: MTLCommandBuffer) {
        var offset = direction / SIMD2<Float>(Float(target.width), Float(target.height))
        render(to: target, commands: commands, clears: false) { encoder in
            encoder.setRenderPipelineState(blurPipeline)
            encoder.setFragmentTexture(source, index: 0)
            encoder.setFragmentBytes(&offset, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    private func render(
        to texture: MTLTexture, commands: MTLCommandBuffer, clears: Bool, using body: (MTLRenderCommandEncoder) -> Void
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = clears ? .clear : .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        body(encoder)
        encoder.endEncoding()
    }

    private func targets(for size: CGSize) -> Targets? {
        let width = Int(size.width), height = Int(size.height)
        if let targets, targets.lights.width == width, targets.lights.height == height { return targets }
        targets = nil
        targets = makeTargets(width: width, height: height)
        return targets
    }

    private func makeTargets(width: Int, height: Int) -> Targets? {
        func texture(_ divisor: Int) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Self.lightFormat, width: max(1, width / divisor), height: max(1, height / divisor), mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard width > 0, height > 0, let lights = texture(1), let glowA = texture(4), let glowB = texture(4),
            let hazeA = texture(12), let hazeB = texture(12)
        else { return nil }
        return Targets(lights: lights, glow: (glowA, glowB), haze: (hazeA, hazeB))
    }
}
