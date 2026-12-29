import SceneKit
import SwiftUI

/// The TMX in three dimensions. The maker's own logos are left out.
final class WheelModel {
    let scene = SCNScene()
    private let turning = SCNNode(), base = SCNNode()
    private var controls: [Int: (node: SCNNode, rest: SCNVector3, travel: Double, glow: SCNMaterial, color: NSColor)] = [:]
    private var pressed = Set<Int>()

    /// Takes a moment, so it is made once and not on the main thread.
    static let shared = Task.detached(priority: .userInitiated) { WheelModel() }

    init(showsBase: Bool = true) {
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = WheelTextures.studio()
        scene.lightingEnvironment.intensity = 3.4
        makeCameraAndLight()
        makeLeather()
        makePlate()
        makePaddles()
        makePods()
        if showsBase { makeBase() }
        scene.rootNode.addChildNode(turning)
        scene.rootNode.addChildNode(base)
    }

    func show(degrees: Double, input: WheelInput?) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        turning.eulerAngles.z = -degrees * .pi / 180
        SCNTransaction.commit()
        let now = Set(controls.keys.filter { input?.isPressed($0) ?? false })
        guard now != pressed else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.07
        for id in now.symmetricDifference(pressed) {
            guard let c = controls[id] else { continue }
            let isDown = now.contains(id)
            c.node.position.z = c.rest.z - (isDown ? c.travel : 0)
            c.glow.emission.contents = isDown ? c.color : NSColor.black
        }
        SCNTransaction.commit()
        pressed = now
    }

    // MARK: Parts

    private func makeCameraAndLight() {
        let lens = SCNCamera(), camera = SCNNode()
        lens.fieldOfView = 21.5
        (lens.zNear, lens.zFar) = (1500, 3600)
        camera.camera = lens
        camera.position = SCNVector3(0, 0, 2760)
        camera.name = "camera"
        scene.rootNode.addChildNode(camera)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 900
        key.castsShadow = true
        key.shadowRadius = 9
        key.shadowSampleCount = 16
        key.shadowMapSize = CGSize(width: 2048, height: 2048)
        key.shadowColor = NSColor(white: 0, alpha: 0.6)
        key.orthographicScale = 640
        (key.zNear, key.zFar) = (100, 3000)
        let node = SCNNode()
        node.light = key
        node.position = SCNVector3(-480, 900, 1300)
        node.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(node)
    }

    private func makeLeather() {
        let mesh = WheelShape.mesh(), maps = WheelTextures.leather()
        // Seen from the front, the picture lies on the wheel like a slide on a screen.
        let places = mesh.positions.map { CGPoint(x: Double($0.x + 516) / 1032, y: Double(516 - $0.y) / 1032) }
        let tangents = mesh.normals.map { n -> SIMD4<Float> in
            let across = SIMD3<Float>(1, 0, 0) - n * n.x, length = simd_length(across)
            return SIMD4(length > 0.01 ? across / length : SIMD3(0, 0, -1), 1)
        }
        let tangentSource = SCNGeometrySource(data: tangents.withUnsafeBytes { Data($0) }, semantic: .tangent, vectorCount: tangents.count, usesFloatComponents: true,
                                              componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: mesh.positions.map { SCNVector3($0) }), SCNGeometrySource(normals: mesh.normals.map { SCNVector3($0) }),
                                             SCNGeometrySource(textureCoordinates: places), tangentSource],
                                   elements: [SCNGeometryElement(indices: mesh.triangles, primitiveType: .triangles)])
        let leather = material(0, roughness: 0.5)
        leather.diffuse.contents = maps.color
        leather.roughness.contents = maps.roughness
        leather.normal.contents = maps.normal
        for map in [leather.diffuse, leather.roughness, leather.normal] { smooth(map) }
        geometry.materials = [leather]
        turning.addChildNode(SCNNode(geometry: geometry))
    }

    private func makePlate() {
        let coat = powder(0.062, roughness: 0.44, metalness: 0.25, bumps: 0.6, repeats: 5)
        let half: [(Double, Double)] = [(214, 440), (346, 420), (398, 366), (500, 346)]
        let lower: [(Double, Double)] = [(414, 738), (428, 676), (404, 594), (346, 561), (214, 557)]
        let outline = rounded(half + mirrored(half.dropLast()).reversed() + mirrored(lower).reversed() + lower,
                              radii: [6, 34, 44, 230, 44, 34, 6, 6, 34, 46, 30, 6, 6, 30, 46, 34, 6])
        turning.addChildNode(extruded(outline, from: -4, to: 13, chamfer: 3.5, [coat]))

        // The badge in the middle, and the six bolts around it.
        let gloss = material(0.012, roughness: 0.08)
        gloss.clearCoat.contents = 1.0
        turning.addChildNode(disc(500, 498, 70, from: 10, to: 22, chamfer: 4, material(0.02, roughness: 0.3)))
        turning.addChildNode(disc(500, 498, 65, from: 10, to: 24, chamfer: 2, gloss))
        let ring = SCNTorus(ringRadius: 61, pipeRadius: 1.5)
        ring.materials = [material(0.92, roughness: 0.2, metalness: 1)]
        turning.addChildNode(place(ring, 500, 498, 24, lying: true))
        turning.addChildNode(label("TMX", size: 40, weight: .black, italic: true, NSColor(white: 0.96, alpha: 1), 500, 498, z: 24.6))
        for (x, y) in [(500.0, 400.0), (416, 449), (584, 449), (416, 547), (584, 547), (500, 596)] {
            turning.addChildNode(disc(x, y, 14, from: 12, to: 14.2, chamfer: 1, material(0.055, roughness: 0.4, metalness: 0.4)))
            turning.addChildNode(disc(x, y, 5.5, from: 13, to: 14.8, chamfer: 0.2, material(0.004, roughness: 0.9)))
        }

        // The strip of polished metal above the lower spoke.
        // Flat metal mirrors one point of the studio only, so its shine is painted on.
        let metal = material(0, roughness: 0.3, metalness: 0.2)
        metal.diffuse.contents = picture(CGSize(width: 188, height: 55)) { area in
            NSGradient(colors: [0.50, 0.80, 0.95, 0.84, 0.97, 0.78, 0.52].map { NSColor(white: $0, alpha: 1) })!.draw(in: area, angle: -8)
        }
        turning.addChildNode(extruded(rounded([(406, 731), (594, 731), (587, 786), (413, 786)], radii: [4]), from: 0, to: 27, chamfer: 3, [metal]))
        let edge = extruded(rounded([(416, 716), (584, 716), (590, 733), (410, 733)], radii: [3]), from: 0, to: 22, chamfer: 3, [material(0.05, roughness: 0.35)])
        turning.addChildNode(edge)

        for (x, lines) in [(463.0, false), (533, true)] {
            turning.addChildNode(disc(x, 679, 17, from: 10, to: 17, chamfer: 3, material(0.02, roughness: 0.25)))
            let mark = picture(CGSize(width: 34, height: 34)) { _ in
                NSColor.white.setStroke()
                let path = NSBezierPath()
                path.lineWidth = 2.2
                if lines { for y in [12.0, 17, 22] { path.move(to: CGPoint(x: 10, y: y)); path.line(to: CGPoint(x: 24, y: y)) } } else {
                    path.appendRect(CGRect(x: 9, y: 16, width: 9, height: 7))
                    path.appendRect(CGRect(x: 16, y: 11, width: 9, height: 7))
                }
                path.stroke()
            }
            turning.addChildNode(sheet(mark, CGSize(width: 34, height: 34), x, 679, z: 17.4))
        }

        // The d-pad: four glossy quarters in a round dish.
        turning.addChildNode(disc(356, 492, 41, from: 11, to: 14, chamfer: 1, material(0.012, roughness: 0.3)))
        for (i, id) in [13, 14, 15, 16].enumerated() {
            let shine = material(0.045, roughness: 0.16)
            let arm = extruded(rounded([(-11, -5), (-13, -38), (13, -38), (11, -5)].map { ($0.0 + 500, $0.1 + 498) }, radii: [4]), from: 0, to: 9, chamfer: 3, [shine])
            arm.eulerAngles.z = -Double(i) * .pi / 2
            arm.position = SCNVector3(356 - 500, 498 - 492, 13)
            add(arm, id, travel: 1.5, shine, NSColor(white: 0.75, alpha: 1))
        }
        turning.addChildNode(disc(356, 492, 8, from: 12, to: 19, chamfer: 3, material(0.045, roughness: 0.2)))
    }

    private func makePaddles() {
        let brushed = WheelTextures.brushed()
        let upper: [(Double, Double)] = [(222, 223), (246, 223), (261, 240), (256, 275), (240, 322), (226, 372), (217, 446), (128, 446), (130, 396), (150, 332), (178, 275), (203, 236)]
        let lower: [(Double, Double)] = [(131, 556), (212, 556), (219, 606), (231, 644), (222, 668), (200, 680), (175, 677), (157, 652), (141, 608)]
        for right in [false, true] {
            let metal = material(0.3, roughness: 0.34, metalness: 0.95)
            metal.diffuse.contents = brushed.color
            metal.normal.contents = brushed.normal
            for map in [metal.diffuse, metal.normal] {
                (map.wrapS, map.wrapT) = (.repeat, .repeat)
                map.contentsTransform = SCNMatrix4MakeScale(1.4, 1.4, 1)
                smooth(map)
            }
            let pair = SCNNode()
            pair.addChildNode(extruded(curved(right ? mirrored(upper) : upper, straight: 6), from: -58, to: -49, chamfer: 2, [metal]))
            pair.addChildNode(extruded(curved(right ? mirrored(lower) : lower, straight: 0), from: -58, to: -49, chamfer: 2, [metal]))
            add(pair, right ? 1 : 0, metal, NSColor(srgbRed: 0.10, green: 0.34, blue: 0.72, alpha: 1))
        }
    }

    private func makePods() {
        let shell = powder(0.014, roughness: 0.40, metalness: 0, bumps: 0.35, repeats: 2)
        let upper: [(Double, Double)] = [(219, 372), (252, 347), (352, 338), (392, 366), (392, 440), (232, 446)]
        let lower: [(Double, Double)] = [(236, 552), (404, 552), (408, 628), (376, 639), (262, 642), (238, 616)]
        for right in [false, true] {
            for (points, radii) in [(upper, [26.0, 34, 34, 26, 6, 12]), (lower, [6.0, 6, 22, 22, 26, 26])] {
                turning.addChildNode(extruded(rounded(right ? mirrored(points).reversed() : points, radii: radii, reversed: right), from: -34, to: 2, chamfer: 6, [shell]))
            }
        }
        let white = NSColor(white: 0.93, alpha: 1)
        let colors: [(id: Int, name: String, x: Double, y: Double, color: NSColor)] = [
            (9, "Y", 260, 391, NSColor(srgbRed: 1.0, green: 0.76, blue: 0.05, alpha: 1)), (2, "X", 335, 386, NSColor(srgbRed: 0.20, green: 0.62, blue: 0.95, alpha: 1)),
            (4, "A", 670, 387, NSColor(srgbRed: 0.04, green: 0.62, blue: 0.29, alpha: 1)), (8, "B", 741, 393, NSColor(srgbRed: 0.86, green: 0.05, blue: 0.08, alpha: 1)),
        ]
        for b in colors {
            collar(b.x, b.y)
            let plastic = material(0, roughness: 0.27)
            plastic.diffuse.contents = b.color
            plastic.clearCoat.contents = 0.6
            add(cap(b.x, b.y, 18.5, plastic), b.id, plastic, b.color)
            turning.addChildNode(label(b.name, size: 19, weight: .bold, white, b.x, b.y - 34, z: 2.6))
        }
        for (x, y) in [(278.0, 604.0), (357, 605), (642, 607), (719, 607)] {
            collar(x, y)
            turning.addChildNode(cap(x, y, 18.5, material(0.022, roughness: 0.24)))
        }
        turning.addChildNode(label("LB", size: 18, weight: .bold, white, 322, 627, z: 2.6))
        turning.addChildNode(label("RB", size: 18, weight: .bold, white, 676, 629, z: 2.6))
    }

    /// The part that stands on the table and does not turn.
    private func makeBase() {
        let shell = powder(0.005, roughness: 0.5, metalness: 0, bumps: 0.55, repeats: 5)
        let body: [(Double, Double)] = [(272, 290), (728, 290), (884, 352), (897, 770), (868, 800), (132, 800), (103, 770), (116, 352)]
        base.addChildNode(extruded(rounded(body, radii: [40, 40, 50, 24, 24, 24, 24, 50]), from: -260, to: -140, chamfer: 14, [shell]))
        base.addChildNode(extruded(rounded([(338, 640), (662, 640), (632, 822), (368, 822)], radii: [10]), from: -240, to: -122, chamfer: 8,
                                   [powder(0.008, roughness: 0.45, metalness: 0, bumps: 0.5, repeats: 3)]))
        let ring = powder(0.045, roughness: 0.42, metalness: 0.15, bumps: 0.6, repeats: 6)
        base.addChildNode(disc(500, 455, 226, from: -200, to: -112, chamfer: 12, ring))
        base.addChildNode(disc(500, 455, 191, from: -130, to: -106, chamfer: 3, material(0.010, roughness: 0.4)))
        base.addChildNode(disc(500, 455, 184, from: -130, to: -98, chamfer: 6, ring))
        base.addChildNode(disc(500, 455, 146, from: -110, to: -76, chamfer: 8, material(0.010, roughness: 0.5)))

        let silver = NSColor(white: 0.80, alpha: 1)
        base.addChildNode(label("TMX", size: 50, weight: .black, italic: true, silver, 236, 728, z: -138, stretch: 1.3))
        base.addChildNode(label("FORCE FEEDBACK", size: 13.5, weight: .medium, NSColor(white: 0.62, alpha: 1), 240, 758, z: -138, spacing: 1.0))
        base.addChildNode(disc(783, 712, 25, from: -146, to: -134, chamfer: 4, material(0.62, roughness: 0.25, metalness: 0.7)))
        let lamp = material(0.02, roughness: 0.3)
        (lamp.diffuse.contents, lamp.emission.contents) = (NSColor.red, NSColor(srgbRed: 0.9, green: 0.05, blue: 0.05, alpha: 1))
        base.addChildNode(disc(856, 662, 5, from: -144, to: -135, chamfer: 2, lamp))
    }

    // MARK: Building blocks

    private func add(_ node: SCNNode, _ id: Int, travel: Double = 5, _ glow: SCNMaterial, _ color: NSColor) {
        controls[id] = (node, node.position, travel, glow, color)
        turning.addChildNode(node)
    }

    private func collar(_ x: Double, _ y: Double) {
        let shape = SCNTorus(ringRadius: 23, pipeRadius: 4.5)
        shape.materials = [material(0.018, roughness: 0.22)]
        turning.addChildNode(place(shape, x, y, 3, lying: true))
        turning.addChildNode(disc(x, y, 23, from: 0, to: 3.5, chamfer: 0, material(0.006, roughness: 0.6)))
    }

    /// A button with a slightly domed top.
    private func cap(_ x: Double, _ y: Double, _ radius: Double, _ material: SCNMaterial) -> SCNNode {
        let node = SCNNode()
        node.addChildNode(disc(500, 498, radius, from: 0, to: 14, chamfer: 3.5, material))
        let dome = SCNSphere(radius: radius * 0.93)
        dome.segmentCount = 64
        dome.materials = [material]
        let top = SCNNode(geometry: dome)
        (top.scale, top.position) = (SCNVector3(1, 1, 0.2), SCNVector3(0, 0, 12.6))
        node.addChildNode(top)
        node.position = SCNVector3(x - 500, 498 - y, 0)
        return node
    }

    private func material(_ gray: Double, roughness: Double, metalness: Double = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(srgbRed: sqrt(gray), green: sqrt(gray), blue: sqrt(gray), alpha: 1) // about what the light does
        (m.roughness.contents, m.metalness.contents) = (roughness, metalness)
        return m
    }

    private func powder(_ gray: Double, roughness: Double, metalness: Double, bumps: Double, repeats: Double) -> SCNMaterial {
        let m = material(gray, roughness: roughness, metalness: metalness)
        m.normal.contents = Self.speckle
        m.normal.intensity = bumps
        (m.normal.wrapS, m.normal.wrapT) = (.repeat, .repeat)
        m.normal.contentsTransform = SCNMatrix4MakeScale(repeats, repeats, 1)
        smooth(m.normal)
        return m
    }
    private static let speckle = WheelTextures.speckle(strength: 0.9)

    private func smooth(_ map: SCNMaterialProperty) { (map.mipFilter, map.minificationFilter, map.magnificationFilter, map.maxAnisotropy) = (.linear, .linear, .linear, 8) }

    private func place(_ geometry: SCNGeometry, _ x: Double, _ y: Double, _ z: Double, lying: Bool = false) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(x - 500, 498 - y, z)
        if lying { node.eulerAngles.x = .pi / 2 }
        if let ring = geometry as? SCNTorus { (ring.ringSegmentCount, ring.pipeSegmentCount) = (96, 24) }
        return node
    }

    private func disc(_ x: Double, _ y: Double, _ radius: Double, from: Double, to: Double, chamfer: Double, _ material: SCNMaterial) -> SCNNode {
        let path = NSBezierPath(ovalIn: CGRect(x: x - 500 - radius, y: 498 - y - radius, width: radius * 2, height: radius * 2))
        return extruded(path, from: from, to: to, chamfer: chamfer, [material])
    }

    private func extruded(_ path: NSBezierPath, from: Double, to: Double, chamfer: Double, _ materials: [SCNMaterial]) -> SCNNode {
        path.flatness = 0.12
        let shape = SCNShape(path: path, extrusionDepth: to - from)
        shape.chamferRadius = chamfer
        shape.chamferMode = .front
        shape.materials = materials
        let node = SCNNode(geometry: shape)
        node.position.z = (from + to) / 2
        return node
    }

    private func mirrored(_ points: some Sequence<(Double, Double)>) -> [(Double, Double)] { points.map { (1000 - $0.0, $0.1) } }

    /// A closed outline from points of the photo, each corner with a radius of its own.
    private func rounded(_ points: [(Double, Double)], radii: [Double], reversed: Bool = false) -> NSBezierPath {
        let p = points.map { CGPoint(x: $0.0 - 500, y: 498 - $0.1) }, path = NSBezierPath()
        let r = reversed ? radii.reversed() : radii
        path.move(to: CGPoint(x: (p[p.count - 1].x + p[0].x) / 2, y: (p[p.count - 1].y + p[0].y) / 2))
        for i in p.indices { path.appendArc(from: p[i], to: p[(i + 1) % p.count], radius: r[i % r.count]) }
        path.close()
        return path
    }

    /// A closed curve through points of the photo. One side, hidden behind something else, stays straight.
    private func curved(_ points: [(Double, Double)], straight: Int) -> NSBezierPath {
        let p = points.map { CGPoint(x: $0.0 - 500, y: 498 - $0.1) }, path = NSBezierPath(), n = p.count
        path.move(to: p[0])
        for i in 0..<n {
            let a = p[(i + n - 1) % n], b = p[i], c = p[(i + 1) % n], d = p[(i + 2) % n]
            if i == straight { path.line(to: c); continue }
            let before = (i + n - 1) % n == straight ? b : a, after = (i + 1) % n == straight ? c : d
            path.curve(to: c, controlPoint1: CGPoint(x: b.x + (c.x - before.x) / 6, y: b.y + (c.y - before.y) / 6),
                       controlPoint2: CGPoint(x: c.x - (after.x - b.x) / 6, y: c.y - (after.y - b.y) / 6))
        }
        path.close()
        return path
    }

    private func picture(_ size: CGSize, _ draw: @escaping (CGRect) -> Void) -> NSImage {
        let scale = 6.0, bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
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

    private func sheet(_ image: NSImage, _ size: CGSize, _ x: Double, _ y: Double, z: Double) -> SCNNode {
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

    private func label(_ text: String, size: Double, weight: NSFont.Weight, italic: Bool = false, _ color: NSColor, _ x: Double, _ y: Double, z: Double,
                       stretch: Double = 1, spacing: Double = 0) -> SCNNode {
        var font = NSFont.systemFont(ofSize: size, weight: weight)
        if italic { font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits([.italic, .bold]), size: size) ?? font }
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .kern: spacing])
        let area = string.size(), whole = CGSize(width: area.width + 12, height: area.height + 6)
        let node = sheet(picture(whole) { _ in string.draw(at: CGPoint(x: 6, y: 3)) }, whole, x, y, z: z)
        node.scale.x = stretch
        return node
    }
}

/// Shows the model. Draws only when something changed, so a wheel at rest costs nothing.
struct WheelView: NSViewRepresentable {
    var degrees: Double
    var input: WheelInput?

    final class Coordinator {
        var model: WheelModel?
        var latest: (Double, WheelInput?) = (0, nil)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel("Steering wheel")
        let coordinator = context.coordinator
        Task { @MainActor in
            let model = await WheelModel.shared.value
            coordinator.model = model
            model.show(degrees: coordinator.latest.0, input: coordinator.latest.1)
            view.scene = model.scene
            view.pointOfView = model.scene.rootNode.childNode(withName: "camera", recursively: false)
        }
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        context.coordinator.latest = (degrees, input)
        context.coordinator.model?.show(degrees: degrees, input: input)
        view.alphaValue = input == nil ? 0.45 : 1
        view.setAccessibilityValue("\(Int(degrees)) degrees")
    }
}
