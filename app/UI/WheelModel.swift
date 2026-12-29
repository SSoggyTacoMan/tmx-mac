import SceneKit
import simd
import SwiftUI

/// The TMX in three dimensions, traced from a photo in which the rim is 1000 wide and its axis is at 500, 498.
final class WheelModel {
    let scene = SCNScene()
    private let turning = SCNNode(), base = SCNNode()
    private var controls: [Int: (node: SCNNode, rest: SCNVector3, travel: Double, glow: SCNMaterial, color: NSColor)] = [:]
    private var places: [ButtonPlace: (node: SCNNode, rest: SCNVector3, glow: SCNMaterial)] = [:]
    private var pressed = Set<Int>(), lit = Set<ButtonPlace>()

    /// Takes a moment, so it is made once and not on the main thread.
    static let shared = Task.detached(priority: .userInitiated) { WheelModel() }

    /// The maker's marks belong on a picture of the wheel, but not on the icon of an app that is not theirs.
    init(showsBase: Bool = true, showsMarks: Bool = true) {
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = WheelTextures.studio()
        scene.lightingEnvironment.intensity = 3.4
        makeCameraAndLight()
        makeLeather()
        makePlate(showsMarks)
        makePaddles()
        makePods()
        if showsBase { makeBase() }
        scene.rootNode.addChildNode(turning)
        scene.rootNode.addChildNode(base)
    }

    /// Lights what is pressed, and the one button that is asked for.
    func show(degrees: Double, input: WheelInput?, calibration: Calibration = Calibration(), asked: ButtonPlace? = nil) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        turning.eulerAngles.z = -degrees * .pi / 180
        SCNTransaction.commit()
        let now = Set(controls.keys.filter { input?.isPressed($0) ?? false })
        let down = Set(places.keys.filter { place in calibration.control(at: place).map { input?.isPressed($0) ?? false } ?? false })
        let litNow = down.union(asked.map { [$0] } ?? [])
        guard now != pressed || litNow != lit else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.07
        for id in now.symmetricDifference(pressed) {
            guard let c = controls[id] else { continue }
            let isDown = now.contains(id)
            c.node.position.z = c.rest.z - (isDown ? c.travel : 0)
            c.glow.emission.contents = isDown ? c.color : NSColor.black
        }
        for (place, button) in places {
            button.node.position.z = button.rest.z - (down.contains(place) ? 5 : 0)
            button.glow.emission.contents = litNow.contains(place) ? NSColor(srgbRed: 0.10, green: 0.45, blue: 1, alpha: 1) : NSColor.black
        }
        SCNTransaction.commit()
        (pressed, lit) = (now, litNow)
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

