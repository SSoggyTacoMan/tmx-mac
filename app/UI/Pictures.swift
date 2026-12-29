import SceneKit
import ScreenCaptureKit
import SwiftUI

/// Draws the icon, and photographs every page with made-up values, for the README and for looking at a change.
@MainActor
enum Pictures {
    /// The icon in the repository, app/icon.png. Needs a real graphics chip, so it is not part of a normal build.
    static func icon(to file: URL) throws {
        let model = WheelModel(showsBase: false, showsMarks: false), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        model.show(degrees: 0, input: nil)
        renderer.scene = model.scene
        renderer.pointOfView = model.scene.rootNode.childNode(withName: "camera", recursively: false)
        let wheel = renderer.snapshot(atTime: 0, with: CGSize(width: 2048, height: 2048), antialiasingMode: .multisampling4X)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        let shape = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(white: 0.84, alpha: 1), ending: NSColor(white: 0.99, alpha: 1))!.draw(in: shape, angle: 90)
        let shadow = NSShadow()
        (shadow.shadowColor, shadow.shadowBlurRadius, shadow.shadowOffset) = (NSColor(white: 0, alpha: 0.35), 22, CGSize(width: 0, height: -10))
        shadow.set()
        wheel.draw(in: CGRect(x: 152, y: 152, width: 720, height: 720))
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }

    static func pages(into folder: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task {
            do {
                if #available(macOS 14.4, *) { try await photograph(into: folder) } else { print("This needs macOS 14.4.") }
                exit(0)
            } catch {
                print("No pictures: \(error.localizedDescription)")
                exit(1)
            }
        }
        app.run()
    }

    private static func example() async -> Model {
        let model = Model(live: false)
        var input = WheelInput()
        (input.steering, input.gas, input.brake, input.buttons, input.hat) = (0.04, 0.65, 0.12, 0b1_0010, 2)
        model.wheel.input = input
        (model.mode, model.autoSwitch, model.service, model.keyboardAllowed) = (.joystick, true, true, true)
        model.state.calibration.buttons = ["leftOuter": 6, "leftInner": 5]
        model.state.guideDone = true
        model.pretend(installed: ["Euro Truck Simulator 2", "American Truck Simulator", "DiRT Rally", "SnowRunner", "F1 2017", "GRID Autosport"])
        model.places = [SetupPlace(kind: "ets2", name: "Euro Truck Simulator 2", path: "a", installed: true),
                        SetupPlace(kind: "crossover", name: "Racing Games", path: "b", installed: true),
                        SetupPlace(kind: "prefix", name: "Rally", path: "c", installed: false)]
        model.filter = .wheel
        model.active = model.library.first
        model.state.games["steam-227300"] = Feel(rotation: 900, strength: 80)
        for id in model.library.compactMap(\.steam) {
            for kind in [Artwork.Kind.cover, .hero] where Artwork.local(id, kind) == nil { _ = await Artwork.download(id, kind) }
        }
        return model
    }

    /// Asks only for this program's own windows, which needs no permission.
    @available(macOS 14.4, *)
    private static func photograph(into folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = await example()
        if let icon = NSImage(contentsOfFile: "app/icon.png") { NSApp.applicationIconImage = icon }

        _ = await WheelModel.shared.value

        /// The menu bar panel has no title bar, and such windows normally cannot be active.
        final class Panel: NSWindow { override var canBecomeKey: Bool { true } }

        func take(_ view: some View, _ name: String, _ size: CGSize, dark: Bool = false, bar: Bool = true) async throws {
            let host = NSHostingController(rootView: view)
            host.sceneBridgingOptions = bar ? [.toolbars, .title] : []
            let window = Panel(contentViewController: host)
            window.styleMask = bar ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless]
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            if !bar { window.backgroundColor = .windowBackgroundColor }
            window.setContentSize(size)
            window.center()
            window.makeKeyAndOrderFront(nil)
            window.toolbarStyle = .unified
            NSApp.activate(ignoringOtherApps: true)
            try await Task.sleep(for: .seconds(1.2))
            // A window made by hand does not get its title from the page.
            if bar { window.title = model.page == .games ? model.selected?.name ?? "Games" : model.page.rawValue }
            window.makeFirstResponder(nil)
            try await Task.sleep(for: .seconds(0.3))
            let content = try await SCShareableContent.currentProcess
            guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { throw CocoaError(.featureUnsupported) }
            let filter = SCContentFilter(desktopIndependentWindow: own), settings = SCStreamConfiguration()
            (settings.width, settings.height) = (Int(filter.contentRect.width) * 2, Int(filter.contentRect.height) * 2)
            settings.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
            window.close()
        }

        let size = CGSize(width: 1060, height: 700)
        for page in Page.allCases {
            model.page = page
            try await take(MainView(model: model), page == .forces ? "forces" : page.rawValue.lowercased(), size)
        }
        for (name, file, dark) in [("Euro Truck Simulator 2", "game-ets2", false), ("Assetto Corsa", "game-windows", true), ("Grand Theft Auto V", "game-keys", false)] {
            if let game = model.library.first(where: { $0.name == name }) { model.open(game) }
            try await take(MainView(model: model), file, size, dark: dark)
        }
        model.page = .wheel
        try await take(MainView(model: model), "wheel-dark", size, dark: true)
        model.path = []
        model.page = .games
        try await take(MainView(model: model), "games-dark", size, dark: true)
        try await take(GeneralSettings(model: model).formStyle(.grouped), "settings", CGSize(width: 520, height: 280), bar: false)
        try await take(MenuBarPanel(model: model), "menu-bar", CGSize(width: 290, height: 330), bar: false)

        // The assistant and the calibration, as they look inside their sheets.
        func sheet(_ name: String, dark: Bool = false) async throws { try await take(SetupAssistant(model: model), name, CGSize(width: 580, height: 620), dark: dark, bar: false) }
        var raw = tmx_input()
        (raw.steering, raw.gas, raw.brake, raw.clutch, raw.hat) = (32768 + 200, 1010, 1023, 1023, -1)
        var calibrator = Calibrator(old: Calibration(), rotation: 900)
        model.wheel.input = WheelInput(raw)
        (model.setup, model.calibrator) = (.calibrate, calibrator)
        try await sheet("calibrate-centre")
        calibrator.setCentre(raw)
        calibrator.skip()
        calibrator.feed(raw, at: 0)
        raw.gas = 380
        calibrator.feed(raw, at: 0.1)
        model.wheel.input = WheelInput(raw)
        model.calibrator = calibrator
        try await sheet("calibrate-pedal")
        raw.gas = 1010
        model.wheel.input = WheelInput(raw)
        calibrator.skip()
        calibrator.skip()
        model.calibrator = calibrator
        try await sheet("calibrate-buttons", dark: true)
        calibrator.skipAllButtons()
        model.calibrator = calibrator
        try await sheet("calibrate-done")
        model.calibrator = nil
        for (step, name) in [(SetupStep.motor, "setup-motor"), (.game, "setup-games"), (.finished, "setup-done")] {
            model.setup = step
            try await sheet(name)
        }
        (model.mode, model.wheel.input, model.autoSwitch, model.steamRuns) = (.missing, nil, false, true)
        for (step, name) in [(SetupStep.welcome, "setup-welcome"), (.connect, "setup-connect")] {
            model.setup = step
            try await sheet(name)
        }
        model.setup = nil
        (model.page, model.active, model.places) = (.wheel, nil, [])
        try await take(MainView(model: model), "disconnected", size)
    }
}
