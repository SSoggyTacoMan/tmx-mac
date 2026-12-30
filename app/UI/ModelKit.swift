import SceneKit
import simd

/// What the models of the wheel and of the pedals are made with: a studio with a camera, materials, and shapes from outlines.
class ModelKit {
    let scene = SCNScene()
    /// The point of the photo that is the middle of the model. Photos count downwards, models upwards.
    let origin: CGPoint
    private let boom = SCNNode(), lamp = SCNNode(), middle: SCNVector3, view: (turn: Double, height: Double)
    private(set) var camera = SCNNode()

    /// The camera looks at the middle from a distance, turned to the side and raised by these angles, in degrees.
    init(origin: CGPoint, middle: SCNVector3 = SCNVector3Zero, distance: Double, angle: Double, view: (turn: Double, height: Double) = (0, 0), size: Double, shadows: Double = 2048) {
        (self.origin, self.middle, self.view) = (origin, middle, view)
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = Self.studio
        scene.lightingEnvironment.intensity = 3.4

        let lens = SCNCamera()
        lens.fieldOfView = angle
        (lens.zNear, lens.zFar) = (distance * 0.5, distance * 1.4)
        camera.camera = lens
        camera.position = SCNVector3(0, 0, distance)
        boom.position = middle
        boom.addChildNode(camera)
        scene.rootNode.addChildNode(boom)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 900
        key.castsShadow = true
        key.shadowRadius = 9
        key.shadowSampleCount = 16
        key.shadowMapSize = CGSize(width: shadows, height: shadows)
        key.shadowColor = NSColor(white: 0, alpha: 0.6)
        key.orthographicScale = size
        (key.zNear, key.zFar) = (size * 0.15, size * 4.7)
        let node = SCNNode()
        node.light = key
        node.position = SCNVector3(-0.75 * size, 1.4 * size, 2.03 * size)
        node.look(at: SCNVector3Zero)
        lamp.position = middle
        lamp.addChildNode(node)
        scene.rootNode.addChildNode(lamp)
        aim(.zero)
    }

