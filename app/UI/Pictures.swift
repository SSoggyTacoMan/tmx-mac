import SceneKit
import ScreenCaptureKit
import SwiftUI

/// Draws the icon, and photographs every page with made-up values, for the README and for looking at a change.
@MainActor
enum Pictures {
    /// The icon in the repository, app/icon.png. Needs a real graphics chip, so it is not part of a normal build.
    static func icon(to file: URL) throws {
        let model = WheelModel(.tmx, showsBase: false, showsMarks: false), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        model.show(degrees: 0, input: nil)
        renderer.scene = model.scene
        renderer.pointOfView = model.camera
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
        app.setActivationPolicy(.accessory) // somebody may be working at this Mac
        lookActive()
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

    /// Windows in the background are drawn dimmed. In this process, and only here, every window says that it is the active one,
    /// so that none has to become it and take the keyboard away from what the user is doing.
    private static func lookActive() {
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        let questions: [(AnyClass, [String])] = [
            (NSWindow.self, ["isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance", "_hasKeyAppearance", "_hasMainAppearance", "_isKeyWindow",
                             "_hasActiveAppearance", "_hasActiveAppearanceIgnoringKeyFocus", "_hasActiveControls"]),
            (NSApplication.self, ["isActive", "_isActiveApp"]),
        ]
        for (type, names) in questions {
            for name in names { // those that a version of macOS does not have are skipped
                if let method = class_getInstanceMethod(type, NSSelectorFromString(name)) { method_setImplementation(method, imp_implementationWithBlock(yes)) }
            }
        }
        // 3D views stop drawing in a window that others cover.
        let visible: @convention(block) (AnyObject) -> UInt = { _ in NSWindow.OcclusionState.visible.rawValue }
        if let method = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.occlusionState)) { method_setImplementation(method, imp_implementationWithBlock(visible)) }
    }

    private static func models(in view: NSView?) -> [ModelNSView] {
        guard let view else { return [] }
        return (view as? ModelNSView).map { [$0] } ?? view.subviews.flatMap(models)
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

        // Held here, or each would be made anew for every picture.
        var held: [ModelKit] = []
        for name in [Models.Name.wheel(.tmx), .wheel(.t150), .pedals(.both), .pedals(.brake), .pedals(.gas)] { held.append(await Models.get(name)) }
        defer { withExtendedLifetime(held) {} }

        func take(_ view: some View, _ name: String, _ size: CGSize, dark: Bool = false, bar: Bool = true, sheet: Bool = false) async throws {
            let host = NSHostingController(rootView: view.environment(\.controlActiveState, .key))
            host.sceneBridgingOptions = bar ? [.toolbars, .title] : []
            let window = NSWindow(contentViewController: host)
            window.styleMask = bar ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless]
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            if !bar { (window.isOpaque, window.backgroundColor) = (false, .clear) }
            window.setContentSize(size)
            window.center()
            window.orderBack(nil) // behind everything else, but on the screen: macOS photographs nothing outside of it
            window.toolbarStyle = .unified
            try await Task.sleep(for: .seconds(1.2))
            // A window made by hand does not get its title from the page.
            if bar { window.title = model.page == .games ? model.selected?.name ?? "Games" : model.page == .wheel ? model.wheelTitle : model.page.rawValue }
            window.makeFirstResponder(nil)
            try await Task.sleep(for: .seconds(0.3))
            // Draw the models once more, now that everything is in its place.
            for model in models(in: (window.attachedSheet ?? window).contentView) where !model.redraw() { print("A model is missing in \(name).") }
            try await Task.sleep(for: .seconds(0.3))
            let content = try await SCShareableContent.currentProcess
            let wanted = sheet ? window.attachedSheet ?? window : window
            guard let own = content.windows.first(where: { $0.windowID == CGWindowID(wanted.windowNumber) }) else { throw CocoaError(.featureUnsupported) }
            let filter = SCContentFilter(desktopIndependentWindow: own), settings = SCStreamConfiguration()
            (settings.width, settings.height) = (Int(filter.contentRect.width) * 2, Int(filter.contentRect.height) * 2)
            settings.showsCursor = false
            // With a sheet, both windows end up in the picture. Take it at full size and cut the sheet out.
            let whole = window.frame.union(wanted.frame)
            if sheet { (settings.width, settings.height) = (Int(whole.width) * 2, Int(whole.height) * 2) }
            var image: CGImage?
            for attempt in 1...3 where image == nil { // now and then the system says no for no reason
                do { image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) } catch {
                    if attempt == 3 { throw error }
                    try await Task.sleep(for: .seconds(1))
                }
            }
            guard var image else { return }
            if sheet {
                let f = wanted.frame
                image = image.cropping(to: CGRect(x: (f.minX - whole.minX) * 2, y: (whole.maxY - f.maxY) * 2, width: f.width * 2, height: f.height * 2)) ?? image
            }
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
            if let open = window.attachedSheet { window.endSheet(open) }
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
        let calibration = model.state.calibration
        model.state.calibration = Calibration(kind: .t150)
        try await take(MainView(model: model), "wheel-t150", size)
        model.page = .buttons
        try await take(MainView(model: model), "buttons-t150", size)
        model.state.calibration = calibration
        model.path = []
        model.page = .games
        try await take(MainView(model: model), "games-dark", size, dark: true)
        try await take(GeneralSettings(model: model).formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)), "settings", CGSize(width: 520, height: 280), bar: false)
        let panel = RoundedRectangle(cornerRadius: 28, style: .continuous)
        func menu(_ name: String, dark: Bool = false) async throws {
            let view = MenuBarPanel(model: model).fixedSize().background(Color(nsColor: .windowBackgroundColor), in: panel)
            try await take(view, name, NSHostingController(rootView: view).view.fittingSize, dark: dark, bar: false)
        }
        try await menu("menu-bar")
        try await menu("menu-bar-dark", dark: true)
        let played = model.active
        (model.active, model.mode, model.wheel.input, model.forcesPaused, model.steamRuns) = (model.library.first { $0.route == .keys }, .powerOn, nil, true, true)
        try await menu("menu-bar-asleep")
        (model.active, model.mode, model.wheel.input, model.forcesPaused, model.steamRuns) = (played, .joystick, WheelInput(), false, false)

        // The assistant and the calibration, as they look inside their sheets.
        func sheet(_ name: String, dark: Bool = false) async throws { try await take(MainView(model: model), name, size, dark: dark, sheet: true) }
        var raw = tmx_input()
        (raw.steering, raw.gas, raw.brake, raw.clutch, raw.hat) = (32768 + 200, 1010, 1023, 1023, -1)
        var calibrator = Calibrator(old: Calibration(), rotation: 900)
        model.wheel.input = WheelInput(raw)
        (model.setup, model.calibrator) = (.calibrate, calibrator)
        try await sheet("calibrate-centre")
        calibrator.setCentre(raw)
        var turning = calibrator
        raw.steering = UInt16(32768 - 5000)
        turning.feed(raw, at: 0)
        raw.steering = UInt16(32768 + 2600)
        turning.feed(raw, at: 0.1)
        model.wheel.input = WheelInput(raw)
        model.calibrator = turning
        try await sheet("calibrate-turn")
        raw.steering = 32768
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
