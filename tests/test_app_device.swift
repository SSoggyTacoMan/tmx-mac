// Tests for the parts of the app that drive the wheel, keep files and run programs.
// The wheel is tests/fake_hid.c and the home folder is a throwaway one, so nothing real is touched:
// no USB device, no settings of the user. No keys are pressed, no game is started, nothing is downloaded.
import AppKit

func fake(_ what: String) -> Int { Int(fake_get(what, -1)) }
func setFake(_ what: String, _ value: Int) { _ = fake_get(what, Int32(value)) }

/// Lets timers and the main queue run until something is true.
@MainActor @discardableResult func wait(_ seconds: Double = 4, until done: () -> Bool) -> Bool {
    let end = Date() + seconds
    while !done() && Date() < end { RunLoop.main.run(until: Date() + 0.02) }
    return done()
}

let testHome = FileManager.default.homeDirectoryForCurrentUser

/// A live model that presses no keys, whatever game this Mac has in front.
@MainActor func quietModel() -> Model { Model(sendKey: { _, _ in }) }

/// The wheel reader, the files and the timers of the real, running model.
@MainActor func testLiveModel() throws {
    let support = Model.support
    check(support.path.hasPrefix(testHome.path))
    setFake("control", 1) // full right, gas, right paddle, d-pad right
    let model = quietModel()
    check(ProcessInfo.processInfo.environment["TMXFFB_SETTINGS"] == nil)
    equal(model.setup, .welcome)
    check(wait { model.wheel.input?.steering == 1 }, "the reader sees the wheel")
    equal(model.wheel.input?.gas, 1)
    check(model.wheel.input?.isPressed(1) == true)

    setFake("present", 0)
    check(wait { model.wheel.input == nil }, "unplugged")
    setFake("control", 0)
    setFake("present", 1)
    check(wait { model.wheel.input != nil }, "plugged in again")

    // A change is saved by itself, a moment later.
    model.state.feel = Feel(rotation: 540, strength: 40)
    let panel = support.appendingPathComponent("panel.json")
    check(wait { FileManager.default.fileExists(atPath: panel.path) })
    model.saveNow() // nothing left to save
    let ini = try String(contentsOf: support.appendingPathComponent("settings.ini"), encoding: .utf8)
    check(ini.contains("540"), ini)
    let windows = try String(contentsOf: support.appendingPathComponent("windows.conf"), encoding: .utf8)
    check(windows.contains("-r 540") && windows.contains("-s 2000"), windows)

    // And read again at the next start, from the panel's file, or without one from the plugin's.
    equal(quietModel().state.feel, Feel(rotation: 540, strength: 40))
    try FileManager.default.removeItem(at: panel)
    equal(quietModel().state.feel.rotation, 540)
}

@MainActor func testMotorOnTheFakeWheel() {
    let motor = Motor()
    var result: String? = "not called"
    func finished() -> Bool { result != "not called" }

    motor.prepare(rotation: 540) { result = $0 }
    check(wait(until: finished))
    equal(result, nil)
    equal(fake("rotation"), 540 * 0xffff / 1080)

    motor.hold(Motor.centring(50), rotation: 900)
    check(wait { fake("spring") > 0 }, "centring reaches the wheel")
    check(fake("spring") <= 30)

    // A test pauses what is held, and it comes back afterwards.
    result = "not called"
    motor.run(.left, rotation: 900) { result = $0 }
    check(wait { fake("level") != 0 }, "the test turns the wheel")
    check(wait(until: finished))
    equal(result, nil)
    check(wait { fake("spring") > 0 }, "centring is back")

    motor.hold(nil, rotation: 900)
    check(wait { fake("session") == 0 && fake("level") == 0 }, "everything is let go")

    result = "not called"
    let start = Date()
    motor.run(.heavy, rotation: 900) { result = $0 }
    wait(0.3) { false }
    motor.stopTest()
    check(wait(until: finished))
    check(Date().timeIntervalSince(start) < 4, "stopped early")

    setFake("present", 0)
    result = "not called"
    motor.prepare(rotation: 900) { result = $0 }
    check(wait(until: finished))
    equal(result, Motor.unavailable)
    setFake("present", 1)

    equal(fake("bad"), 0) // every packet was one the safety list allows
}

