import SwiftUI

/// A TMX, turned as far as the real one, with its buttons lit while they are pressed.
/// Everything is measured on a square of 1000 by 1000 with the wheel's axis in the middle.
struct WheelDrawing: View {
    var degrees: Double
    var input: WheelInput?
    var showsBase = true

    var body: some View {
        GeometryReader { area in
            let size = min(area.size.width, area.size.height)
            ZStack {
                if showsBase { Canvas { context, _ in WheelBase.draw(in: scaled(context, size)) } }
                ZStack {
                    Canvas { context, _ in WheelRim.draw(in: scaled(context, size)) }.drawingGroup() // drawn once, then only turned
                    if let input { Canvas { context, _ in WheelRim.drawPressed(input, in: scaled(context, size)) } }
                }
                .rotationEffect(.degrees(degrees))
            }
            .frame(width: size, height: size)
            .position(x: area.size.width / 2, y: area.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(input == nil ? 0.4 : 1)
        .accessibilityElement()
        .accessibilityLabel("Steering wheel")
        .accessibilityValue("\(Int(degrees)) degrees")
    }

    private func scaled(_ context: GraphicsContext, _ size: Double) -> GraphicsContext {
        var context = context
        context.scaleBy(x: size / 1000, y: size / 1000)
        return context
    }
}

private let middle = CGPoint(x: 500, y: 500)

private func circle(_ x: Double, _ y: Double, _ radius: Double) -> Path {
    Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
}

private func shade(_ from: Double, _ to: Double, _ top: Double = 0, _ bottom: Double = 1000) -> GraphicsContext.Shading {
    .linearGradient(Gradient(colors: [Color(white: from), Color(white: to)]), startPoint: CGPoint(x: 500, y: top), endPoint: CGPoint(x: 500, y: bottom))
}

/// A closed shape with rounded corners.
private func rounded(_ radius: Double, _ points: [(Double, Double)]) -> Path {
    let p = points.map { CGPoint(x: $0.0, y: $0.1) }
    var path = Path()
    path.move(to: CGPoint(x: (p[p.count - 1].x + p[0].x) / 2, y: (p[p.count - 1].y + p[0].y) / 2))
    for i in p.indices { path.addArc(tangent1End: p[i], tangent2End: p[(i + 1) % p.count], radius: radius) }
    path.closeSubpath()
    return path
}

private func mirrored(_ points: [(Double, Double)]) -> [(Double, Double)] { points.map { (1000 - $0.0, $0.1) } }

/// The part that stands on the table and does not turn.
private enum WheelBase {
    static func draw(in c: GraphicsContext) {
        c.fill(rounded(40, [(265, 285), (735, 285), (885, 350), (900, 790), (870, 805), (130, 805), (100, 790), (115, 350)]), with: shade(0.13, 0.05, 285, 805))
        c.fill(rounded(12, [(360, 640), (640, 640), (615, 820), (385, 820)]), with: shade(0.16, 0.08, 640, 820))
        for (radius, light) in [(238.0, 0.24), (212, 0.17), (196, 0.23), (165, 0.12)] {
            c.fill(circle(500, 475, radius), with: shade(light + 0.05, light - 0.04, 475 - radius, 475 + radius))
        }
        c.draw(Text("TMX").font(.system(size: 46, weight: .black)).italic().foregroundColor(Color(white: 0.75)), at: CGPoint(x: 240, y: 735))
        c.draw(Text("FORCE FEEDBACK").font(.system(size: 12, weight: .medium)).foregroundColor(Color(white: 0.6)), at: CGPoint(x: 240, y: 765))
    }
}

/// Everything that turns.
private enum WheelRim {
    private static let outer = 494.0, inner = 402.0

    // Seams between the smooth and the dimpled leather, in degrees from the right, clockwise.
    private static let seams = (upper: -45.0, lower: 32.0)

    private static let upperPaddle: [(Double, Double)] = [(222, 218), (266, 236), (212, 440), (122, 440), (140, 365)]
    private static let lowerPaddle: [(Double, Double)] = [(128, 560), (208, 560), (234, 655), (210, 690), (168, 660)]
    private static let upperPod: [(Double, Double)] = [(214, 392), (232, 352), (345, 340), (385, 358), (388, 440), (240, 455)]
    private static let lowerPod: [(Double, Double)] = [(232, 550), (400, 550), (400, 632), (285, 650), (240, 632)]

    static func draw(in c: GraphicsContext) {
        for side in [false, true] {
            let points = { (p: [(Double, Double)]) in side ? mirrored(p) : p }
            for paddle in [upperPaddle, lowerPaddle] { drawPaddle(rounded(16, points(paddle)), in: c) }
            for pod in [upperPod, lowerPod] {
                c.fill(rounded(30, points(pod)), with: shade(0.20, 0.13, 340, 650))
                c.stroke(rounded(30, points(pod)), with: .color(Color(white: 0.32)), lineWidth: 2)
            }
        }
        drawSpokes(in: c)
        drawRing(in: c)
        drawPlate(in: c)
        drawButtons(in: c)
    }

    private static func drawPaddle(_ blade: Path, in c: GraphicsContext) {
        c.fill(blade, with: shade(0.30, 0.17, 218, 690))
        var brushed = c
        brushed.clip(to: blade)
        for y in stride(from: 216.0, to: 692, by: 5) {
            var line = Path()
            line.move(to: CGPoint(x: 110, y: y + 14))
            line.addLine(to: CGPoint(x: 890, y: y - 14))
            brushed.stroke(line, with: .color(.white.opacity(0.05)), lineWidth: 1.5)
        }
        c.stroke(blade, with: .color(Color(white: 0.38)), lineWidth: 2)
    }

    private static func drawRing(in c: GraphicsContext) {
        // Leather around a tube: bright along its middle, dark towards both edges.
        let tube = { (light: Double) in
            GraphicsContext.Shading.radialGradient(
                Gradient(stops: [.init(color: Color(white: 0.06), location: 0), .init(color: Color(white: light * 0.75), location: 0.25),
                                 .init(color: Color(white: light), location: 0.55), .init(color: Color(white: light * 0.6), location: 0.82),
                                 .init(color: Color(white: 0.05), location: 1)]),
                center: middle, startRadius: inner, endRadius: outer)
        }
        let band = { (from: Double, to: Double) in
            var path = Path()
            path.addArc(center: middle, radius: (inner + outer) / 2, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
            return path.strokedPath(StrokeStyle(lineWidth: outer - inner))
        }
        c.fill(band(0, 360), with: tube(0.23))
        for turn in [0.0, 180] {
            let ends = turn == 0 ? (seams.upper, seams.lower) : (180 - seams.lower, 180 - seams.upper)
            c.fill(band(ends.0, ends.1), with: tube(0.32))
            drawDimples(from: ends.0 + 2, to: ends.1 - 2, in: c)
            for angle in [ends.0, ends.1] {
                var seam = c
                seam.translateBy(x: middle.x, y: middle.y)
                seam.rotate(by: .degrees(angle))
                seam.fill(Path(CGRect(x: inner + 2, y: -2.5, width: outer - inner - 4, height: 5)), with: .color(Color(white: 0.04)))
            }
        }
        // Light from above.
        var shine = Path()
        shine.addArc(center: middle, radius: 462, startAngle: .degrees(-128), endAngle: .degrees(-52), clockwise: false)
        var soft = c
        soft.addFilter(.blur(radius: 9))
        soft.stroke(shine, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 16, lineCap: .round))
    }

    private static func drawDimples(from: Double, to: Double, in c: GraphicsContext) {
        var dimples = Path()
        for (row, radius) in stride(from: inner + 13, to: outer - 8, by: 9).enumerated() {
            let step = 11 / radius * 180 / .pi
            for angle in stride(from: from + (row % 2 == 0 ? 0 : step / 2), to: to, by: step) {
                let a = angle * .pi / 180
                dimples.addPath(circle(middle.x + cos(a) * radius, middle.y + sin(a) * radius, 1.9))
            }
        }
        c.fill(dimples, with: .color(.black.opacity(0.55)))
    }

    private static func drawSpokes(in c: GraphicsContext) {
        // The grips reach in to the plate, thicker where the thumbs rest.
        var grip = Path()
        grip.move(to: CGPoint(x: 84, y: 340))
        grip.addQuadCurve(to: CGPoint(x: 232, y: 442), control: CGPoint(x: 138, y: 440))
        grip.addLine(to: CGPoint(x: 232, y: 557))
        grip.addQuadCurve(to: CGPoint(x: 84, y: 650), control: CGPoint(x: 142, y: 560))
        grip.closeSubpath()
        for side in [false, true] {
            let shape = side ? grip.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1000, ty: 0)) : grip
            c.fill(shape, with: shade(0.33, 0.17, 390, 610))
        }
        var bottom = Path()
        bottom.move(to: CGPoint(x: 408, y: 740))
        bottom.addQuadCurve(to: CGPoint(x: 356, y: 922), control: CGPoint(x: 408, y: 866))
        bottom.addLine(to: CGPoint(x: 644, y: 922))
        bottom.addQuadCurve(to: CGPoint(x: 592, y: 740), control: CGPoint(x: 592, y: 866))
        bottom.closeSubpath()
        c.fill(bottom, with: shade(0.13, 0.22, 740, 896))
    }

