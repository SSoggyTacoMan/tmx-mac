import SceneKit
import simd
import SwiftUI

/// The two pedals that come with both the TMX and the T150, measured from a photo: the camera was worked out first, then everything else in millimetres.
/// X to the right, Y up, Z towards the driver.
final class PedalModel: ModelKit {
    enum Part { case both, brake, gas }

    static let shared = Task.detached(priority: .userInitiated) { PedalModel(.both) }
    /// One pedal on its own, seen almost from the front.
    static let brake = Task.detached(priority: .userInitiated) { PedalModel(.brake) }
    static let gas = Task.detached(priority: .userInitiated) { PedalModel(.gas) }

    private struct Pedal { let arm: SCNNode, skin: [SCNMaterial] }
    private var brake: Pedal?, gas: Pedal?

    init(_ part: Part) {
        switch part {
        case .both: // from where the photo was taken
            super.init(origin: .zero, middle: SCNVector3(23, 125.7, -19), distance: 1950, angle: 15.03, view: (33.85, 17.3), size: 330)
            makeBase()
            makeTread()
            makeCable()
            brake = makePedal(foot: SCNVector3(-74, 209, -121), lean: 25.3, arm: (x: -76.4, half: 22.4, y: 68.3, z: -89.4, lean: 18, from: -44, to: 120))
            gas = makePedal(foot: SCNVector3(78.5, 203.5, -127), lean: 45.2, arm: (x: 80.2, half: 21.3, y: 69.9, z: -97, lean: 18.5, from: -44, to: 118), upsideDown: true)
        case .brake, .gas:
            super.init(origin: .zero, middle: SCNVector3(0, -4, -14), distance: 1100, angle: 10.6, view: (25, 10), size: 150)
            let pedal = makePedal(foot: SCNVector3(part == .brake ? 2 : -2, 0, 0), lean: 14, arm: (x: 0, half: 22, y: -141, z: 22, lean: 10, from: 56, to: 140), upsideDown: part == .gas)
            if part == .brake { brake = pedal } else { gas = pedal }
        }
        addRimLight()
    }

    /// From behind and above, without a shadow: it draws the bright edges.
    private func addRimLight() {
        let light = SCNLight(), node = SCNNode()
        light.type = .directional
        light.intensity = 950
        light.color = NSColor(srgbRed: 0.93, green: 0.95, blue: 1, alpha: 1)
        node.light = light
        node.look(at: SCNVector3(0.35, -0.62, 0.72))
        scene.rootNode.addChildNode(node)
    }

