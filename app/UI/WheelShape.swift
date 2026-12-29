import Foundation
import simd

/// The leather of the wheel: rim, side grips and the lower spoke, blended into one another like the real thing.
/// Everything is measured from a photo in which the rim is 1000 wide. X points right, Y up, Z at the driver.
enum WheelShape {
    static let ringRadius: Float = 451
    /// Where smooth leather meets the dimpled grips, in degrees from horizontal.
    static let seams: (upper: Float, lower: Float) = (43, -30)

    struct Mesh {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], triangles: [UInt32] = []
    }

    /// Degrees above the horizontal, the same on both sides.
    static func elevation(_ x: Float, _ y: Float) -> Float { atan2(y, abs(x)) * 180 / .pi }

    /// 1 on the grips, 0 on the smooth parts, with a short transition.
    static func grip(_ x: Float, _ y: Float) -> Float {
        let e = elevation(x, y)
        return smoothstep(seams.lower - 1.5, seams.lower + 6, e) * (1 - smoothstep(seams.upper - 6, seams.upper + 1.5, e))
    }

    /// The grips are a little thicker, which has to come gradually to look right.
    private static func swelling(_ x: Float, _ y: Float) -> Float {
        let e = elevation(x, y)
        return smoothstep(-34, -8, e) * (1 - smoothstep(18, 50, e))
    }

    /// Distance to the surface, negative inside.
    static func distance(_ p: SIMD3<Float>) -> Float {
        let r = simd_length(SIMD2(p.x, p.y))
        let rim = simd_length(SIMD2(r - ringRadius, p.z * 0.96)) - (45 + 2.5 * swelling(p.x, p.y))

        // Side spokes: tall where they leave the rim, slimmer where they meet the plate.
        let x = abs(p.x), out = min(max((x - 282) / 130, 0), 1)
        let side = box(SIMD3(x - 380, p.y + 2, p.z), half: SIMD3(92, 58 + 10 * out, 27 + 8 * out), radius: 20)
        // The lower spoke, wider towards the rim.
        let down = min(max((-p.y - 287) / 120, 0), 1)
        let lower = box(SIMD3(p.x, p.y + 360, p.z), half: SIMD3(92 + 8 * down * down, 94, 24 + 6 * down), radius: 14)
        // Blending makes things fatter, so only on the inner side of the rim, where the fillets are.
        let inner = 1 - smoothstep(392, 462, r)
        return blend(blend(rim, side, 6 + 104 * inner), lower, 6 + 70 * inner)
    }

    private static func box(_ p: SIMD3<Float>, half: SIMD3<Float>, radius: Float) -> Float {
        let q = simd_abs(p) - half + radius
        return simd_length(simd_max(q, .zero)) + min(q.max(), 0) - radius
    }

    private static func blend(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    static func smoothstep(_ from: Float, _ to: Float, _ x: Float) -> Float {
        let t = min(max((x - from) / (to - from), 0), 1)
        return t * t * (3 - 2 * t)
    }

    static func normal(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let e: Float = 0.6
        return simd_normalize(SIMD3(distance(p + SIMD3(e, 0, 0)) - distance(p - SIMD3(e, 0, 0)),
                                    distance(p + SIMD3(0, e, 0)) - distance(p - SIMD3(0, e, 0)),
                                    distance(p + SIMD3(0, 0, e)) - distance(p - SIMD3(0, 0, e))))
    }

    /// Turns the distance into triangles: one point per cell that the surface passes through, then moved exactly onto it.
    static func mesh(step: Float = 6) -> Mesh {
        let low = SIMD3<Float>(-516, -516, -72), size = SIMD3<Int>(Int(1032 / step) + 1, Int(1032 / step) + 1, Int(144 / step) + 1)
        func index(_ x: Int, _ y: Int, _ z: Int) -> Int { (z * size.y + y) * size.x + x }
        var values = [Float](repeating: 0, count: size.x * size.y * size.z)
        values.withUnsafeMutableBufferPointer { buffer in
            let target = buffer // each slice writes only its own part
            DispatchQueue.concurrentPerform(iterations: size.z) { z in
                for y in 0..<size.y { for x in 0..<size.x {
                    target[index(x, y, z)] = distance(low + SIMD3(Float(x), Float(y), Float(z)) * step)
                } }
            }
        }

        var mesh = Mesh(), vertex = [Int32](repeating: -1, count: values.count)
        let corners = (0..<8).map { SIMD3<Int>($0 & 1, $0 >> 1 & 1, $0 >> 2 & 1) }
        let edges = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        for z in 0..<(size.z - 1) { for y in 0..<(size.y - 1) { for x in 0..<(size.x - 1) {
            let v = corners.map { values[index(x + $0.x, y + $0.y, z + $0.z)] }
            guard v.contains(where: { $0 < 0 }), v.contains(where: { $0 >= 0 }) else { continue }
            var sum = SIMD3<Float>.zero, count: Float = 0
            for (a, b) in edges where (v[a] < 0) != (v[b] < 0) {
                let t = v[a] / (v[a] - v[b]), from = SIMD3<Float>(corners[a]), to = SIMD3<Float>(corners[b])
                sum += from + (to - from) * t
                count += 1
            }
            var p = low + (SIMD3(Float(x), Float(y), Float(z)) + sum / count) * step
            for _ in 0..<3 { p -= normal(p) * distance(p) }
            vertex[index(x, y, z)] = Int32(mesh.positions.count)
            mesh.positions.append(p)
            mesh.normals.append(normal(p))
        } } }

        // Every grid edge that the surface crosses gives a four-sided face between the cells around it.
        let axes: [(SIMD3<Int>, SIMD3<Int>, SIMD3<Int>)] = [(SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)), (SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 0)),
                                                            (SIMD3(0, 0, 1), SIMD3(1, 0, 0), SIMD3(0, 1, 0))]
        for z in 1..<(size.z - 1) { for y in 1..<(size.y - 1) { for x in 1..<(size.x - 1) {
            let here = index(x, y, z)
            for (axis, u, v) in axes {
                let inside = values[here] < 0
                guard inside != (values[here + index(axis.x, axis.y, axis.z)] < 0) else { continue }
                let (du, dv) = (index(u.x, u.y, u.z), index(v.x, v.y, v.z))
                let q = [here - du - dv, here - dv, here, here - du].map { vertex[$0] }
                guard q.allSatisfy({ $0 >= 0 }) else { continue }
                let f = q.map(UInt32.init), order = inside ? [0, 1, 2, 0, 2, 3] : [0, 2, 1, 0, 3, 2]
                mesh.triangles += order.map { f[$0] }
            }
        } } }
        return mesh
    }
}
