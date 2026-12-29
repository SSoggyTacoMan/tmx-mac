import SceneKit
import simd
import SwiftUI

/// The TMX in three dimensions, traced from a photo in which the rim is 1000 wide and its axis is at 500, 498.
final class WheelModel: ModelKit {
    private let turning = SCNNode(), base = SCNNode(), pad = SCNNode()
    private var controls: [Int: (node: SCNNode, rest: SCNVector3, travel: Double, glow: SCNMaterial, color: NSColor)] = [:]
    private var places: [ButtonPlace: (node: SCNNode, rest: SCNVector3, glow: SCNMaterial)] = [:]
    private var pressed = Set<Int>(), lit = Set<ButtonPlace>()

    /// Takes a moment, so it is made once and not on the main thread.
    static let shared = Task.detached(priority: .userInitiated) { WheelModel() }

    /// The maker's marks belong on a picture of the wheel, but not on the icon of an app that is not theirs.
    init(showsBase: Bool = true, showsMarks: Bool = true) {
        super.init(origin: CGPoint(x: 500, y: 498), distance: 2760, angle: 21.5, size: 640)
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
        // The d-pad is one piece, so it tips towards where it is pressed.
        let tip = 0.06
        pad.eulerAngles = SCNVector3((now.contains(13) ? -tip : 0) + (now.contains(15) ? tip : 0), (now.contains(14) ? tip : 0) + (now.contains(16) ? -tip : 0), 0)
        for (place, button) in places {
            button.node.position.z = button.rest.z - (down.contains(place) ? 5 : 0)
            button.glow.emission.contents = litNow.contains(place) ? NSColor(srgbRed: 0.10, green: 0.45, blue: 1, alpha: 1) : NSColor.black
        }
        SCNTransaction.commit()
        (pressed, lit) = (now, litNow)
    }