    private func makePlate(_ showsMarks: Bool) {
        let coat = powder(0.045, roughness: 0.46, metalness: 0.2, bumps: 0.6, repeats: 6)
        let top: [(Double, Double)] = [(221, 448), (306, 413), (315, 416.5), (332.5, 420.5), (350, 417.5), (364, 404), (371, 388), (405, 373), (440, 359)]
        let neck: [(Double, Double)] = [(422, 716), (421, 668), (415, 627), (404, 598), (383, 574), (345, 557), (221, 555)]
        let outline = curved(top + [(500, 350)] + mirrored(top).reversed() + mirrored(neck).reversed() + neck, straight: [0, 6, 11, 17, 18, 19, 25, 31, 32])
        turning.addChildNode(extruded(outline, from: -4, to: 13, chamfer: 2.5, [coat]))

        // The ridges that hold the leather of the grips.
        let ridge = powder(0.03, roughness: 0.42, metalness: 0, bumps: 0.9, repeats: 6)
        for right in [false, true] {
            for (from, to, high) in [(188.0, 203.0, 31.0), (202, 221, 27)] {
                let bar = [(from, 441), (to, 441), (to, 560), (from, 560)] as [(Double, Double)]
                turning.addChildNode(extruded(rounded(right ? mirrored(bar).reversed() : bar, radii: [6]), from: -28, to: high, chamfer: 5, [ridge]))
            }
        }

        makeBadge(showsMarks)
        for (x, y) in [(500.0, 400.0), (416, 449), (584, 449), (416, 547), (584, 547), (500, 596)] {
            turning.addChildNode(disc(x, y, 15, from: 12, to: 14, chamfer: 1, dark(0.35)))
            turning.addChildNode(disc(x, y, 7, from: 13, to: 14.6, chamfer: 0.5, dark(0.6)))
            turning.addChildNode(disc(x, y, 3.2, from: 14, to: 15, chamfer: 0, dark(0)))
        }

        // The neck: two steps of plastic, then the strip of metal with the maker's name.
        let plastic = powder(0.02, roughness: 0.32, metalness: 0, bumps: 0.4, repeats: 5)
        turning.addChildNode(extruded(rounded([(418, 711), (582, 711), (583, 736), (417, 736)], radii: [3]), from: 0, to: 22, chamfer: 3, [plastic]))
        turning.addChildNode(extruded(rounded([(412, 731), (588, 731), (591, 756), (409, 756)], radii: [4]), from: 0, to: 29, chamfer: 4, [plastic]))
        // Flat metal mirrors one point of the studio only, so its shine is painted on.
        let metal = material(0, roughness: 0.32, metalness: 0.1), area = CGSize(width: 184, height: 32)
        metal.diffuse.contents = picture(area) { whole in
            NSGradient(colors: [0.55, 0.92, 1.0, 0.86, 1.0, 0.94, 0.58].map { NSColor(white: $0, alpha: 1) })!.draw(in: whole, angle: 0)
        }
        turning.addChildNode(extruded(rounded([(408, 752), (592, 752), (592, 784), (408, 784)], radii: [5]), from: 0, to: 32, chamfer: 2.5, [metal]))
        if showsMarks { turning.addChildNode(label("THRUSTMASTER", font: "Superclarendon-BlackItalic", size: 16, NSColor(white: 0.04, alpha: 1), 500, 768, z: 32.6, width: 143)) }

        for (x, lines) in [(464.0, false), (534, true)] {
            let glow = dark(0.5, roughness: 0.2), button = SCNNode()
            button.addChildNode(disc(x, 678, 16.5, from: 10, to: 17, chamfer: 3, glow))
            places[lines ? .menu : .view] = (button, button.position, glow)
            turning.addChildNode(button)
            let mark = picture(CGSize(width: 34, height: 34)) { _ in
                NSColor.white.setStroke()
                let path = NSBezierPath()
                path.lineWidth = 2.6
                if lines { for y in [12.0, 17, 22] { path.move(to: CGPoint(x: 9.5, y: y)); path.line(to: CGPoint(x: 24.5, y: y)) } } else {
                    path.appendRect(CGRect(x: 9, y: 16, width: 9, height: 7))
                    path.appendRect(CGRect(x: 16, y: 11, width: 9, height: 7))
                }
                path.stroke()
            }
            button.addChildNode(sheet(mark, CGSize(width: 34, height: 34), x, 678, z: 17.4))
        }
        makePad()
    }