    private static func drawPlate(in c: GraphicsContext) {
        let left: [(Double, Double)] = [(222, 440), (352, 418), (396, 356)]
        let leftBack: [(Double, Double)] = [(408, 752), (418, 650), (372, 572), (222, 556)]
        let plate = rounded(22, left + mirrored(left).reversed() + mirrored(leftBack).reversed() + leftBack)
        var shadowed = c
        shadowed.addFilter(.shadow(color: .black.opacity(0.6), radius: 10, y: 5))
        shadowed.fill(plate, with: shade(0.27, 0.18, 356, 752))
        c.stroke(plate, with: .color(Color(white: 0.36)), lineWidth: 2)

        for (x, y) in [(500.0, 400.0), (415, 450), (585, 450), (415, 547), (585, 547), (500, 597)] {
            c.fill(circle(x, y, 14), with: shade(0.05, 0.16, y - 14, y + 14))
            c.fill(circle(x, y, 5), with: .color(.black))
        }
        c.fill(circle(500, 500, 70), with: .color(Color(white: 0.03)))
        c.stroke(circle(500, 500, 62), with: .color(Color(white: 0.85)), lineWidth: 3)
        c.draw(Text("TMX").font(.system(size: 36, weight: .black)).italic().foregroundColor(.white), at: middle)

        let label = rounded(4, [(403, 744), (597, 744), (593, 780), (407, 780)])
        c.fill(label, with: .linearGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.93), Color(white: 0.6)]),
                                            startPoint: CGPoint(x: 406, y: 752), endPoint: CGPoint(x: 594, y: 784)))
    }

    /// The coloured buttons, by their place in the settings file.
    private static let colored: [(control: Int, name: String, x: Double, y: Double, color: Color)] = [
        (9, "Y", 261, 392, Color(red: 0.97, green: 0.78, blue: 0.13)), (2, "X", 335, 386, Color(red: 0.36, green: 0.68, blue: 0.90)),
        (4, "A", 665, 386, Color(red: 0.13, green: 0.66, blue: 0.38)), (8, "B", 739, 392, Color(red: 0.86, green: 0.13, blue: 0.16)),
    ]

    private static func drawButtons(in c: GraphicsContext) {
        for b in colored {
            c.fill(circle(b.x, b.y, 24), with: .color(.black))
            c.fill(circle(b.x, b.y, 19), with: .radialGradient(Gradient(colors: [b.color, b.color.opacity(0.75)]), center: CGPoint(x: b.x - 5, y: b.y - 7),
                                                              startRadius: 2, endRadius: 24))
            c.draw(Text(b.name).font(.system(size: 17, weight: .bold)).foregroundColor(.white), at: CGPoint(x: b.x, y: b.y - 34))
        }
        for x in [279.0, 356, 644, 721] {
            c.fill(circle(x, 604, 25), with: .color(.black))
            c.fill(circle(x, 604, 18), with: shade(0.30, 0.10, 586, 622))
            c.stroke(circle(x, 604, 18), with: .color(Color(white: 0.4)), lineWidth: 1.5)
        }
        for (name, x) in [("LB", 318.0), ("RB", 682)] {
            c.draw(Text(name).font(.system(size: 16, weight: .bold)).foregroundColor(.white), at: CGPoint(x: x, y: 632))
        }
        for x in [464.0, 534] {
            c.fill(circle(x, 680, 17), with: .color(Color(white: 0.04)))
            c.stroke(circle(x, 680, 17), with: .color(Color(white: 0.35)), lineWidth: 1.5)
        }
        for y in [674.0, 680, 686] { c.fill(Path(CGRect(x: 527, y: y - 1.2, width: 14, height: 2.4)), with: .color(.white)) }
        c.stroke(Path(CGRect(x: 456, y: 673, width: 9, height: 8)), with: .color(.white), lineWidth: 2)
        c.stroke(Path(CGRect(x: 463, y: 680, width: 9, height: 8)), with: .color(.white), lineWidth: 2)

        c.fill(circle(356, 492, 41), with: .color(Color(white: 0.05)))
        for i in 0..<4 { c.fill(padArm(i), with: shade(0.27, 0.16, 455, 530)) }
        c.fill(Path(CGRect(x: 344, y: 480, width: 24, height: 24)), with: .color(Color(white: 0.2)))
    }

    /// One arm of the d-pad: up, right, down, left.
    private static func padArm(_ i: Int) -> Path {
        Path(roundedRect: CGRect(x: -12, y: -37, width: 24, height: 27), cornerRadius: 4)
            .applying(CGAffineTransform(translationX: 356, y: 492).rotated(by: Double(i) * .pi / 2))
    }

    static func drawPressed(_ input: WheelInput, in c: GraphicsContext) {
        var glow = c
        glow.addFilter(.shadow(color: .white.opacity(0.9), radius: 14))
        for b in colored where input.isPressed(b.control) {
            glow.fill(circle(b.x, b.y, 24), with: .color(b.color))
            glow.stroke(circle(b.x, b.y, 24), with: .color(.white), lineWidth: 5)
        }
        for i in 0..<4 where input.isPressed(13 + i) { glow.fill(padArm(i), with: .color(.white)) }
        for (control, side) in [(0, false), (1, true)] where input.isPressed(control) {
            for paddle in [upperPaddle, lowerPaddle] {
                let blade = rounded(16, side ? mirrored(paddle) : paddle)
                c.stroke(blade, with: .color(.orange), lineWidth: 7)
            }
        }
    }
}
