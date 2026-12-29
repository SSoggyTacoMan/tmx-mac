import SceneKit

/// The app's icon: the 3D model of the wheel on blue, straight from the front. Needs a graphics chip, so it is drawn into app/icon.png and not on every build.
enum AppIcon {
    static func draw() -> CGImage {
        let wheel = photograph()
        let g = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.interpolationQuality = .high
        g.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
        g.clip()
        let blue = [CGColor(srgbRed: 0.27, green: 0.63, blue: 1, alpha: 1), CGColor(srgbRed: 0.03, green: 0.28, blue: 0.82, alpha: 1)]
        g.drawLinearGradient(CGGradient(colorsSpace: nil, colors: blue as CFArray, locations: nil)!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
        g.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: CGColor(srgbRed: 0, green: 0, blue: 0.1, alpha: 0.5))
        g.draw(wheel, in: CGRect(x: 144, y: 148, width: 736, height: 736))
        return g.makeImage()!
    }

    /// Brighter than in the app, with light from behind along the edges: in the Dock, black on black is only a blot.
    private static func photograph() -> CGImage {
        let model = WheelModel(.tmx, forIcon: true), renderer = SCNRenderer(device: WheelTextures.device, options: nil)
        model.show(degrees: 0, input: nil)
        model.scene.lightingEnvironment.intensity = 5
        for (x, y, power) in [(0.0, 3.0, 1800.0), (-3, 1, 1100), (3, 1, 1100)] {
            let light = SCNLight(), node = SCNNode()
            (light.type, light.intensity) = (.directional, power)
            node.light = light
            node.position = SCNVector3(x, y, -1.4)
            node.look(at: SCNVector3Zero)
            model.scene.rootNode.addChildNode(node)
        }
        (renderer.scene, renderer.pointOfView) = (model.scene, model.camera)
        SCNTransaction.flush()
        // The first picture is taken before the light of the room has arrived.
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 256, height: 256), antialiasingMode: .none)
        return renderer.snapshot(atTime: 1, with: CGSize(width: 2048, height: 2048), antialiasingMode: .multisampling4X).cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }
}