    private func makeBadge(_ showsMarks: Bool) {
        turning.addChildNode(disc(500, 498, 70, from: 10, to: 23, chamfer: 5, dark(0.5, roughness: 0.12)))
        turning.addChildNode(disc(500, 498, 62, from: 20, to: 24.5, chamfer: 2, dark(0.35, roughness: 0.2)))
        let area = CGSize(width: 140, height: 140)
        let face = picture(area) { [self] _ in
            // Light on the edge of the dome, above and below.
            let center = CGPoint(x: 70, y: 70)
            for (radius, from, to, width, light) in [(57.0, 52.0, 128.0, 3.0, 0.95), (60, 197, 343, 2.2, 0.9)] {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: from, endAngle: to)
                (arc.lineWidth, arc.lineCapStyle) = (width, .round)
                NSColor(white: light, alpha: 1).setStroke()
                arc.stroke()
            }
            guard showsMarks else { return }
            NSColor.white.setFill()
            for shape in [Self.emblemT, Self.emblemM] { polygon(shape, x: 430, y: 428, height: 140).fill() }
        }
        turning.addChildNode(sheet(face, area, 500, 498, z: 25))
    }

    private static let emblemT: [(Double, Double)] = [(461.9, 476.1), (540.1, 476.1), (532.6, 489.6), (503.1, 489.6), (486, 518.6), (479.3, 506.9), (489, 489.6), (471.4, 489.6), (467.9, 486.7)]
    private static let emblemM: [(Double, Double)] = [(503.3, 491), (504.3, 491.6), (504.3, 499.6), (519.3, 491.6), (531.6, 491.6), (500.7, 543.9), (494.6, 532.4), (495, 530.3), (505.9, 512.4),
                                                      (493.3, 520.7), (492.1, 519.6), (492.4, 509.3)]
    private static let tmx: [(Double, Double)] = [(161.1, 718.6), (220.7, 718.6), (232.4, 729.7), (244, 718.6), (266, 718.6), (277.6, 731.1), (288.9, 718.6), (304, 718.6), (287.1, 737.4), (297.1, 747.7),
                                                  (282.6, 747.7), (277.6, 742.6), (272.6, 747.7), (257.9, 747.7), (268, 737.4), (257.4, 725.4), (257.4, 737.7), (246.4, 747.7), (246, 729.7), (232.4, 742.9),
                                                  (218.9, 729.7), (218.6, 747.7), (207.1, 737.7), (207.1, 728.1), (196.9, 728.1), (196.9, 747.7), (185.1, 747.7), (185.1, 728.1), (170, 728.1)]

    /// The d-pad: a dark cross between four brushed quarters.
    private func makePad() {
        let (x, y) = (355.0, 492.0)
        turning.addChildNode(disc(x, y, 40, from: 11, to: 13.6, chamfer: 0.5, dark(0)))
        let quarter = NSBezierPath()
        quarter.move(to: CGPoint(x: 12, y: 8))
        quarter.line(to: CGPoint(x: 36, y: 8))
        quarter.appendArc(withCenter: .zero, radius: 37, startAngle: 12.5, endAngle: 77.5)
        quarter.line(to: CGPoint(x: 8, y: 12))
        quarter.curve(to: CGPoint(x: 12, y: 8), controlPoint1: CGPoint(x: 8, y: 9.5), controlPoint2: CGPoint(x: 9.5, y: 8))
        quarter.close()
        let metal = brushedMetal(0.75)
        for i in 0..<4 {
            let node = extruded(quarter, from: 12, to: 19, chamfer: 1.6, [metal])
            node.eulerAngles.z = Double(i) * .pi / 2
            node.position = SCNVector3(x - 500, 498 - y, node.position.z)
            turning.addChildNode(node)
        }
        for (i, id) in [13, 14, 15, 16].enumerated() {
            let shine = dark(0.45, roughness: 0.25)
            let arm = extruded(rounded([(-6.6, -5), (-6.6, -37), (6.6, -37), (6.6, -5)].map { ($0.0 + 500, $0.1 + 498) }, radii: [1.5]), from: 0, to: 4, chamfer: 0.8, [shine])
            arm.eulerAngles.z = -Double(i) * .pi / 2
            arm.position = SCNVector3(x - 500, 498 - y, 13)
            add(arm, id, travel: 0, shine, NSColor(white: 0.9, alpha: 1))
        }
        turning.addChildNode(disc(x, y, 7, from: 12, to: 15.2, chamfer: 0.5, dark(0.45, roughness: 0.25)))
    }

    private func brushedMetal(_ light: Double) -> SCNMaterial {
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
    private static let brushed = WheelTextures.brushed()

    private func makePaddles() {
        let upper: [(Double, Double)] = [(226, 221), (247, 221), (260, 238), (251, 275), (232, 315), (217, 360), (209, 446), (126, 446), (131, 396), (150, 332), (184, 275), (208, 234)]
        let lower: [(Double, Double)] = [(131, 556), (212, 556), (219, 606), (231, 644), (222, 668), (200, 680), (175, 677), (157, 652), (141, 608)]
        for right in [false, true] {
            let metal = brushedMetal(0.9), pair = SCNNode()
            pair.addChildNode(extruded(curved(right ? mirrored(upper) : upper, straight: [6]), from: -58, to: -49, chamfer: 2, [metal]))
            pair.addChildNode(extruded(curved(right ? mirrored(lower) : lower, straight: [0]), from: -58, to: -49, chamfer: 2, [metal]))
            add(pair, right ? 1 : 0, metal, NSColor(srgbRed: 0.10, green: 0.34, blue: 0.72, alpha: 1))
        }
    }

    private func makePods() {
        let shell = brushedMetal(0.8)
        let upper: [(Double, Double)] = [(236, 440), (224, 414), (219.5, 390), (224, 370), (236, 356), (252, 348), (268, 347), (287, 352), (301, 351), (315, 345), (330, 341), (346, 343), (361, 351), (373, 364),
                                         (388, 377), (388, 440)]
        let lower: [(Double, Double)] = [(244, 552), (238.5, 598), (241, 617), (250, 631), (265, 641), (281, 644.5), (297, 641), (311, 636), (326, 637.5), (343, 642.5), (365, 643.5), (388, 636), (414, 624), (414, 552)]
        for right in [false, true] {
            for points in [upper, lower] {
                turning.addChildNode(extruded(curved(right ? mirrored(points) : points, straight: [points.count - 2, points.count - 1]), from: -34, to: 3, chamfer: 3.5, [shell]))
            }
        }
        let white = NSColor(white: 0.93, alpha: 1)
        let colors: [(id: Int, name: String, x: Double, y: Double, color: NSColor)] = [
            (9, "Y", 260, 391, NSColor(srgbRed: 0.90, green: 0.74, blue: 0.22, alpha: 1)), (2, "X", 335, 386, NSColor(srgbRed: 0.42, green: 0.68, blue: 0.86, alpha: 1)),
            (4, "A", 670, 387, NSColor(srgbRed: 0.22, green: 0.68, blue: 0.42, alpha: 1)), (8, "B", 741, 393, NSColor(srgbRed: 0.76, green: 0.13, blue: 0.14, alpha: 1)),
        ]
        for b in colors {
            seat(b.x, b.y)
            let plastic = material(0, roughness: 0.27)
            plastic.diffuse.contents = b.color
            plastic.clearCoat.contents = 0.35
            add(cap(b.x, b.y, plastic), b.id, plastic, b.color)
            turning.addChildNode(label(b.name, size: 16, weight: .bold, white, b.x, b.y - 33, z: 3.6))
        }
        for (place, x, y) in [(ButtonPlace.leftOuter, 278.0, 604.0), (.leftInner, 357, 605), (.rightInner, 642, 607), (.rightOuter, 719, 607)] {
            seat(x, y)
            let sides = material(0.085, roughness: 0.2, metalness: 0.75), node = cap(x, y, sides, top: dark(0.95, roughness: 0.42))
            places[place] = (node, node.position, sides)
            turning.addChildNode(node)
        }
        turning.addChildNode(label("LB", size: 16, weight: .bold, white, 323, 627, z: 3.6))
        turning.addChildNode(label("RB", size: 16, weight: .bold, white, 676, 629, z: 3.6))
    }

    /// The part that stands on the table and does not turn. It is further away, so it has to be larger to look as in the photo.
    private func makeBase() {
        func behind(_ points: [(Double, Double)], _ z: Double) -> [(Double, Double)] {
            let grow = (2760 - z) / 2760
            return points.map { (500 + ($0.0 - 500) * grow, 498 + ($0.1 - 498) * grow) }
        }
        func round(_ radius: Double, from: Double, to: Double, _ chamfer: Double, _ m: SCNMaterial) {
            let grow = (2760 - to) / 2760
            base.addChildNode(disc(500, 498 + (471 - 498) * grow, radius * grow, from: from, to: to, chamfer: chamfer, m))
        }
        let shell = powder(0.004, roughness: 0.55, metalness: 0, bumps: 0.5, repeats: 7, light: 0.42)
        let body: [(Double, Double)] = [(112, 352), (150, 339), (349, 279), (651, 279), (850, 339), (888, 352), (884, 779), (116, 779)]
        base.addChildNode(extruded(rounded(behind(body, -150), radii: [16, 16, 60, 60, 16, 16, 8, 8]), from: -250, to: -150, chamfer: 6, [shell]))
        base.addChildNode(extruded(rounded(behind([(118, 777), (882, 777), (878, 793), (122, 793)], -147), radii: [4]), from: -240, to: -147, chamfer: 3, [shell]))
        let foot = powder(0.004, roughness: 0.4, metalness: 0, bumps: 0.4, repeats: 6, light: 0.55)
        base.addChildNode(extruded(rounded(behind([(306, 612), (694, 612), (627, 815), (373, 815)], -128), radii: [6]), from: -230, to: -128, chamfer: 5, [foot]))

        let ring = powder(0.040, roughness: 0.42, metalness: 0.15, bumps: 0.6, repeats: 7, light: 0.85)
        round(236, from: -200, to: -122, 9, ring)
        round(205, from: -140, to: -119, 1, dark(0.1))
        round(200, from: -140, to: -114, 4, ring)
        round(161, from: -130, to: -111, 1, dark(0.25))
        round(128, from: -130, to: -90, 6, dark(0.4))

        let mark = -149.0
        func sign(_ node: SCNNode) {
            let grow = (2760 - node.position.z) / 2760
            (node.position.x, node.position.y) = (node.position.x * grow, node.position.y * grow)
            base.addChildNode(node)
        }
        let area = CGSize(width: 150, height: 36)
        sign(sheet(picture(area) { [self] whole in
            polygon(Self.tmx, x: 157.5, y: 715, height: 36).addClip()
            NSGradient(colors: [0.86, 0.72, 0.95, 0.62].map { NSColor(white: $0, alpha: 1) })!.draw(in: whole, angle: -12)
        }, area, 232.5, 733, z: mark))
        sign(label("FORCE FEEDBACK", size: 9.6, weight: .semibold, NSColor(white: 0.72, alpha: 1), 239, 756.5, z: mark, width: 116))
        sign(label("MODE", size: 12.5, weight: .bold, NSColor(white: 0.85, alpha: 1), 845, 636, z: mark))

        // The Guide button: a silver ball with a dark cross.
        let ball = SCNSphere(radius: 24)
        ball.segmentCount = 64
        ball.materials = [material(0.55, roughness: 0.3, metalness: 0.8)]
        let guide = place(ball, 781, 713.5, -152)
        guide.scale.z = 0.4
        sign(guide)
        let dome = CGSize(width: 48, height: 48)
        sign(sheet(picture(dome) { _ in
            NSBezierPath(ovalIn: CGRect(x: 1, y: 1, width: 46, height: 46)).addClip()
            NSColor(white: 0.07, alpha: 1).setStroke()
            for mirror in [1.0, -1] {
                let arm = NSBezierPath()
                arm.move(to: CGPoint(x: 24 - mirror * 15, y: 7))
                arm.curve(to: CGPoint(x: 24 + mirror * 13, y: 41), controlPoint1: CGPoint(x: 24 - mirror * 11, y: 18), controlPoint2: CGPoint(x: 24, y: 32))
                arm.lineWidth = 5
                arm.stroke()
            }
        }, dome, 781, 713.5, z: -141))
        let lamp = material(0.02, roughness: 0.3)
        (lamp.diffuse.contents, lamp.emission.contents) = (NSColor.red, NSColor(srgbRed: 0.75, green: 0.05, blue: 0.07, alpha: 1))
        sign(disc(867.5, 655, 5, from: -152, to: -145, chamfer: 2, lamp))
    }

    // MARK: Building blocks

    private func add(_ node: SCNNode, _ id: Int, travel: Double = 5, _ glow: SCNMaterial, _ color: NSColor) {
        controls[id] = (node, node.position, travel, glow, color)
        turning.addChildNode(node)
    }

    /// The seat of a button: a low ring that rises towards it, with a thin dark gap in between.
    private func seat(_ x: Double, _ y: Double) {
        let area = CGSize(width: 76, height: 76)
        turning.addChildNode(sheet(picture(area) { _ in
            let shade = NSGradient(colorsAndLocations: (NSColor(white: 0, alpha: 0.75), 0), (NSColor(white: 0, alpha: 0.6), 0.62), (NSColor(white: 0, alpha: 0), 1))!
            shade.draw(fromCenter: CGPoint(x: 38, y: 36), radius: 0, toCenter: CGPoint(x: 38, y: 36), radius: 36, options: [])
        }, area, x, y, z: 3.3))
        turning.addChildNode(turned([(25.2, 2.8, 0), (23.6, 3.6, 1.2), (20.2, 5.9, 0.7), (19, 5.9, 0.3), (18.9, 1, 0)], x, y, material(0.007, roughness: 0.26)))
        turning.addChildNode(disc(x, y, 20, from: 0, to: 3.4, chamfer: 0, dark(0)))
    }

    /// A button that stands well above its seat: sloped sides that catch the light, around a flat top.
    private func cap(_ x: Double, _ y: Double, _ sides: SCNMaterial, top: SCNMaterial? = nil) -> SCNNode {
        let node = turned([(18, 0, 0), (18, 11.6, 0.9), (16.8, 12.9, 0.9), (11.6, 15.9, 0.9), (10.6, 16, 0)], x, y, sides)
        node.addChildNode(turned([(10.8, 16, 0), (5, 16.15, 2), (0, 16.15, 0)], 500, 498, top ?? sides))
        return node
    }

    /// Something round, turned on a lathe: its outline from the outside in, as radius, height and how far each corner is rounded.
    private func turned(_ outline: [(r: Double, z: Double, round: Double)], _ x: Double, _ y: Double, _ material: SCNMaterial) -> SCNNode {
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

    private func material(_ gray: Double, roughness: Double, metalness: Double = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(srgbRed: sqrt(gray), green: sqrt(gray), blue: sqrt(gray), alpha: 1) // about what the light does
        (m.roughness.contents, m.metalness.contents) = (roughness, metalness)
        return m
    }

    /// Black plastic. It still reflects the studio, so what it reflects is dimmed to look as black as it is.
    private func dark(_ light: Double, roughness: Double = 0.45) -> SCNMaterial {
        let m = material(0.006, roughness: roughness)
        m.multiply.contents = NSColor(white: light, alpha: 1)
        return m
    }

    private func powder(_ gray: Double, roughness: Double, metalness: Double, bumps: Double, repeats: Double, light: Double = 1) -> SCNMaterial {
        let m = material(gray, roughness: roughness, metalness: metalness)
        m.multiply.contents = NSColor(white: light, alpha: 1)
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

    /// A closed curve through points of the photo. The sides that start at the given points stay straight.
    private func curved(_ points: [(Double, Double)], straight: Set<Int>) -> NSBezierPath {
        let p = points.map { CGPoint(x: $0.0 - 500, y: 498 - $0.1) }, path = NSBezierPath(), n = p.count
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
    private func polygon(_ points: [(Double, Double)], x: Double, y: Double, height: Double) -> NSBezierPath {
        let path = NSBezierPath()
        for (i, p) in points.enumerated() {
            let place = CGPoint(x: p.0 - x, y: height - (p.1 - y))
            if i == 0 { path.move(to: place) } else { path.line(to: place) }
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

    private func label(_ text: String, font name: String? = nil, size: Double, weight: NSFont.Weight = .regular, _ color: NSColor, _ x: Double, _ y: Double, z: Double,
                       width: Double? = nil) -> SCNNode {
        let font = name.flatMap { NSFont(name: $0, size: size) } ?? NSFont.systemFont(ofSize: size, weight: weight)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let area = string.size(), whole = CGSize(width: area.width + 12, height: area.height + 6)
        let node = sheet(picture(whole) { _ in string.draw(at: CGPoint(x: 6, y: 3)) }, whole, x, y, z: z)
        if let width { node.scale.x = width / area.width } // as wide as in the photo, whatever the font
        return node
    }
}

/// Shows the model. Draws only when something changed, so a wheel at rest costs nothing.
struct WheelView: NSViewRepresentable {
    var degrees: Double
    var input: WheelInput?
    var calibration = Calibration()
    var asked: ButtonPlace?
    /// There is one model for all views, so only the one in front may move it.
    var isPaused = false

    final class Coordinator {
        var model: WheelModel?
        var latest: WheelView?

        func show() {
            guard let latest, !latest.isPaused else { return }
            model?.show(degrees: latest.degrees, input: latest.input, calibration: latest.calibration, asked: latest.asked)
        }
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
            coordinator.show()
            view.scene = model.scene
            view.pointOfView = model.scene.rootNode.childNode(withName: "camera", recursively: false)
        }
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        context.coordinator.latest = self
        context.coordinator.show()
        view.alphaValue = input == nil ? 0.45 : 1
        view.setAccessibilityValue("\(Int(degrees)) degrees")
    }
}