@MainActor func testModelDrivesTheWheel() {
    let model = quietModel()
    model.endSetup()
    model.keyboardAllowed = false
    wait { model.wheel.input != nil }

    // A game that is not ours and sends no forces: the app centres the wheel for it.
    // Nothing may run the main loop between setting mode and what follows, or the real Mac is looked at again.
    let game = GameEntry(id: "added-x", name: "Mine", route: .mac)
    model.mode = .joystick
    model.state.centring = 40
    model.active = game
    check(wait { fake("spring") > 0 }, "centring for the game")
    model.active = nil
    check(wait { fake("session") == 0 })

    model.test(.right)
    equal(model.runningTest, .right)
    model.test(.left) // one at a time
    equal(model.runningTest, .right)
    model.stopTest()
    check(wait { model.runningTest == nil })
    equal(model.message, nil)

    model.loosen()
    check(model.busy != nil)
    check(wait { model.busy == nil })

    model.testMotorInSetup()
    check(wait(10) { model.triedMotor })
    equal(model.feltMotor, nil) // the question follows

    model.startCalibration()
    check(wait { model.calibrator != nil })
    model.setCentre()
    equal(model.calibrator?.step, .turn)
    wait(0.1) { false }
    setFake("present", 0)
    check(wait { model.calibrator == nil }, "unplugged while calibrating")
    check(model.calibrationProblem?.contains("disconnected") == true)

    model.testMotorInSetup()
    check(wait(10) { model.triedMotor })
    equal(model.feltMotor, false)
    model.startCalibration()
    check(wait(10) { model.busy == nil })
    equal(model.calibrationProblem, Motor.unavailable)
    setFake("present", 1)

    // Running a program of the app. Outside an app there is none to run, which is reported.
    if !FileManager.default.fileExists(atPath: Model.resources.appendingPathComponent("install.sh").path) {
        model.install("agent", title: "Turning On")
        equal(model.busy, "Turning On")
        model.install("agent", title: "Twice") // one at a time
        equal(model.busy, "Turning On")
        check(wait { model.busy == nil })
        check(model.message?.isEmpty == false)
    }

    model.shutDown()
    check(wait { fake("session") == 0 && fake("level") == 0 })
    equal(fake("bad"), 0)
}

@MainActor func testModelLibrary() {
    let model = Model(live: false)
    let app = URL(fileURLWithPath: "/nowhere/My Game.app")
    check(!model.add([URL(fileURLWithPath: "/nowhere/notes.txt")]))
    check(model.add([app]))
    check(model.add([app])) // taken once
    equal(model.state.added.map(\.name), ["My Game"])
    let game = model.library.first { $0.path == app.path }
    check(game != nil)
    guard let game else { return }

    model.open(game)
    equal(model.page, .games)
    equal(model.selected, game)

    check(!model.keysAreOn)
    model.active = game
    check(model.keysAreOn) // it knows no wheels
    model.adjust { $0.strength = 20 }
    equal(model.state.feel.strength, 20)
    model.state.games[game.id] = Feel(rotation: 360, strength: 10)
    model.adjust { $0.strength = 30 }
    equal(model.feel, Feel(rotation: 360, strength: 30))
    equal(model.state.feel.strength, 20) // the game has its own

    model.play(GameEntry(id: "none", name: "None", route: .keys)) // nothing to open
    equal(model.active?.id, "none")

    model.forget(game)
    check(model.state.added.isEmpty && model.state.games[game.id] == nil && model.selected == nil)

    model.stopCalibration(because: "why")
    equal(model.calibrationProblem, "why")
}

@MainActor func testArtwork() throws {
    check(Artwork.steam.path.hasPrefix(testHome.path))
    check(Artwork.address(227300, .cover).absoluteString.hasSuffix("/227300/library_600x900.jpg"))
    check(Artwork.local(1, .cover) == nil && Artwork.blurred(1) == nil)

    let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let data = picture.representation(using: .png, properties: [:])!

    // Where Steam keeps them, old and new, and the app's own copy of a download.
    for (id, folder) in [(2, ""), (3, "0a1b")] {
        let cache = Artwork.steam.appendingPathComponent("appcache/librarycache/\(id)/\(folder)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try data.write(to: cache.appendingPathComponent(Artwork.Kind.hero.rawValue))
        check(Artwork.local(id, .hero) != nil, "game \(id)")
    }
    Artwork.keep(data, 4, .hero)
    check(Artwork.local(4, .hero) != nil)
    let soft = Artwork.blurred(4)
    equal(soft?.size.width, 320)
    check(Artwork.blurred(4) === soft) // kept
}
