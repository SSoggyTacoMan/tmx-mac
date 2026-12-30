import AppKit
import Metal
import simd

/// The surfaces of the wheel, worked out instead of photographed, so that nothing here belongs to anybody else.
enum WheelTextures {
    struct Leather { let color, roughness, normal: Any }

    static let device = MTLCreateSystemDefaultDevice()

    private static let queue = device?.makeCommandQueue()

    /// Large pictures go straight to the graphics chip. SceneKit would keep a second copy of each.
    private static func onChip(_ image: CGImage, isColor: Bool = false) -> Any {
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: isColor ? .rgba8Unorm_srgb : .rgba8Unorm, width: image.width, height: image.height, mipmapped: true)
        form.storageMode = .private
        guard let device, let bytes = image.dataProvider?.data as Data?,
              let source = bytes.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: bytes.count, options: .storageModeShared) }),
              let texture = device.makeTexture(descriptor: form), let work = queue?.makeCommandBuffer(), let blit = work.makeBlitCommandEncoder() else { return image }
        blit.copy(from: source, sourceOffset: 0, sourceBytesPerRow: image.bytesPerRow, sourceBytesPerImage: bytes.count,
                  sourceSize: MTLSize(width: image.width, height: image.height, depth: 1), to: texture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        work.commit()
        work.waitUntilCompleted()
        return texture
    }

    /// Covers the whole wheel as seen from the front, 1032 units across.
    static func leather(size: Int = 1536, grips: SIMD3<Float>? = nil) -> Leather {
        let unit = 1032 / Float(size)
        func place(_ i: Int, _ size: Int, _ unit: Float) -> (Float, Float) { ((Float(i % size) + 0.5) * unit - 516, 516 - (Float(i / size) + 0.5) * unit) }

        let height = field(size) { i in
            let (x, y) = place(i, size, unit), grip = WheelShape.grip(x, y)
            let grain = noise(x / 1.3 + 40, y / 1.3) * 0.20 + noise(x / 0.75, y / 0.75) * 0.14
            return grain * (1 - grip * 0.55) - dimple(x, y) * 0.95 * grip - seam(x, y) * 6
        }
        let color = image(size) { i in
            let (x, y) = place(i, size, unit), grip = WheelShape.grip(x, y)
            let light = (1 - 0.40 * dimple(x, y) * grip) * (1 - 0.85 * seam(x, y))
            guard let grips else { return SIMD3(repeating: (0.095 + 0.075 * grip) * light) }
            // Coloured leather ends exactly at the seam. A soft transition would look dirty.
            let e = WheelShape.elevation(x, y), isGrip = e > WheelShape.seams.lower && e < WheelShape.seams.upper
            return (isGrip ? grips : SIMD3(repeating: 0.095)) * light
        }
        let roughness = image(size / 4) { i in // changes only slowly
            let (x, y) = place(i, size / 4, unit * 4)
            return SIMD3(repeating: 0.29 + 0.25 * WheelShape.grip(x, y))
        }
        return Leather(color: onChip(color, isColor: true), roughness: onChip(roughness), normal: onChip(normals(height, size, strength: 0.9 / unit)))
    }

    /// Fine speckles, like powder-coated metal and rough plastic. Can be repeated.
    static func speckle(size: Int = 512, strength: Float) -> CGImage {
        let period = Float(size) / 4
        return normals(field(size) { i in
            let x = Float(i % size) / 4, y = Float(i / size) / 4
            return noise(x, y, period: period) + 0.5 * noise(x * 2, y * 2, period: period * 2)
        }, size, strength: strength)
    }

    /// Long scratches from left to right.
    static func brushed(size: Int = 512) -> (color: CGImage, normal: CGImage) {
        let lines = field(size) { i in
            let x = Float(i % size), y = Float(i / size)
            return 0.6 * noise(x / 64, y / 1.6, period: Float(size) / 64, periodY: Float(size) / 1.6) + 0.4 * noise(x / 128 + 7, y / 4, period: Float(size) / 128, periodY: Float(size) / 4)
        }
        return (image(size) { SIMD3(repeating: 0.26 + 0.11 * lines[$0]) }, normals(lines, size, strength: 0.55))
    }

    /// A photo studio in the dark: one large light above and strips all around.
    static func studio() -> CGImage {
        let width = 1024, height = 512
        return image(width, height) { i in
            let u = Float(i % width) / Float(width), v = Float(i / width) / Float(height)
            func light(_ cu: Float, _ cv: Float, _ w: Float, _ h: Float, _ soft: Float) -> Float {
                let du = abs(remainder(u - cu, 1)) - w / 2, dv = abs(v - cv) - h / 2
                return (1 - WheelShape.smoothstep(0, soft, du)) * (1 - WheelShape.smoothstep(0, soft, dv))
            }
            var sum: Float = 0.030 + 0.045 * (1 - v) + 1.0 * light(0.5, 0.17, 1, 0.13, 0.09)
            for front: Float in [0, 0.25, 0.5, 0.75] { // the same from every side, so that the direction does not matter
                sum += 0.6 * light(front - 0.09, 0.45, 0.018, 0.26, 0.03) + 0.05 * light(front, 0.5, 0.12, 0.2, 0.1)
            }
            let s = min(sum, 1)
            return SIMD3(s * 0.985, s * 0.99, s)
        }
    }

    // MARK: Patterns

    /// Dents in rings around the middle, the way the grips are stamped. 1 in the middle of a dent.
    private static func dimple(_ x: Float, _ y: Float) -> Float {
        let r = (x * x + y * y).squareRoot(), row = (r / 10.5).rounded(), ring = row * 10.5
        guard row > 0 else { return 0 }
        let count = (2 * .pi * ring / 11.5).rounded(), turn = atan2(y, x) / (2 * .pi) * count + (Int(row) % 2 == 0 ? 0 : 0.5)
        let along = (turn - turn.rounded()) / count * 2 * .pi * ring, across = r - ring
        return 1 - WheelShape.smoothstep(0.6, 2.7, (along * along + across * across).squareRoot())
    }

    /// The gaps between the pieces of leather.
    private static func seam(_ x: Float, _ y: Float) -> Float {
        let r = (x * x + y * y).squareRoot(), e = WheelShape.elevation(x, y)
        guard r > 380 else { return 0 }
        let away = min(abs(e - WheelShape.seams.upper), abs(e - WheelShape.seams.lower)) * .pi / 180 * r
        return 1 - WheelShape.smoothstep(1.2, 3.8, away)
    }

    private static func noise(_ x: Float, _ y: Float, period: Float = 0, periodY: Float? = nil) -> Float {
        let (fx, fy) = (x.rounded(.down), y.rounded(.down))
        let tx = WheelShape.smoothstep(0, 1, x - fx), ty = WheelShape.smoothstep(0, 1, y - fy)
        func random(_ cx: Float, _ cy: Float) -> Float {
            let wx = period > 0 ? cx - (cx / period).rounded(.down) * period : cx
            let py = periodY ?? period, wy = py > 0 ? cy - (cy / py).rounded(.down) * py : cy
            var h = UInt32(bitPattern: Int32(wx)) &* 374_761_393 &+ UInt32(bitPattern: Int32(wy)) &* 668_265_263
            h = (h ^ (h >> 13)) &* 1_274_126_177
            return Float((h ^ (h >> 16)) & 0xffff) / 32767.5 - 1
        }
        let top = random(fx, fy) + (random(fx + 1, fy) - random(fx, fy)) * tx
        let bottom = random(fx, fy + 1) + (random(fx + 1, fy + 1) - random(fx, fy + 1)) * tx
        return top + (bottom - top) * ty
    }

    // MARK: Pixels

    private static func field(_ size: Int, _ value: (Int) -> Float) -> [Float] {
        [Float](unsafeUninitializedCapacity: size * size) { buffer, count in
            let target = buffer
            DispatchQueue.concurrentPerform(iterations: size) { row in for i in row * size..<(row + 1) * size { target[i] = value(i) } }
            count = size * size
        }
    }

    private static func normals(_ height: [Float], _ size: Int, strength: Float) -> CGImage {
        image(size) { i in
            let (x, y) = (i % size, i / size)
            let dx = height[y * size + (x + 1) % size] - height[y * size + (x + size - 1) % size]
            let dy = height[(y + 1) % size * size + x] - height[(y + size - 1) % size * size + x]
            return simd_normalize(SIMD3(-dx * strength * 0.5, -dy * strength * 0.5, 1)) * 0.5 + 0.5
        }
    }

    private static func image(_ width: Int, _ height: Int? = nil, _ color: (Int) -> SIMD3<Float>) -> CGImage {
        let rows = height ?? width
        var bytes = [UInt8](repeating: 255, count: width * rows * 4)
        bytes.withUnsafeMutableBufferPointer { buffer in
            let target = buffer
            DispatchQueue.concurrentPerform(iterations: rows) { row in
                for i in row * width..<(row + 1) * width {
                    let c = simd_clamp(color(i), .zero, .one) * 255
                    (target[i * 4], target[i * 4 + 1], target[i * 4 + 2]) = (UInt8(c.x), UInt8(c.y), UInt8(c.z))
                }
            }
        }
        return CGImage(width: width, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