    // MARK: Parts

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
        // A dome of clear plastic. What shines on it is the light of the scene, so it stays where it is while the wheel turns.
        let gloss = dark(0.55, roughness: 0.09)
        turning.addChildNode(turned([(64, 20, 0), (64, 23.4, 1.5), (59, 25.6, 3), (30, 28.6, 14), (0, 29.2, 0)], 500, 498, gloss))
        guard showsMarks else { return }
        let area = CGSize(width: 140, height: 140)
        turning.addChildNode(sheet(picture(area) { [self] _ in
            NSColor.white.setFill()
            for shape in [Self.emblemT, Self.emblemM] { polygon(shape, x: 430, y: 428, height: 140).fill() }
        }, area, 500, 498, z: 29.6))
    }

    private static let emblemT: [(Double, Double)] = [(461.9, 476.1), (540.1, 476.1), (532.6, 489.6), (503.1, 489.6), (486, 518.6), (479.3, 506.9), (489, 489.6), (471.4, 489.6), (467.9, 486.7)]
    private static let emblemM: [(Double, Double)] = [(503.3, 491), (504.3, 491.6), (504.3, 499.6), (519.3, 491.6), (531.6, 491.6), (500.7, 543.9), (494.6, 532.4), (495, 530.3), (505.9, 512.4),
                                                      (493.3, 520.7), (492.1, 519.6), (492.4, 509.3)]
    private static let tmx: [(Double, Double)] = [(161.1, 718.6), (220.7, 718.6), (232.4, 729.7), (244, 718.6), (266, 718.6), (277.6, 731.1), (288.9, 718.6), (304, 718.6), (287.1, 737.4), (297.1, 747.7),
                                                  (282.6, 747.7), (277.6, 742.6), (272.6, 747.7), (257.9, 747.7), (268, 737.4), (257.4, 725.4), (257.4, 737.7), (246.4, 747.7), (246, 729.7), (232.4, 742.9),
                                                  (218.9, 729.7), (218.6, 747.7), (207.1, 737.7), (207.1, 728.1), (196.9, 728.1), (196.9, 747.7), (185.1, 747.7), (185.1, 728.1), (170, 728.1)]

    /// The d-pad: one disc in a dark gap. A smooth cross stands out from it, and the four corners in between are lower and brushed.
    private func makePad() {
        let (x, y, radius, half) = (355.5, 491.0, 38.4, 7.2)
        turning.addChildNode(disc(x, y, 41, from: 11, to: 13.4, chamfer: 0, dark(0)))
        pad.position = SCNVector3(x - 500, 498 - y, 15.5)
        turning.addChildNode(pad)
        let circle = NSBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        pad.addChildNode(extruded(circle, from: -2, to: 2, chamfer: 1, [brushedMetal(1)], round: true))

        let outer = radius - 0.3, end = asin(half / outer) * 180 / .pi, fillet = 4.0, cross = NSBezierPath()
        cross.move(to: CGPoint(x: half + fillet, y: -half))
        for i in 0..<4 {
            let turn = AffineTransform(rotationByDegrees: Double(i) * 90), at = { (x: Double, y: Double) in turn.transform(CGPoint(x: x, y: y)) }
            cross.appendArc(withCenter: .zero, radius: outer, startAngle: Double(i) * 90 - end, endAngle: Double(i) * 90 + end)
            cross.line(to: at(half + fillet, half))
            cross.curve(to: at(half, half + fillet), controlPoint1: at(half + fillet * 0.45, half), controlPoint2: at(half, half + fillet * 0.45))
        }
        cross.close()
        let satin = { [self] in powder(0.006, roughness: 0.34, metalness: 0, bumps: 0.08, repeats: 6, light: 0.8) }
        pad.addChildNode(extruded(cross, from: 0, to: 6.4, chamfer: 1.7, [satin(), satin(), satin(), material(0.16, roughness: 0.24, metalness: 0.75)], round: true))

        // What lights up: the flat top of each arm. Up, right, down, left.
        for (i, id) in [13, 14, 15, 16].enumerated() {
            let arm = NSBezierPath(), shine = satin(), h = half - 1.8
            arm.move(to: .zero)
            arm.line(to: CGPoint(x: h, y: h))
            arm.line(to: CGPoint(x: h, y: outer - 3))
            arm.line(to: CGPoint(x: -h, y: outer - 3))
            arm.line(to: CGPoint(x: -h, y: h))
            arm.close()
            let node = extruded(arm, from: 5, to: 6.45, chamfer: 0, [shine])
            node.eulerAngles.z = -Double(i) * .pi / 2
            pad.addChildNode(node)
            controls[id] = (node, node.position, 0, shine, NSColor(white: 0.75, alpha: 1))
        }
    }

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
}

/// Shows a model. Draws only when something changed, so a wheel at rest costs nothing.
final class ModelNSView: SCNView {
    private weak var kit: ModelKit?
    private var last = CGPoint.zero

    convenience init(label: String) {
        self.init(frame: .zero)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        rendersContinuously = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(label)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    func show(_ kit: ModelKit) {
        (self.kit, scene, pointOfView) = (kit, kit.scene, kit.camera)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        turn(to: CGPoint(x: min(max(p.x / bounds.width * 2 - 1, -1), 1), y: min(max(p.y / bounds.height * 2 - 1, -1), 1)))
    }

    override func mouseExited(with event: NSEvent) { turn(to: .zero) }

    private func turn(to p: CGPoint) {
        guard hypot(p.x - last.x, p.y - last.y) > 0.03 || p == .zero, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        last = p
        kit?.look(p)
    }
}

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

    func makeNSView(context: Context) -> ModelNSView {
        let view = ModelNSView(label: "Steering wheel"), coordinator = context.coordinator
        Task { @MainActor in
            let model = await WheelModel.shared.value
            coordinator.model = model
            coordinator.show()
            view.show(model)
        }
        return view
    }

    func updateNSView(_ view: ModelNSView, context: Context) {
        context.coordinator.latest = self
        context.coordinator.show()
        view.alphaValue = input == nil ? 0.45 : 1
        view.setAccessibilityValue("\(Int(degrees)) degrees")
    }
}
