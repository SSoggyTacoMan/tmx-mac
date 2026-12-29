import AppKit

/// The app's icon: a wheel in a few plain layers of glass, as macOS 26 draws its own. The four colours are the buttons of a TMX.
/// It has none of the maker's marks, because this app is not theirs.
enum AppIcon {
    private static let middle = CGPoint(x: 512, y: 512)

    static func draw() -> CGImage {
        let g = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
        layer(g, tile, [gray(0.155), gray(0.065)], edge: 0.18, shadow: 0)
        layer(g, spokes, [gray(0.54), gray(0.36)], edge: 0.45, shadow: 0.35)
        let rim = CGMutablePath()
        rim.addPath(circle(0, 0, 322))
        rim.addPath(circle(0, 0, 242))
        layer(g, rim, [gray(0.96), gray(0.66)], edge: 0.75, shadow: 0.45)
        layer(g, circle(0, 2, 62), [gray(0.16), gray(0.07)], edge: 0.6, shadow: 0.35)
        let buttons: [(x: Double, y: Double, top: CGColor, bottom: CGColor)] = [
            (-186, -4, color(1, 0.84, 0.25), color(0.95, 0.68, 0.05)), (-109, 2, color(0.45, 0.78, 1), color(0.12, 0.52, 0.96)),
            (109, 2, color(0.40, 0.90, 0.50), color(0.12, 0.70, 0.32)), (186, -4, color(1, 0.45, 0.42), color(0.90, 0.16, 0.16)),
        ]
        for b in buttons { layer(g, circle(b.x, b.y, 33), [b.top, b.bottom], edge: 0.6, shadow: 0.3) }
        return g.makeImage()!
    }

    /// The plate in the middle with its three spokes. The rim covers their ends.
    private static var spokes: CGPath {
        let path = CGMutablePath(), right: [(Double, Double)] = [(56, 104), (170, 48), (226, 40), (150, -46), (84, -70), (60, -200), (70, -236)]
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: middle.x + x, y: middle.y + y) }
        func bend(_ i: Int, _ side: Double) -> CGPoint { at(right[i].0 * side, right[i].1) }
        path.move(to: at(-262, 78))
        path.addCurve(to: at(-118, 72), control1: bend(2, -1), control2: bend(1, -1))
        path.addCurve(to: at(118, 72), control1: bend(0, -1), control2: bend(0, 1))
        path.addCurve(to: at(262, 78), control1: bend(1, 1), control2: bend(2, 1))
        path.addLine(to: at(262, -82))
        path.addCurve(to: at(66, -160), control1: bend(3, 1), control2: bend(4, 1))
        path.addCurve(to: at(96, -262), control1: bend(5, 1), control2: bend(6, 1))
        path.addLine(to: at(-96, -262))
        path.addCurve(to: at(-66, -160), control1: bend(6, -1), control2: bend(5, -1))
        path.addCurve(to: at(-262, -82), control1: bend(4, -1), control2: bend(3, -1))
        path.closeSubpath()
        return path.intersection(circle(0, 0, 262))
    }

    /// One layer: its shadow, its body, and light along the edge that is strongest at the top.
    private static func layer(_ g: CGContext, _ path: CGPath, _ colors: [CGColor], edge: Double, shadow: Double) {
        let box = path.boundingBox
        func fill(_ colors: [CGColor], _ places: [CGFloat]) {
            g.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: places)!, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY), options: [])
        }
        g.saveGState()
        if shadow > 0 { g.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: gray(0, shadow)) }
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        g.addPath(path)
        g.clip(using: .evenOdd)
        fill(colors, [0, 1])
        g.endTransparencyLayer()
        g.restoreGState()

        g.saveGState()
        g.addPath(path)
        g.clip(using: .evenOdd)
        g.addPath(path)
        g.setLineWidth(7)
        g.replacePathWithStrokedPath()
        g.clip()
        fill([gray(1, edge), gray(1, edge * 0.12), gray(1, edge * 0.35)], [0, 0.55, 1])
        g.restoreGState()
    }

    private static func circle(_ x: Double, _ y: Double, _ radius: Double) -> CGPath {
        CGPath(ellipseIn: CGRect(x: middle.x + x - radius, y: middle.y + y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }
    private static func color(_ r: Double, _ g: Double, _ b: Double, _ alpha: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    private static func gray(_ white: Double, _ alpha: Double = 1) -> CGColor { color(white, white, white, alpha) }
}