    /// Follows the pointer, from -1 to 1 both ways: the camera moves a little, and the light moves more, so that reflections travel.
    func look(_ pointer: CGPoint) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.45
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
        aim(pointer)
        SCNTransaction.commit()
    }

    private func aim(_ p: CGPoint) {
        let degree = Double.pi / 180
        boom.eulerAngles = SCNVector3((-view.height + p.y * 4) * degree, (view.turn - p.x * 6) * degree, 0)
        lamp.eulerAngles = SCNVector3(-p.y * 16 * degree, (view.turn * 0.4 + p.x * 34) * degree, 0)
        scene.lightingEnvironment.contentsTransform = SCNMatrix4MakeRotation(p.x * 24 * degree, 0, 1, 0)
    }

    // MARK: Fewer parts

    /// Joins everything that never moves on its own and looks the same. Each part is drawn separately, so a hundred small ones cost more than a few large ones.
    /// SceneKit's own flattenedClone() loses surfaces and whole parts of these models, so this is done by hand.
    /// `moving` are the nodes that move, and `glowing` the materials that change.
    func join(moving: [SCNNode], glowing: [SCNMaterial]) {
        let moving = Set(moving.map(ObjectIdentifier.init)), glowing = Set(glowing.map(ObjectIdentifier.init))
        SCNTransaction.flush() // before that, shapes made from an outline have no points yet

        func joinParts(of root: SCNNode) {
            var piles: [String: Pile] = [:], order: [String] = []
            func collect(_ node: SCNNode, _ place: simd_double4x4, shadow: Bool) {
                for child in node.childNodes where !moving.contains(ObjectIdentifier(child)) { collect(child, place * simd_double4x4(child.transform), shadow: shadow && child.castsShadow) }
                guard let shape = node.geometry, let mesh = Mesh(shape) else { return }
                for (n, triangles) in mesh.elements.enumerated() {
                    let material = shape.materials[n % shape.materials.count]
                    let look = glowing.contains(ObjectIdentifier(material)) ? "\(ObjectIdentifier(material))" : Self.look(of: material), key = "\(look) \(shadow)"
                    if piles[key] == nil {
                        piles[key] = Pile(material: material, shadow: shadow)
                        order.append(key)
                    }
                    piles[key]!.add(mesh, triangles, at: place)
                }
                node.geometry = nil
            }
            for child in root.childNodes where !moving.contains(ObjectIdentifier(child)) {
                collect(child, simd_double4x4(child.transform), shadow: child.castsShadow)
                // What moves may hang on something that does not.
                if !child.hasContent(besides: moving) { child.removeFromParentNode() }
            }
            for key in order { root.addChildNode(piles[key]!.node) }
        }
        // First those deepest down, so that nothing is joined twice.
        var roots = [scene.rootNode]
        scene.rootNode.enumerateHierarchy { node, _ in if moving.contains(ObjectIdentifier(node)) { roots.append(node) } }
        for root in roots.reversed() { joinParts(of: root) }
    }

    /// The points and triangles of a shape, or nil if it has something that would get lost.
    private struct Mesh {
        var points: [SIMD3<Double>], normals: [SIMD3<Double>], places: [CGPoint], elements: [[UInt32]] = []

        init?(_ shape: SCNGeometry) {
            func values(_ kind: SCNGeometrySource.Semantic) -> [SIMD3<Double>]? {
                guard let s = shape.sources(for: kind).first, s.usesFloatComponents, s.bytesPerComponent == 4 else { return nil }
                return s.data.withUnsafeBytes { bytes in
                    (0..<s.vectorCount).map { i in
                        func part(_ n: Int) -> Double { n < s.componentsPerVector ? Double(bytes.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + n * 4, as: Float.self)) : 0 }
                        return SIMD3(part(0), part(1), part(2))
                    }
                }
            }
            guard shape.sources(for: .tangent).isEmpty, let points = values(.vertex), let normals = values(.normal), !points.isEmpty, points.count == normals.count else { return nil }
            (self.points, self.normals) = (points, normals)
            places = values(.texcoord)?.map { CGPoint(x: $0.x, y: $0.y) } ?? [CGPoint](repeating: .zero, count: points.count)
            for e in shape.elements {
                guard e.primitiveType == .triangles, e.bytesPerIndex == 2 || e.bytesPerIndex == 4, places.count == points.count else { return nil }
                elements.append(e.data.withUnsafeBytes { bytes in
                    (0..<e.primitiveCount * 3).map { e.bytesPerIndex == 2 ? UInt32(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) : bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
                })
            }
        }
    }

    /// Everything that looks the same, on its way to becoming one shape.
    private struct Pile {
        let material: SCNMaterial, shadow: Bool
        private var points: [SCNVector3] = [], normals: [SCNVector3] = [], places: [CGPoint] = [], triangles: [UInt32] = []

        init(material: SCNMaterial, shadow: Bool) { (self.material, self.shadow) = (material, shadow) }

        mutating func add(_ mesh: Mesh, _ corners: [UInt32], at place: simd_double4x4) {
            let turn = simd_double3x3(place.columns.0.xyz, place.columns.1.xyz, place.columns.2.xyz), forNormals = turn.inverse.transpose
            let flips = turn.determinant < 0
            var new = [UInt32](repeating: .max, count: mesh.points.count)
            for corner in corners where new[Int(corner)] == .max {
                let i = Int(corner)
                new[i] = UInt32(points.count)
                points.append(SCNVector3(turn * mesh.points[i] + place.columns.3.xyz))
                normals.append(SCNVector3(simd_normalize(forNormals * mesh.normals[i])))
                places.append(mesh.places[i])
            }
            for t in stride(from: 0, to: corners.count, by: 3) {
                let three = [corners[t], corners[t + 1], corners[t + 2]].map { new[Int($0)] }
                triangles += flips ? [three[1], three[0], three[2]] : three
            }
        }

        var node: SCNNode {
            let shape = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: places)],
                                    elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
            shape.materials = [material]
            let node = SCNNode(geometry: shape)
            node.castsShadow = shadow
            return node
        }
    }

    private static func look(of m: SCNMaterial) -> String {
        let maps = [m.diffuse, m.roughness, m.metalness, m.normal, m.multiply, m.emission, m.clearCoat, m.transparent].map { map -> String in
            let t = map.contentsTransform
            let what: String
            switch map.contents {
            case let color as NSColor: what = "\(color)"
            case let number as NSNumber: what = "\(number)"
            case let other?: what = "\(ObjectIdentifier(other as AnyObject))"
            case nil: what = "-"
            }
            return "\(what) \(map.intensity) \(t.m11) \(t.m22) \(map.wrapS.rawValue)"
        }
        return ([m.lightingModel.rawValue, "\(m.isDoubleSided) \(m.writesToDepthBuffer)"] + maps).joined(separator: "|")
    }

    // MARK: Building blocks

    /// Something round, turned on a lathe: its outline from the outside in, as radius, height and how far each corner is rounded.
    func turned(_ outline: [(r: Double, z: Double, round: Double)], _ x: Double, _ y: Double, _ material: SCNMaterial) -> SCNNode {
        var points: [(place: SIMD2<Double>, normal: SIMD2<Double>)] = []
        func add(_ place: SIMD2<Double>, along: SIMD2<Double>) { points.append((place, simd_normalize(SIMD2(along.y, -along.x)))) }
        let corners = outline.map { SIMD2($0.r, $0.z) }
        for i in corners.indices {
            let here = corners[i]
            guard i > 0, i < corners.count - 1 else {
                add(here, along: i == 0 ? corners[1] - here : here - corners[i - 1])
                continue
            }
            let before = simd_normalize(here - corners[i - 1]), after = simd_normalize(corners[i + 1] - here)
            let from = here - before * outline[i].round, to = here + after * outline[i].round
            for step in 0...8 {
                let t = Double(step) / 8
                add(from * (1 - t) * (1 - t) + here * 2 * t * (1 - t) + to * t * t, along: before * (1 - t) + after * t)
            }
        }
        let around = 96, row = around + 1
        var places: [SCNVector3] = [], normals: [SCNVector3] = [], triangles: [UInt32] = []
        for (j, p) in points.enumerated() {
            for a in 0...around {
                let angle = Double(a) / Double(around) * 2 * .pi, (c, s) = (cos(angle), sin(angle))
                places.append(SCNVector3(p.place.x * c, p.place.x * s, p.place.y))
                normals.append(SCNVector3(p.normal.x * c, p.normal.x * s, p.normal.y))
                if j > 0, a > 0 {
                    let (low, high) = ((j - 1) * row + a, j * row + a)
                    triangles += [low - 1, low, high, low - 1, high, high - 1].map(UInt32.init)
                }
            }
        }
        let shape = SCNGeometry(sources: [SCNGeometrySource(vertices: places), SCNGeometrySource(normals: normals)],
                                elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
        shape.materials = [material]
        return place(shape, x, y, 0)
    }

    func material(_ gray: Double, roughness: Double, metalness: Double = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(srgbRed: sqrt(gray), green: sqrt(gray), blue: sqrt(gray), alpha: 1) // about what the light does
        (m.roughness.contents, m.metalness.contents) = (roughness, metalness)
        return m
    }

    /// Black plastic. It still reflects the studio, so what it reflects is dimmed to look as black as it is.
    func dark(_ light: Double, roughness: Double = 0.45) -> SCNMaterial {
        let m = material(0.006, roughness: roughness)
        m.multiply.contents = NSColor(white: light, alpha: 1)
        return m
    }

    func powder(_ gray: Double, roughness: Double, metalness: Double, bumps: Double, repeats: Double, light: Double = 1) -> SCNMaterial {
        let m = material(gray, roughness: roughness, metalness: metalness)
        m.multiply.contents = NSColor(white: light, alpha: 1)
        m.normal.contents = Self.speckle
        m.normal.intensity = bumps
        (m.normal.wrapS, m.normal.wrapT) = (.repeat, .repeat)
        m.normal.contentsTransform = SCNMatrix4MakeScale(repeats, repeats, 1)
        smooth(m.normal)
        return m
    }
    private static let studio = WheelTextures.studio()
    static let speckle = WheelTextures.speckle(strength: 0.9)

    func smooth(_ map: SCNMaterialProperty) { (map.mipFilter, map.minificationFilter, map.magnificationFilter, map.maxAnisotropy) = (.linear, .linear, .linear, 8) }

    func place(_ geometry: SCNGeometry, _ x: Double, _ y: Double, _ z: Double, lying: Bool = false) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(x - origin.x, origin.y - y, z)
        if lying { node.eulerAngles.x = .pi / 2 }
        if let ring = geometry as? SCNTorus { (ring.ringSegmentCount, ring.pipeSegmentCount) = (96, 24) }
        return node
    }

    func disc(_ x: Double, _ y: Double, _ radius: Double, from: Double, to: Double, chamfer: Double, _ material: SCNMaterial) -> SCNNode {
        let path = NSBezierPath(ovalIn: CGRect(x: x - origin.x - radius, y: origin.y - y - radius, width: radius * 2, height: radius * 2))
        return extruded(path, from: from, to: to, chamfer: chamfer, [material])
    }

    func extruded(_ path: NSBezierPath, from: Double, to: Double, chamfer: Double, _ materials: [SCNMaterial], round: Bool = false) -> SCNNode {
        path.flatness = 0.12
        let shape = SCNShape(path: path, extrusionDepth: to - from)
        shape.chamferRadius = chamfer
        shape.chamferMode = .front
        if round { // a quarter of a circle in place of a straight cut
            let edge = NSBezierPath()
            edge.move(to: CGPoint(x: 0, y: 1))
            edge.curve(to: CGPoint(x: 1, y: 0), controlPoint1: CGPoint(x: 0.55, y: 1), controlPoint2: CGPoint(x: 1, y: 0.55))
            edge.flatness = 0.02
            shape.chamferProfile = edge
        }
        shape.materials = materials
        let node = SCNNode(geometry: shape)
        node.position.z = (from + to) / 2
        return node
    }

    func mirrored(_ points: some Sequence<(Double, Double)>) -> [(Double, Double)] { points.map { (origin.x * 2 - $0.0, $0.1) } }

    /// A closed outline from points of the photo, each corner with a radius of its own.
    func rounded(_ points: [(Double, Double)], radii: [Double], reversed: Bool = false) -> NSBezierPath {
        let p = points.map { CGPoint(x: $0.0 - origin.x, y: origin.y - $0.1) }, path = NSBezierPath()
        let r = reversed ? radii.reversed() : radii
        path.move(to: CGPoint(x: (p[p.count - 1].x + p[0].x) / 2, y: (p[p.count - 1].y + p[0].y) / 2))
        for i in p.indices { path.appendArc(from: p[i], to: p[(i + 1) % p.count], radius: r[i % r.count]) }
        path.close()
        return path
    }

    /// A closed curve through points of the photo. The sides that start at the given points stay straight.
    func curved(_ points: [(Double, Double)], straight: Set<Int>) -> NSBezierPath {
        let p = points.map { CGPoint(x: $0.0 - origin.x, y: origin.y - $0.1) }, path = NSBezierPath(), n = p.count
        path.move(to: p[0])
        for i in 0..<n {
            let a = p[(i + n - 1) % n], b = p[i], c = p[(i + 1) % n], d = p[(i + 2) % n]
            if straight.contains(i) { path.line(to: c); continue }
            let before = straight.contains((i + n - 1) % n) ? b : a, after = straight.contains((i + 1) % n) ? c : d
            path.curve(to: c, controlPoint1: CGPoint(x: b.x + (c.x - before.x) / 6, y: b.y + (c.y - before.y) / 6),
                       controlPoint2: CGPoint(x: c.x - (after.x - b.x) / 6, y: c.y - (after.y - b.y) / 6))
        }
        path.close()
        return path
    }

    /// Points of the photo as a shape inside a picture whose upper left corner is at x, y.
    func polygon(_ points: [(Double, Double)], x: Double, y: Double, height: Double) -> NSBezierPath {
        let path = NSBezierPath()
        for (i, p) in points.enumerated() {
            let place = CGPoint(x: p.0 - x, y: height - (p.1 - y))
            if i == 0 { path.move(to: place) } else { path.line(to: place) }
        }
        path.close()
        return path
    }

    /// The same for a shape with several outlines and with holes, each a list of x, y, x, y and so on.
    func outlines(_ shapes: [[Double]], x: Double, y: Double, height: Double) -> NSBezierPath {
        let path = NSBezierPath()
        path.windingRule = .evenOdd
        for shape in shapes { path.append(polygon(stride(from: 0, to: shape.count, by: 2).map { (shape[$0], shape[$0 + 1]) }, x: x, y: y, height: height)) }
        return path
    }

    func picture(_ size: CGSize, _ draw: @escaping (CGRect) -> Void) -> NSImage {
        let scale = 4.0, bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        draw(CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    func sheet(_ image: NSImage, _ size: CGSize, _ x: Double, _ y: Double, z: Double) -> SCNNode {
        let plane = SCNPlane(width: size.width, height: size.height), print = SCNMaterial()
        print.lightingModel = .constant
        print.diffuse.contents = image
        smooth(print.diffuse)
        print.writesToDepthBuffer = false
        plane.materials = [print]
        let node = place(plane, x, y, z)
        node.castsShadow = false
        return node
    }

    func label(_ text: String, font name: String? = nil, size: Double, weight: NSFont.Weight = .regular, _ color: NSColor, _ x: Double, _ y: Double, z: Double,
                       width: Double? = nil) -> SCNNode {
        let font = name.flatMap { NSFont(name: $0, size: size) } ?? NSFont.systemFont(ofSize: size, weight: weight)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let area = string.size(), whole = CGSize(width: area.width + 12, height: area.height + 6)
        let node = sheet(picture(whole) { _ in string.draw(at: CGPoint(x: 6, y: 3)) }, whole, x, y, z: z)
        if let width { node.scale.x = width / area.width } // as wide as in the photo, whatever the font
        return node
    }

    func brushedMetal(_ light: Double) -> SCNMaterial {
        let metal = material(0.3, roughness: 0.36, metalness: 0.9)
        metal.diffuse.contents = Self.brushed.color
        metal.normal.contents = Self.brushed.normal
        metal.multiply.contents = NSColor(white: min(light * 1.25, 1), alpha: 1)
        for map in [metal.diffuse, metal.normal] {
            (map.wrapS, map.wrapT) = (.repeat, .repeat)
            map.contentsTransform = SCNMatrix4MakeScale(1.4, 1.4, 1)
            smooth(map)
        }
        return metal
    }
    static let brushed = WheelTextures.brushed()
}

private extension SIMD4<Double> {
    var xyz: SIMD3<Double> { SIMD3(x, y, z) }
}

private extension SCNNode {
    func hasContent(besides moving: Set<ObjectIdentifier>) -> Bool {
        geometry != nil || light != nil || camera != nil || childNodes.contains { moving.contains(ObjectIdentifier($0)) || $0.hasContent(besides: moving) }
    }
}
