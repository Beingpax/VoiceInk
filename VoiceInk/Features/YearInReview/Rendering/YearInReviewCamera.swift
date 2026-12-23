import CoreGraphics
import simd

struct YearInReviewCamera {
    private static let focalLength: Float = 2.1

    let matrix: simd_float4x4
    let shift: SIMD2<Float>
    let distance: Float

    init(yaw: Float, pitch: Float, distance: Float, shift: SIMD2<Float>, aspect: Float) {
        let distance = distance * max(1, (aspect < 1 ? 1.02 : 1.42) / aspect)
        let near: Float = 0.1, far: Float = 100
        let projection = simd_float4x4(
            [Self.focalLength / aspect, 0, 0, 0],
            [0, Self.focalLength, 0, 0],
            [0, 0, far / (near - far), -1],
            [0, 0, near * far / (near - far), 0]
        )
        let move = simd_float4x4([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, -distance, 1])
        let tilt = simd_float4x4([1, 0, 0, 0], [0, cos(pitch), sin(pitch), 0], [0, -sin(pitch), cos(pitch), 0], [0, 0, 0, 1])
        let spin = simd_float4x4([cos(yaw), 0, -sin(yaw), 0], [0, 1, 0, 0], [sin(yaw), 0, cos(yaw), 0], [0, 0, 0, 1])
        matrix = projection * move * tilt * spin
        self.shift = shift
        self.distance = distance
    }

    func project(_ point: SIMD3<Float>, in size: CGSize) -> CGPoint {
        let clip = matrix * SIMD4<Float>(point, 1)
        let x = clip.x / clip.w + shift.x, y = clip.y / clip.w + shift.y
        return CGPoint(x: CGFloat(x + 1) / 2 * size.width, y: CGFloat(y + 1) / 2 * size.height)
    }
}
