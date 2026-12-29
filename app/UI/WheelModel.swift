import SceneKit
import simd
import SwiftUI

/// The TMX or the T150 in three dimensions, traced from photos in which the rim is 1000 wide and its axis is at 500, 498.
/// Rim, plate and d-pad are the same on both.
final class WheelModel: ModelKit {
    private let turning = SCNNode(), base = SCNNode(), pad = SCNNode()
    private var controls: [Int: (node: SCNNode, rest: SCNVector3, travel: Double, glow: SCNMaterial, color: NSColor)] = [:]
    private var places: [ButtonPlace: (node: SCNNode, rest: SCNVector3, glow: SCNMaterial)] = [:]
    private var pressed = Set<Int>(), lit = Set<ButtonPlace>()

    private let kind: WheelKind

    /// Each takes a moment, so it is made once, when it is first needed, and not on the main thread.
    static func shared(_ kind: WheelKind) -> Task<WheelModel, Never> { kind == .tmx ? tmx : t150 }
    private static let tmx = Task.detached(priority: .userInitiated) { WheelModel(.tmx) }
    private static let t150 = Task.detached(priority: .userInitiated) { WheelModel(.t150) }

    /// The maker's marks belong on a picture of the wheel, but not on the icon of an app that is not theirs.
    init(_ kind: WheelKind, showsBase: Bool = true, showsMarks: Bool = true) {
        self.kind = kind
        super.init(origin: CGPoint(x: 500, y: 498), distance: 2760, angle: 21.5, size: 640)
        makeLeather()
        makePlate(showsMarks)
        makePaddles()
        kind == .tmx ? makePods() : makeT150Pods()
        if showsBase { kind == .tmx ? makeBase() : makeT150Base() }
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
        let mesh = WheelShape.mesh(), maps = kind == .tmx ? WheelTextures.leather() : WheelTextures.leather(grips: SIMD3(0, 0.335, 0.65))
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
        let top: [(Double, Double)] = kind == .t150 ? [(221, 450), (250, 438), (280, 426.5), (310, 414.5), (340, 403), (365, 392.5), (390, 382.5), (415, 373), (450, 362)] : [(221, 448), (306, 413), (315, 416.5), (332.5, 420.5), (350, 417.5), (364, 404), (371, 388), (405, 373), (440, 359)]
        let neck: [(Double, Double)] = [(422, 716), (421, 668), (415, 627), (404, 598), (383, 574), (345, 557), (221, 555)]
        let outline = curved(top + [(500, 350)] + mirrored(top).reversed() + mirrored(neck).reversed() + neck, straight: [0, 6, 11, 17, 18, 19, 25, 31, 32])
        turning.addChildNode(extruded(outline, from: -4, to: 13, chamfer: 2.5, [coat]))

        // The ridges that hold the leather of the grips.
        let ridge = powder(0.03, roughness: 0.42, metalness: 0, bumps: 0.9, repeats: 6)
        if kind == .t150 { ridge.diffuse.contents = NSColor(srgbRed: 0, green: 0.31, blue: 0.61, alpha: 1) }
        for right in [false, true] {
            for (from, to, high) in [(188.0, 203.0, 31.0), (202, 221, 27)] {
                let bar = [(from, 441), (to, 441), (to, 560), (from, 560)] as [(Double, Double)]
                turning.addChildNode(extruded(rounded(right ? mirrored(bar).reversed() : bar, radii: [6]), from: -28, to: high, chamfer: 5, [ridge]))
            }
        }

        makeBadge(showsMarks)
        for (x, y) in kind == .t150 ? [] : [(500.0, 400.0), (416, 449), (584, 449), (416, 547), (584, 547), (500, 596)] {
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

        makePad()
        if kind == .t150 { return makeT150Buttons() }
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
            if kind == .t150 { return outlines(Self.playStation, x: 430, y: 428, height: 140).fill() }
            for shape in [Self.emblemT, Self.emblemM] { polygon(shape, x: 430, y: 428, height: 140).fill() }
        }, area, 500, 498, z: 29.6))
    }

    private static let emblemT: [(Double, Double)] = [(461.9, 476.1), (540.1, 476.1), (532.6, 489.6), (503.1, 489.6), (486, 518.6), (479.3, 506.9), (489, 489.6), (471.4, 489.6), (467.9, 486.7)]
    private static let emblemM: [(Double, Double)] = [(503.3, 491), (504.3, 491.6), (504.3, 499.6), (519.3, 491.6), (531.6, 491.6), (500.7, 543.9), (494.6, 532.4), (495, 530.3), (505.9, 512.4),
                                                      (493.3, 520.7), (492.1, 519.6), (492.4, 509.3)]
    private static let tmxMark: [(Double, Double)] = [(161.1, 718.6), (220.7, 718.6), (232.4, 729.7), (244, 718.6), (266, 718.6), (277.6, 731.1), (288.9, 718.6), (304, 718.6), (287.1, 737.4), (297.1, 747.7),
                                                  (282.6, 747.7), (277.6, 742.6), (272.6, 747.7), (257.9, 747.7), (268, 737.4), (257.4, 725.4), (257.4, 737.7), (246.4, 747.7), (246, 729.7), (232.4, 742.9),
                                                  (218.9, 729.7), (218.6, 747.7), (207.1, 737.7), (207.1, 728.1), (196.9, 728.1), (196.9, 747.7), (185.1, 747.7), (185.1, 728.1), (170, 728.1)]

    private static let playStation: [[Double]] = [
        [540.2, 506.7, 538.6, 504.9, 536.1, 503.6, 531.3, 502, 525.7, 501.1, 520.8, 500.9, 517, 501.2, 512, 502, 507.7, 503.4, 507.7, 510.7, 522.8, 505.5, 527.6, 505.5, 529.2, 506.1, 529.5, 506.9, 528.8, 507.7, 507.8, 515.3, 507.7, 522.3, 536.5, 512, 538.5, 510.8, 540, 509.4, 540.5, 507.9],
        [490.5, 497.9, 472.1, 504.3, 467.9, 506.1, 465, 508.3, 464.5, 509.6, 465, 511.4, 466.5, 513, 468.4, 514, 476, 516, 480.7, 516.6, 485.1, 516.6, 490.4, 515.9, 490.4, 509.5, 483.8, 512, 481.4, 512.4, 477.2, 512.2, 476.2, 511.8, 475.8, 510.9, 477.4, 509.6, 490.4, 505],
        [493, 464.8, 492.9, 519.3, 505.2, 523.2, 505.2, 477, 505.6, 475.5, 506.5, 474.4, 507.7, 474.3, 509.4, 475.4, 510.1, 476.8, 510.3, 497.4, 511.7, 498, 514.9, 498.8, 517.4, 498.6, 520.2, 497.4, 521.9, 495.6, 523.1, 493.4, 523.9, 489.8, 523.9, 485.5, 523.4, 481.5, 522.3, 478.2, 520.9, 476, 518.9, 473.9, 516, 472, 511.5, 469.9, 499.4, 466.2],
    ]
    private static let t150Mark: [[Double]] = [
        [237.5, 769, 237.5, 785.6, 244.8, 785.6, 245.1, 784.9, 245.7, 784.2, 246.8, 783.8, 258.2, 783.8, 259.6, 784, 260.4, 784.4, 261, 785.2, 261.3, 786.4, 261.2, 788.8, 260.8, 789.9, 259.7, 790.8, 257.9, 791.1, 247.1, 791, 246.2, 790.8, 245.2, 790.1, 244.9, 789.3, 244.7, 788.1, 237.5, 788.1, 237.4, 790.5, 237.7, 792.3, 238.3, 793.8, 239.2, 795, 240.4, 795.8, 241.5, 796.2, 244.9, 796.9, 247.6, 797, 258.3, 797, 261.6, 796.8, 264, 796.4, 265.8, 795.7, 267.3, 794.4, 268.3, 792.9, 268.9, 790.7, 269.1, 785.1, 268.8, 783.3, 268.4, 782.1, 267.7, 780.9, 266.7, 779.8, 266, 779.3, 264.2, 778.6, 261.2, 778.1, 248.9, 778.1, 246.7, 778.5, 244.9, 779.7, 244.8, 775, 267.6, 774.9, 267.7, 769],
        [222, 769, 215.1, 775.8, 224.4, 775.8, 224.6, 776, 224.6, 796.6, 232.3, 796.7, 232.4, 769.1, 232.2, 768.9],
        [274.8, 771.7, 273.7, 773.7, 273.1, 776.4, 272.9, 778.6, 272.9, 788, 273.1, 790.3, 273.8, 792.6, 274.7, 794.1, 276, 795.4, 278.5, 796.5, 280.9, 797, 298.4, 797, 300.8, 796.8, 303, 796, 304.4, 795.2, 305.7, 793.8, 306.7, 791.6, 307.2, 789.2, 307.2, 777.2, 306.8, 775, 306.1, 773, 305.3, 771.6, 304, 770.5, 301.5, 769.3, 298.4, 768.8, 283.2, 768.7, 280.7, 768.9, 278.1, 769.5, 276.2, 770.4],
        [281.8, 776.9, 283.1, 776, 285.2, 775.5, 295, 775.5, 296.6, 775.8, 297.8, 776.4, 298.7, 777.6, 299, 779.3, 299, 786.4, 298.8, 787.8, 298.3, 788.7, 297.8, 789.2, 297, 789.7, 294.9, 790.2, 285.3, 790.2, 283.6, 789.9, 282.4, 789.3, 281.5, 788.2, 281.2, 786.7, 281.2, 778.9, 281.3, 778],
        [204.3, 791.5, 204.3, 799.5, 204.6, 800.6, 205.1, 801.7, 206.1, 802.8, 207.3, 803.6, 208.6, 803.9, 311, 803.9, 312.7, 803.2, 313.9, 802, 314.6, 800.8, 315, 799.2, 314.9, 765.7, 314.2, 764, 313, 762.8, 311.7, 762, 310.1, 761.7, 229.9, 761.7, 226.8, 764.6, 310.6, 764.8, 311.5, 765.4, 312, 766.5, 312, 799.2, 311.5, 800.2, 310.9, 800.8, 310.3, 801, 209, 801, 208.3, 800.7, 207.6, 800.1, 207.2, 799.1, 207.2, 788.7],
        [176, 757, 181.4, 762.3, 182.7, 763.3, 184.3, 764.1, 186.5, 764.7, 195.9, 764.7, 196.6, 765.1, 197.3, 765.8, 197.5, 766.6, 197.5, 792.3, 207.2, 783.1, 207.2, 766.6, 207.6, 765.6, 208.1, 765.1, 208.9, 764.7, 220.7, 764.7, 228.7, 757.1],
    ]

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
        var upper: [(Double, Double)] = [(226, 221), (247, 221), (260, 238), (251, 275), (232, 315), (217, 360), (209, 446), (126, 446), (131, 396), (150, 332), (184, 275), (208, 234)]
        var lower: [(Double, Double)] = [(131, 556), (212, 556), (219, 606), (231, 644), (222, 668), (200, 680), (175, 677), (157, 652), (141, 608)]
        if kind == .t150 {
            upper = [(222, 270), (243, 270), (257, 285), (251, 307), (233, 341), (216, 384), (208, 446), (122, 446), (131, 420), (152, 372), (181, 317), (205, 281)]
            lower = [(131, 556), (208, 556), (207, 612), (215, 652), (220, 688), (212, 706), (194, 716), (174, 712), (160, 696), (145, 650)]
        }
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

    /// The black buttons around the badge, and the one with the PS.
    private func makeT150Buttons() {
        let symbols: [(id: Int, x: Double, y: Double, color: NSColor, draw: (NSBezierPath) -> Void)] = [
            (2, 651, 464, NSColor(srgbRed: 0.15, green: 0.75, blue: 0.62, alpha: 1), { p in
                p.move(to: CGPoint(x: 17, y: 25.5)); p.line(to: CGPoint(x: 9.6, y: 12.6)); p.line(to: CGPoint(x: 24.4, y: 12.6)); p.close()
            }),
            (3, 616, 498.5, NSColor(srgbRed: 0.85, green: 0.42, blue: 0.68, alpha: 1), { $0.appendRect(CGRect(x: 10.2, y: 10.2, width: 13.6, height: 13.6)) }),
            (4, 686, 498.5, NSColor(srgbRed: 0.88, green: 0.24, blue: 0.24, alpha: 1), { $0.appendOval(in: CGRect(x: 9, y: 9, width: 16, height: 16)) }),
            (5, 650.5, 531.5, NSColor(srgbRed: 0.32, green: 0.55, blue: 0.95, alpha: 1), { p in
                for x in [9.6, 24.4] { p.move(to: CGPoint(x: x, y: 9.6)); p.line(to: CGPoint(x: 34 - x, y: 24.4)) }
            }),
        ]
        let area = CGSize(width: 34, height: 34)
        for b in symbols {
            let mark = picture(area) { _ in
                let path = NSBezierPath()
                b.draw(path)
                (path.lineWidth, path.lineJoinStyle) = (2.8, .miter)
                NSColor(white: 0.95, alpha: 1).setStroke()
                path.stroke()
            }
            small(b.x, b.y, 15, id: b.id, b.color, sheet(mark, area, b.x, b.y, z: 19.4))
        }
        small(499, 680, 12.5, id: 12, NSColor(white: 0.75, alpha: 1), label("PS", size: 13, weight: .bold, NSColor(white: 0.95, alpha: 1), 499, 680, z: 19.4))
    }

    /// A low black button that sits in a hole of the plate.
    private func small(_ x: Double, _ y: Double, _ radius: Double, id: Int, _ color: NSColor, _ print: SCNNode) {
        turning.addChildNode(disc(x, y, radius + 2, from: 10, to: 13.5, chamfer: 0, dark(0)))
        let plastic = material(0.012, roughness: 0.24), button = SCNNode()
        button.addChildNode(turned([(radius, 8, 0), (radius, 17, 1.6), (radius - 2.2, 18.9, 1.4), (0, 19.1, 0)], x, y, plastic))
        button.addChildNode(print)
        add(button, id, travel: 3, plastic, color)
    }

    private func makeT150Pods() {
        let shell = brushedMetal(0.8), white = NSColor(white: 0.93, alpha: 1), glow = NSColor(white: 0.55, alpha: 1)
        let upper: [(Double, Double)] = [(245, 440), (229, 424), (217, 408), (213, 391), (218, 374), (229, 364), (243, 359), (260, 358.5), (280, 362), (300, 367), (322, 372), (345, 377), (366, 381), (388, 383), (388, 440)]
        let lower: [(Double, Double)] = [(256, 552), (256, 578), (260, 600), (270, 615), (290, 628), (311, 640), (327, 646), (343, 645.5), (358, 639), (376, 627), (394, 616), (414, 607), (414, 552)]
        for right in [false, true] {
            for points in [upper, lower] {
                turning.addChildNode(extruded(curved(right ? mirrored(points) : points, straight: [points.count - 2, points.count - 1]), from: -34, to: 3, chamfer: 3.5, [shell]))
            }
        }
        for (id, name, x, y) in [(9, "L2", 260.5, 391.0), (8, "R2", 742.5, 393), (6, "SE", 337, 597), (7, "ST", 661.5, 599)] {
            seat(x, y)
            let plastic = material(0.012, roughness: 0.24), button = SCNNode()
            button.addChildNode(cap(x, y, plastic))
            button.addChildNode(label(name, size: 13.5, weight: .bold, white, x, y, z: 16.6))
            add(button, id, plastic, glow)
        }
        turning.addChildNode(label("SHARE", size: 9.5, weight: .semibold, white, 289, 582, z: 3.6))
        turning.addChildNode(label("OPTIONS", size: 9.5, weight: .semibold, white, 709, 587, z: 3.6))
    }

    /// The part that stands on the table and does not turn. It is further away, so it has to be larger to look as in the photo.
    private func makeBase() {
        let shell = powder(0.004, roughness: 0.55, metalness: 0, bumps: 0.5, repeats: 7, light: 0.42)
        let body: [(Double, Double)] = [(112, 352), (150, 339), (349, 279), (651, 279), (850, 339), (888, 352), (884, 779), (116, 779)]
        base.addChildNode(extruded(rounded(behind(body, -150), radii: [16, 16, 60, 60, 16, 16, 8, 8]), from: -250, to: -150, chamfer: 6, [shell]))
        base.addChildNode(extruded(rounded(behind([(118, 777), (882, 777), (878, 793), (122, 793)], -147), radii: [4]), from: -240, to: -147, chamfer: 3, [shell]))
        let foot = powder(0.004, roughness: 0.4, metalness: 0, bumps: 0.4, repeats: 6, light: 0.55)
        base.addChildNode(extruded(rounded(behind([(306, 612), (694, 612), (627, 815), (373, 815)], -128), radii: [6]), from: -230, to: -128, chamfer: 5, [foot]))

        makeHousing(471)

        let mark = -149.0
        let area = CGSize(width: 150, height: 36)
        sign(sheet(picture(area) { [self] whole in
            polygon(Self.tmxMark, x: 157.5, y: 715, height: 36).addClip()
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
        makeLamp(867.5, 655)
    }

    /// The same housing, but its photo was taken from higher up, so that everything behind the wheel lies lower.
    private func makeT150Base() {
        let shell = powder(0.004, roughness: 0.55, metalness: 0, bumps: 0.5, repeats: 7, light: 0.62)
        let body: [(Double, Double)] = [(112, 430), (150, 417), (349, 354), (651, 354), (850, 417), (888, 430), (892, 800), (880, 862), (867, 871), (133, 871), (120, 862), (108, 800)]
        base.addChildNode(extruded(rounded(behind(body, -150), radii: [16, 16, 60, 60, 16, 16, 8, 6, 5, 5, 6, 8]), from: -250, to: -150, chamfer: 6, [shell]))
        base.addChildNode(extruded(rounded(behind([(124, 849), (876, 849), (875, 853), (125, 853)], -149), radii: [1]), from: -152, to: -149, chamfer: 0, [dark(0)]))
        let foot = powder(0.004, roughness: 0.4, metalness: 0, bumps: 0.4, repeats: 6, light: 0.8)
        base.addChildNode(extruded(rounded(behind([(262, 600), (738, 600), (624, 868), (376, 868)], -128), radii: [6]), from: -230, to: -128, chamfer: 5, [foot]))
        makeHousing(525.6)

        let mark = -149.0, white = NSColor(white: 0.88, alpha: 1), area = CGSize(width: 143, height: 51)
        sign(sheet(picture(area) { [self] _ in
            white.setFill()
            outlines(Self.t150Mark, x: 174, y: 755, height: 51).fill()
        }, area, 245.5, 780.5, z: mark))
        makeLamp(802, 729)
        sign(label("MODE", size: 11, weight: .bold, white, 827, 748, z: mark))
        // The switch between the two consoles. PS3 is the one for computers.
        sign(label("PS4", size: 10, weight: .bold, white, 812, 681, z: mark))
        sign(label("PS3", size: 10, weight: .bold, white, 871, 681, z: mark))
        base.addChildNode(extruded(rounded(behind([(828, 674), (854, 674), (854, 688), (828, 688)], mark), radii: [2]), from: mark, to: mark + 1, chamfer: 0, [dark(0)]))
        base.addChildNode(extruded(rounded(behind([(842, 675.5), (852.5, 675.5), (852.5, 686.5), (842, 686.5)], mark), radii: [2]), from: mark, to: mark + 6, chamfer: 1.5, [dark(0.8)]))
        for (id, name, x) in [(10, "L3", 784.0), (11, "R3", 832)] {
            let plastic = material(0.012, roughness: 0.24), button = SCNNode()
            button.addChildNode(turned([(14, 0, 0), (14, 5, 1.4), (12, 6.8, 1.2), (0, 7, 0)], 500, 498, plastic))
            button.addChildNode(label(name, size: 11.5, weight: .bold, white, 500, 498, z: 7.3))
            button.position = SCNVector3(x - 500, 498 - 782, mark)
            let hole = behind([(x, 782)], mark)[0]
            base.addChildNode(disc(hole.0, hole.1, 15.5, from: mark - 1, to: mark + 0.6, chamfer: 0, dark(0)))
            sign(button)
            controls[id] = (button, button.position, 3, plastic, NSColor(white: 0.55, alpha: 1))
        }
    }

    /// What lies behind the wheel is further away, so it has to be larger to look as in the photo.
    private func behind(_ points: [(Double, Double)], _ z: Double) -> [(Double, Double)] {
        let grow = (2760 - z) / 2760
        return points.map { (500 + ($0.0 - 500) * grow, 498 + ($0.1 - 498) * grow) }
    }

    /// Puts a part on the base, where the photo has it.
    private func sign(_ node: SCNNode) {
        let grow = (2760 - node.position.z) / 2760
        (node.position.x, node.position.y) = (node.position.x * grow, node.position.y * grow)
        base.addChildNode(node)
    }

    /// The round part around the axle.
    private func makeHousing(_ y: Double) {
        func round(_ radius: Double, from: Double, to: Double, _ chamfer: Double, _ m: SCNMaterial) {
            let grow = (2760 - to) / 2760
            base.addChildNode(disc(500, 498 + (y - 498) * grow, radius * grow, from: from, to: to, chamfer: chamfer, m))
        }
        let ring = powder(0.040, roughness: 0.42, metalness: 0.15, bumps: 0.6, repeats: 7, light: 0.85)
        round(236, from: -200, to: -122, 9, ring)
        round(205, from: -140, to: -119, 1, dark(0.1))
        round(200, from: -140, to: -114, 4, ring)
        round(161, from: -130, to: -111, 1, dark(0.25))
        round(128, from: -130, to: -90, 6, dark(0.4))
    }

    private func makeLamp(_ x: Double, _ y: Double) {
        let lamp = material(0.02, roughness: 0.3)
        (lamp.diffuse.contents, lamp.emission.contents) = (NSColor.red, NSColor(srgbRed: 0.75, green: 0.05, blue: 0.07, alpha: 1))
        let place = behind([(x, y)], -145)[0]
        base.addChildNode(disc(place.0, place.1, 5, from: -152, to: -145, chamfer: 2, lamp))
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
        var kind: WheelKind?
        var latest: WheelView?

        func show() {
            guard let latest, !latest.isPaused else { return }
            model?.show(degrees: latest.degrees, input: latest.input, calibration: latest.calibration, asked: latest.asked)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ModelNSView {
        ModelNSView(label: "Steering wheel")
    }

    /// Shows the wheel that is connected, or was last.
    private func load(into view: ModelNSView, _ coordinator: Coordinator) {
        let kind = calibration.kind ?? .tmx
        guard kind != coordinator.kind else { return }
        coordinator.kind = kind
        Task { @MainActor in
            let model = await WheelModel.shared(kind).value
            guard coordinator.kind == kind else { return }
            coordinator.model = model
            coordinator.show()
            view.show(model)
        }
    }

    func updateNSView(_ view: ModelNSView, context: Context) {
        context.coordinator.latest = self
        load(into: view, context.coordinator)
        context.coordinator.show()
        view.alphaValue = input == nil ? 0.45 : 1
        view.setAccessibilityValue("\(Int(degrees)) degrees")
    }
}