    /// How far each is pressed, 0 to 1. The one that is asked for glows.
    func show(brake: Double, gas: Double, asked: Calibrator.Step? = nil) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for (pedal, value, isAsked) in [(self.brake, brake, asked == .brake), (self.gas, gas, asked == .gas)] {
            guard let pedal else { continue }
            pedal.arm.eulerAngles.x = -min(max(value, 0), 1) * 15 * .pi / 180
            let light = isAsked ? 0.34 + 0.22 * value : value * 0.30
            for skin in pedal.skin { skin.emission.contents = NSColor(srgbRed: 0.08 * light, green: 0.48 * light, blue: min(light * 1.5, 1), alpha: 1) }
        }
        SCNTransaction.commit()
    }

    // MARK: The base

    private static let slope = 0.2, front = 150.4

    /// A smooth line through measured points, listed from the front to the back.
    private static func along(_ points: [(z: Double, value: Double)], _ z: Double) -> Double {
        let i = min(points.lastIndex { $0.z >= z } ?? 0, points.count - 2)
        let (a, b, c, d) = (points[max(i - 1, 0)], points[i], points[i + 1], points[min(i + 2, points.count - 1)])
        let width = c.z - b.z, t = min(max((z - b.z) / width, 0), 1)
        let (m, k) = ((c.value - a.value) / (c.z - a.z) * width, (d.value - b.value) / (d.z - b.z) * width)
        return (2 * t * t * t - 3 * t * t + 1) * b.value + (t * t * t - 2 * t * t + t) * m + (3 * t * t - 2 * t * t * t) * c.value + (t * t * t - t * t) * k
    }

    private static func height(_ z: Double) -> Double {
        z > -60 ? 20.3 + (front - z) * slope
            : along([(-30, 56.4), (-60, 62.4), (-89, 68.4), (-146, 81), (-185, 91), (-210, 95.3), (-226, 94.6)], z)
    }
    private static func top(_ z: Double) -> Double {
        along([(150.4, 109), (134, 125.3), (111, 139.5), (81, 148), (42, 152), (-9, 150), (-62, 142.5), (-108, 134), (-146, 127.5), (-190, 121), (-300, 114)], z)
    }
    private static func bottom(_ z: Double) -> Double {
        along([(150.4, 114), (131, 121), (109, 136), (84, 148), (45, 155), (1, 157), (-44, 155), (-92, 150), (-157, 138), (-215, 128), (-300, 118)], z)
    }

    private static let slots = (front: -88.0, back: -191.0, inner: 55.5, outer: 101.5)

    private func makeBase() {
        // Slices from the front to the back. Each runs from the floor over the left edge, the top and the right edge down again.
        let zs = [150.4, 147, 142, 134, 124, 111] + stride(from: 96.0, through: -80, by: -8) + [Self.slots.front] + stride(from: -96.0, through: -184, by: -8)
            + [Self.slots.back, -198, -205, -212, -219, -226]
        func slice(_ z: Double, height h: Double, floor: Double = 0) -> [SIMD3<Double>] {
            let x = Self.top(z), round = z > -80 ? 2.2 : 2.2 + min((-80 - z) / 12, 7)
            var right = [SIMD3(Self.bottom(z), floor, z)]
            right.append(SIMD3(Self.bottom(z) * 0.06 + (x + 0.6) * 0.94, h - (h - floor) * 0.06 - round, z))
            for step in 0...5 {
                let a = Double(step) / 5 * .pi / 2
                right.append(SIMD3(x - round * (1 - cos(a)), h - round * (1 - sin(a)), z))
            }
            let flat = [Self.slots.outer, Self.slots.inner].map { SIMD3($0, h, z) }
            return (right + flat).map { SIMD3(-$0.x, $0.y, $0.z) } + (right + flat).reversed()
        }
        var rows = zs.map { slice($0, height: Self.height($0)) }
        // Round the rear edge, then down the back, which leans outwards.
        for (z, h, floor) in [(-230.0, 92.8, 4.0), (-233, 89.6, 5), (-250, 70, 7), (-275, 41, 10), (-299, 13.2, 12)] { rows.append(slice(z, height: h, floor: floor)) }
        let plastic = powder(0.0035, roughness: 0.40, metalness: 0, bumps: 0.26, repeats: 7, light: 0.60)
        let first = zs.firstIndex(of: Self.slots.front)!, last = zs.firstIndex(of: Self.slots.back)!
        scene.rootNode.addChildNode(skin(rows, plastic) { row, column in (first..<last).contains(row) && (column == 8 || column == 10) })

        let face = rows[0]
        let lip = face.map { SIMD3($0.x, $0.y, Self.front) }, foot = face.map { SIMD3($0.x / Self.top(Self.front) * 114, 0, Self.front - 0.4) }
        scene.rootNode.addChildNode(skin([foot, lip], plastic))

        // Inside the slots: walls, and a grille that can be seen behind the pedals.
        let grille = dark(1, roughness: 0.8)
        grille.diffuse.contents = picture(CGSize(width: 8, height: 8)) { area in
            NSColor(white: 0.02, alpha: 1).setFill()
            area.fill()
            NSColor(white: 0.17, alpha: 1).setFill()
            NSBezierPath(ovalIn: CGRect(x: 0.6, y: 0.6, width: 3.4, height: 3.4)).fill()
            NSBezierPath(ovalIn: CGRect(x: 4.6, y: 4.6, width: 3.4, height: 3.4)).fill()
        }
        (grille.diffuse.wrapS, grille.diffuse.wrapT) = (.repeat, .repeat)
        grille.diffuse.contentsTransform = SCNMatrix4MakeScale(50, 50, 1)
        smooth(grille.diffuse)
        for side in [-1.0, 1] {
            let xs = [Self.slots.inner * side, Self.slots.outer * side], inside = zs[first...last]
            let walls = [xs[0], xs[1]].map { x in inside.map { [SIMD3(x, Self.height($0), $0), SIMD3(x, Self.height($0) - 60, $0)] } }
            for wall in walls { scene.rootNode.addChildNode(skin(wall, dark(0.05, roughness: 0.8))) }
            for z in [Self.slots.front, Self.slots.back] {
                scene.rootNode.addChildNode(skin([xs.map { SIMD3($0, Self.height(z), z) }, xs.map { SIMD3($0, Self.height(z) - 60, z) }], dark(0.05, roughness: 0.8)))
            }
            scene.rootNode.addChildNode(skin(inside.map { z in xs.map { SIMD3($0, Self.height(z) - (z < -150 ? 5 : 58), z) } }, grille))
        }
    }

    /// The foot rest: a plate with pills in alternating directions, and six screws.
    private func makeTread() {
        let plate = SCNNode(), middle = 29.0, tilt = atan(Self.slope)
        plate.position = SCNVector3(0, Self.height(middle), middle)
        plate.eulerAngles.x = -(.pi / 2 - tilt)
        scene.rootNode.addChildNode(plate)
        let place = { (x: Double, z: Double) in (x, (z - middle) / cos(tilt)) }
        let side = [(120.5, -70.0), (131, -40), (134.8, -6), (134.5, 25), (130.5, 55), (124, 90), (113.6, 116), (106, 127.5)].map { place($0.0, $0.1) }
        let outline = curved(side + mirrored(side).reversed(), straight: [7, 15])
        plate.addChildNode(extruded(outline, from: -4, to: 0.35, chamfer: 0.2, [dark(0.02)]))
        let inner = NSBezierPath()
        inner.append(outline)
        inner.transform(using: AffineTransform(scaleByX: 0.990, byY: 0.987))
        var pills: [(a: SIMD2<Double>, b: SIMD2<Double>)] = []
        for row in 0..<15 {
            for column in -8...8 {
                let p = place(Double(column) * 17.4 - 2, 119.8 - Double(row) * 12.9), flat = (row + column) % 2 == 0
                // At the edge they are cut short.
                for long in flat ? [18.0, 12, 7] : [15.0, 10, 6.5] {
                    let reach = SIMD2(flat ? long / 2 : 2.7, flat ? 2.7 : long / 2), room = reach + SIMD2(4, 3.5), middle = SIMD2(p.0, -p.1)
                    guard [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)].allSatisfy({ inner.contains(CGPoint(x: middle.x + room.x * $0.0, y: middle.y + room.y * $0.1)) }) else { continue }
                    pills.append((middle - (reach - 2.7), middle + (reach - 2.7)))
                    break
                }
            }
        }
        plate.addChildNode(relief(inner, step: 0.9, edge: 0.7, powder(0.0045, roughness: 0.36, metalness: 0, bumps: 0.14, repeats: 7, light: 0.75)) { p in
            for pill in pills where abs(p.x - (pill.a.x + pill.b.x) / 2) < 10 && abs(p.y - (pill.a.y + pill.b.y) / 2) < 10 {
                let d = Self.distance(p, pill.a, pill.b) / 2.9
                if d < 1 { return 0.9 + 2.3 * (1 - Self.ease(0.30, 1, d)) }
            }
            return 0.9
        })
        for (x, z) in [(-119.5, -68.0), (-1, -71), (119.5, -68), (-103.7, 122), (-1.5, 120.5), (103.7, 122)] {
            let p = place(x, z)
            screw(on: plate, p.0, p.1, z: 0.8, radius: 3.6)
        }
    }

    private func makeCable() {
        let points = [SIMD3<Double>(-60, 30, -285), SIMD3(-150, 9, -322), SIMD3(-276, 3, -348), SIMD3(-345, 3, -358), SIMD3(-426, 3, -379), SIMD3(-472, 3, -392), SIMD3(-497, 3, -388),
                      SIMD3(-512, 3, -366), SIMD3(-508, 3, -335)]
        var line: [SIMD3<Double>] = []
        for i in 0..<(points.count - 1) {
            let (a, b, c, d) = (points[max(i - 1, 0)], points[i], points[i + 1], points[min(i + 2, points.count - 1)])
            for step in 0..<12 {
                let t = Double(step) / 12
                // In small steps, or older compilers give up on it.
                let bend: SIMD3<Double> = a * 2.0 - b * 5.0, rest: SIMD3<Double> = c * 4.0 - d
                let twist: SIMD3<Double> = (b - c) * 3.0, ends: SIMD3<Double> = d - a
                var p: SIMD3<Double> = b * 2.0
                p += (c - a) * t
                p += (bend + rest) * (t * t)
                p += (twist + ends) * (t * t * t)
                line.append(p * 0.5)
            }
        }
        let rings = line.indices.map { i -> [SIMD3<Double>] in
            let along = simd_normalize(line[min(i + 1, line.count - 1)] - line[max(i - 1, 0)])
            let side = simd_normalize(simd_cross(along, SIMD3(0, 1, 0))), up = simd_cross(side, along)
            return (0...14).map { k in let a = Double(k) / 14 * 2 * .pi; return line[i] + (side * cos(a) + up * sin(a)) * 2.7 }
        }
        // It fades away where it leaves the picture.
        let rubber = dark(0.45, roughness: 0.36)
        rubber.transparent.contents = picture(CGSize(width: 4, height: 100)) { area in
            NSGradient(colorsAndLocations: (NSColor(white: 1, alpha: 0), 0), (NSColor(white: 1, alpha: 1), 0.28), (NSColor(white: 1, alpha: 1), 1))!.draw(in: area, angle: 90)
        }
        scene.rootNode.addChildNode(skin(rings, rubber, map: { row, column in CGPoint(x: 0.5, y: Double(row) / Double(rings.count - 1)) }))
    }

    // MARK: A pedal

    /// Both have the same plate for the foot. The accelerator has it upside down.
    private func makePedal(foot place: SCNVector3, lean: Double, arm a: (x: Double, half: Double, y: Double, z: Double, lean: Double, from: Double, to: Double), upsideDown: Bool = false) -> Pedal {
        let degree = Double.pi / 180, hinge = SCNVector3(a.x, a.y - 40, a.z - 26), moving = SCNNode()
        moving.position = hinge
        scene.rootNode.addChildNode(moving)
        let plastic = powder(0.003, roughness: 0.36, metalness: 0, bumps: 0.2, repeats: 5, light: 0.62)

        // The arm: a plate in front, and behind it a frame with ribs that run to and fro.
        let arm = SCNNode()
        arm.position = SCNVector3(0, a.y - hinge.y, a.z - hinge.z)
        arm.eulerAngles.x = -a.lean * degree
        moving.addChildNode(arm)
        arm.addChildNode(extruded(rounded([(-a.half, -a.to), (a.half, -a.to), (a.half, -a.from), (-a.half, -a.from)], radii: [2]), from: -4, to: 0, chamfer: 0.9, [plastic], round: true))
        let deep = { (y: Double) in 46.3 - 0.083 * y }, frame = NSBezierPath()
        frame.appendPolygon([CGPoint(x: 2, y: a.from), CGPoint(x: deep(a.from), y: a.from), CGPoint(x: deep(a.to), y: a.to), CGPoint(x: 2, y: a.to)])
        // The corners of the zigzag, in turn at the front and at the back.
        var corners: [CGPoint] = []
        for i in 0..<12 {
            let y = i % 2 == 0 ? Double(i / 2) * 43.5 - 52 : Double(i / 2) * 43.5 - 38
            corners.append(CGPoint(x: i % 2 == 0 ? 4 : deep(y) - 2.4, y: y))
        }
        for i in 0..<(corners.count - 2) {
            let hole = Self.shrunk([corners[i], corners[i + 1], corners[i + 2]], by: 0.9)
            guard hole.allSatisfy({ $0.y > a.from + 3 && $0.y < a.to - 3 }) else { continue }
            frame.appendPolygon(hole, clockwise: true)
        }
        let ribs = SCNNode()
        ribs.eulerAngles.y = .pi / 2 // so that X of the outline points to the back
        ribs.addChildNode(extruded(frame, from: -a.half + 0.8, to: a.half - 0.8, chamfer: 0.35, [powder(0.006, roughness: 0.3, metalness: 0, bumps: 0.1, repeats: 5, light: 0.9)]))
        let wall = NSBezierPath()
        wall.appendPolygon([CGPoint(x: 2, y: a.from + 1), CGPoint(x: deep(a.from) - 1, y: a.from + 1), CGPoint(x: deep(a.to) - 1, y: a.to - 1), CGPoint(x: 2, y: a.to - 1)])
        ribs.addChildNode(extruded(wall, from: -a.half + 4, to: a.half - 4, chamfer: 0, [dark(0.10, roughness: 0.6)]))
        arm.addChildNode(ribs)

        // The plate for the foot. Its front is a layer with openings, so that the hollows have edges of their own.
        let foot = SCNNode()
        foot.position = SCNVector3(place.x - hinge.x, place.y - hinge.y, place.z - hinge.z)
        foot.simdOrientation = simd_quatf(angle: Float(-lean * degree), axis: SIMD3(1, 0, 0)) * simd_quatf(angle: upsideDown ? .pi : 0, axis: SIMD3(0, 0, 1))
        moving.addChildNode(foot)
        let outline = { [self] in rounded([(-16, -86), (55.5, -86), (53.5, -31.5), (41, -23), (43, 60.5), (-14, 60.5), (-41.5, 41), (-41, -65)], radii: [8, 11, 6, 5, 12, 7, 7, 8]) }
        let skin = powder(0.0045, roughness: 0.33, metalness: 0, bumps: 0.16, repeats: 6, light: 0.8), floor = powder(0.003, roughness: 0.36, metalness: 0, bumps: 0.14, repeats: 6, light: 0.6)
        foot.addChildNode(extruded(outline(), from: -9.5, to: -2.3, chamfer: 0, [floor]))
        let grooves = [(-19.0, 75.5), (-29, 58), (-38, 40.5)].map { left, y in (SIMD2(left + 4.2, y), SIMD2(45.3, y)) }
        let ovals = [20.0, 0, -20, -40].enumerated().flatMap { row, y in (row % 2 == 1 ? [-26.2, 0, 26.2] : [-26.2, 26.2]).map { SIMD2($0, y) } }
        let tilt = 42 * degree, axis = SIMD2(cos(tilt), sin(tilt))
        foot.addChildNode(relief(outline(), step: 0.8, edge: 2.3, skin) { p in
            for (a, b) in grooves {
                let d = Self.distance(p, a, b) / 4.3
                if d < 1 { return -3.0 * (1 - Self.ease(0.45, 1, d)) }
            }
            for y in [14.0, -16.3] {
                let d = simd_distance(p, SIMD2(-0.5, y)) / 6.6
                if d < 1 { return -3.2 * (1 - Self.ease(0.72, 1, d)) }
            }
            for middle in ovals {
                let v = p - middle, d = simd_length(SIMD2(simd_dot(v, axis) / 10, (v.y * axis.x - v.x * axis.y) / 4.9))
                if d < 1 { return -2.9 * (1 - Self.ease(0.55, 1, d)) }
            }
            return 0
        })
        for y in [-14.0, 16.3] { screw(on: foot, -0.5, y, z: -3, radius: 4.4) } // counted downwards, like a photo
        // What joins the two. Mostly out of sight.
        let joint = SCNBox(width: 34, height: 44, length: 14, chamferRadius: 2)
        joint.materials = [dark(0.2)]
        let node = SCNNode(geometry: joint)
        node.position = SCNVector3(0, 0, -16)
        foot.addChildNode(node)
        return Pedal(arm: moving, skin: [skin, floor])
    }

    private func screw(on node: SCNNode, _ x: Double, _ y: Double, z: Double, radius: Double) {
        node.addChildNode(turned([(radius, z - 1, 0), (radius, z + 0.9, 0.5), (radius * 0.62, z + 1.9, 0.8), (0, z + 2, 0)], x, y, material(0.03, roughness: 0.22, metalness: 0.7)))
        node.addChildNode(disc(x, y, radius * 0.36, from: z, to: z + 2.1, chamfer: 0, dark(0)))
    }

    // MARK: Free shapes

    private static func ease(_ from: Double, _ to: Double, _ x: Double) -> Double { let t = min(max((x - from) / (to - from), 0), 1); return t * t * (3 - 2 * t) }

    private static func distance(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let along = b - a, long = simd_length_squared(along)
        return simd_distance(p, a + along * (long > 0 ? min(max(simd_dot(p - a, along) / long, 0), 1) : 0))
    }

    /// The front of a plate as a fine grid, raised and lowered point by point, with a rounded edge.
    private func relief(_ outline: NSBezierPath, step: Double, edge: Double, _ material: SCNMaterial, height: (SIMD2<Double>) -> Double) -> SCNNode {
        // By hand, because the system's flattening cuts small corners off.
        var corners: [SIMD2<Double>] = [], buffer = [NSPoint](repeating: .zero, count: 3)
        func add(_ p: SIMD2<Double>) { if corners.last.map({ simd_distance($0, p) > 0.05 }) ?? true { corners.append(p) } }
        for i in 0..<outline.elementCount {
            let kind = outline.element(at: i, associatedPoints: &buffer), p = buffer.map { SIMD2<Double>($0.x, $0.y) }
            if kind == .closePath { continue }
            guard kind != .moveTo, kind != .lineTo, let start = corners.last else { add(p[0]); continue }
            for step in 1...10 {
                let t = Double(step) / 10, u = 1 - t
                add(start * (u * u * u) + p[0] * (3 * u * u * t) + p[1] * (3 * u * t * t) + p[2] * (t * t * t))
            }
        }
        if simd_distance(corners[0], corners[corners.count - 1]) < 0.05 { corners.removeLast() }
        let box = outline.bounds, columns = Int(box.width / step) + 3, rows = Int(box.height / step) + 3
        var points: [SIMD3<Double>] = [], inside: [Bool] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let p = SIMD2(box.minX + (Double(column) - 0.5) * step, box.minY + (Double(row) - 0.5) * step)
                var nearest = Double.infinity, spot = p, within = false
                for i in corners.indices {
                    let a = corners[i], b = corners[(i + 1) % corners.count], along = b - a
                    let t = min(max(simd_dot(p - a, along) / simd_length_squared(along), 0), 1), q = a + along * t, d = simd_distance_squared(p, q)
                    if d < nearest { (nearest, spot) = (d, q) }
                    if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) { within.toggle() }
                }
                // What lies outside moves onto the edge, so that the edge is a clean line.
                let place = within ? p : spot, away = within ? min(nearest.squareRoot(), edge) : 0
                points.append(SIMD3(place.x, place.y, height(place) - edge + (edge * edge - (edge - away) * (edge - away)).squareRoot()))
                inside.append(within)
            }
        }
        var normals = [SIMD3<Double>](repeating: .zero, count: points.count), triangles: [UInt32] = []
        for row in 1..<rows {
            for column in 1..<columns {
                let a = (row - 1) * columns + column - 1, b = a + 1, c = b + columns, d = a + columns
                guard inside[a] || inside[b] || inside[c] || inside[d] else { continue }
                for t in [[a, b, c], [a, c, d]] {
                    let n = simd_cross(points[t[1]] - points[t[0]], points[t[2]] - points[t[0]])
                    for v in t { normals[v] += n }
                    triangles += t.map(UInt32.init)
                }
            }
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points.map { SCNVector3($0) }),
                                             SCNGeometrySource(normals: normals.map { SCNVector3(simd_length($0) > 0 ? simd_normalize($0) : SIMD3(0, 0, 1)) }),
                                             SCNGeometrySource(textureCoordinates: points.map { CGPoint(x: $0.x / 200, y: $0.y / 200) })],
                                   elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    /// A triangle with all sides moved inwards.
    private static func shrunk(_ p: [CGPoint], by distance: Double) -> [CGPoint] {
        let sides = [hypot(p[1].x - p[2].x, p[1].y - p[2].y), hypot(p[2].x - p[0].x, p[2].y - p[0].y), hypot(p[0].x - p[1].x, p[0].y - p[1].y)], around = sides.reduce(0, +)
        let c = CGPoint(x: zip(sides, p).reduce(0) { $0 + $1.0 * $1.1.x } / around, y: zip(sides, p).reduce(0) { $0 + $1.0 * $1.1.y } / around)
        let area = abs((p[1].x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (p[1].y - p[0].y)) / 2, share = max(1 - distance / (2 * area / around), 0.05)
        return p.map { CGPoint(x: c.x + ($0.x - c.x) * share, y: c.y + ($0.y - c.y) * share) }
    }

    /// Joins rows of points into a smooth surface, seen from both sides. Leaves out the fields for which `hole` says so.
    private func skin(_ rows: [[SIMD3<Double>]], _ material: SCNMaterial, map: ((Int, Int) -> CGPoint)? = nil, hole: (Int, Int) -> Bool = { _, _ in false }) -> SCNNode {
        let width = rows[0].count, points = rows.flatMap { $0 }
        var normals = [SIMD3<Double>](repeating: .zero, count: points.count), triangles: [UInt32] = []
        for row in 1..<rows.count {
            for i in 0..<(width - 1) {
                let (a, b) = ((row - 1) * width + i, (row - 1) * width + i + 1), (c, d) = (b + width, a + width), isHole = hole(row - 1, i)
                for t in [[a, b, c], [a, c, d]] {
                    let n = simd_cross(points[t[1]] - points[t[0]], points[t[2]] - points[t[0]])
                    for v in t { normals[v] += n }
                    if !isHole { triangles += t.map(UInt32.init) }
                }
            }
        }
        // All one way round: outwards, which for these shapes is up or to the front on average.
        let flips = normals.reduce(0) { $0 + $1.y + $1.z * 0.3 } < 0
        if flips { for t in stride(from: 0, to: triangles.count, by: 3) { triangles.swapAt(t, t + 1) } }
        let places = points.indices.map { i -> CGPoint in
            if let map { return map(i / width, i % width) }
            let p = points[i]
            return CGPoint(x: p.x / 300 + p.y / 420, y: p.z / 300 + p.y / 260)
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points.map { SCNVector3($0) }),
                                             SCNGeometrySource(normals: normals.map { n in SCNVector3(simd_length(n) > 0 ? simd_normalize(flips ? -n : n) : SIMD3(0, 1, 0)) }),
                                             SCNGeometrySource(textureCoordinates: places)],
                                   elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
        material.isDoubleSided = true
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }
}

private extension NSBezierPath {
    private static func turn(_ p: [NSPoint]) -> Double {
        var area = 0.0
        for (a, b) in zip(p, p.dropFirst() + p.prefix(1)) { area += a.x * b.y - b.x * a.y }
        return area
    }

    func appendPolygon(_ points: [CGPoint], clockwise: Bool = false) {
        let p = (Self.turn(points) < 0) == clockwise ? points : points.reversed()
        move(to: p[0])
        p.dropFirst().forEach(line)
        close()
    }
}

struct PedalView: NSViewRepresentable {
    var part = PedalModel.Part.both
    var input: WheelInput?
    /// The step of the calibration that asks for a pedal.
    var asked: Calibrator.Step?
    var isPaused = false

    final class Coordinator {
        var model: PedalModel?
        var latest: PedalView?

        func show() {
            guard let latest, !latest.isPaused else { return }
            model?.show(brake: latest.input?.brake ?? 0, gas: latest.input?.gas ?? 0, asked: latest.asked)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ModelNSView {
        let view = ModelNSView(label: "Pedals"), coordinator = context.coordinator
        Task { @MainActor in
            let model = await (part == .both ? PedalModel.shared : part == .brake ? PedalModel.brake : PedalModel.gas).value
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
    }
}
