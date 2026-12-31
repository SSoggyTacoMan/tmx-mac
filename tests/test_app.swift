// Tests for the control panel's logic. Built from the app's own sources without its window; needs no Xcode and no wheel.
import Foundation
import simd

var checks = 0, failures = 0
func check(_ ok: @autoclosure () -> Bool, _ what: String = "", line: Int = #line) {
    checks += 1
    if !ok() { failures += 1; print("tests/test_app.swift:\(line): failed \(what)") }
}
func equal<T: Equatable>(_ a: T, _ b: T, line: Int = #line) { check(a == b, "\(a) is not \(b)", line: line) }

func input(steering: Double = 0, gas: Double = 0, brake: Double = 0, buttons: UInt16 = 0, hat: Int = -1) -> WheelInput {
    var i = WheelInput()
    (i.steering, i.gas, i.brake, i.buttons, i.hat) = (steering, gas, brake, buttons, hat)
    return i
}

func testInput() {
    var raw = tmx_input()
    (raw.steering, raw.gas, raw.brake, raw.clutch, raw.buttons, raw.hat) = (65535, 0, 1023, 1023, 0b10010, 2)
    let i = WheelInput(raw)
    equal(i.steering, 1)
    equal(i.gas, 1)
    equal(i.brake, 0)
    equal((0..<17).filter(i.isPressed), [1, 4, 14]) // right paddle, A, d-pad right
    check(!(0..<17).contains { WheelInput().isPressed($0) })
}

func testCatalogue() {
    let games = KnownGame.load(from: URL(fileURLWithPath: "app/games.json"))
    check(games.count > 50)
    equal(Set(games.map(\.name)).count, games.count)
    equal(Set(games.compactMap(\.steam)).count, games.compactMap(\.steam).count)
    for g in games {
        check((270...900).contains(g.rotation), g.name)
        check(g.steam != nil || g.app != nil, g.name)
        check(!g.style.isEmpty && !g.name.isEmpty, g.name)
    }
    equal(games.filter { $0.kind == .plugin }.map(\.steam), [227300, 270880])
    equal(KnownGame.load(from: URL(fileURLWithPath: "/nowhere")), [])
}

func testSteam() throws {
    let vdf = "\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"/A b\"\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"/C\"\n\t}\n}\n"
    equal(SteamLibrary.values(of: "path", in: vdf), ["/A b", "/C"])
    equal(SteamLibrary.values(of: "path", in: "\"path\" \"broken"), [])

    let home = FileManager.default.temporaryDirectory.appendingPathComponent("tmx-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let other = home.appendingPathComponent("other disk")
    for folder in [home, other] { try FileManager.default.createDirectory(at: folder.appendingPathComponent("steamapps"), withIntermediateDirectories: true) }
    try "\"path\" \"\(home.path)\"\n\"path\" \"\(other.path)\"\n".write(to: home.appendingPathComponent("steamapps/libraryfolders.vdf"), atomically: true, encoding: .utf8)
    func manifest(_ id: Int, _ name: String, _ folder: URL) throws {
        try "\"AppState\"\n{\n\t\"appid\"\t\"\(id)\"\n\t\"name\"\t\"\(name)\"\n\t\"installdir\"\t\"\(name) dir\"\n}\n"
            .write(to: folder.appendingPathComponent("steamapps/appmanifest_\(id).acf"), atomically: true, encoding: .utf8)
    }
    try manifest(1, "One", home)
    try manifest(2, "Two", other)
    try manifest(228980, "Steamworks Common Redistributables", home)
    try "rubbish".write(to: home.appendingPathComponent("steamapps/appmanifest_3.acf"), atomically: true, encoding: .utf8)
    let found = SteamLibrary.installed(steam: home).sorted { $0.id < $1.id }
    equal(found.map(\.name), ["One", "Two"]) // the first library is listed twice, but found once
    equal(found[1].path, other.path + "/steamapps/common/Two dir")
    equal(SteamLibrary.installed(steam: URL(fileURLWithPath: "/nowhere")).count, 0)
}

func testLibrary() {
    let known = [KnownGame(name: "Truck", kind: .plugin, style: "Trucks", rotation: 900, steam: 1),
                 KnownGame(name: "Rally", kind: .windows, style: "Rally", rotation: 540, steam: 2),
                 KnownGame(name: "Blocks", kind: .keys, style: "Arcade", rotation: 270, app: "Blocks.app")]
    let list = Library.entries(known: known, installed: [(1, "Truck", "/s/Truck"), (9, "Other", "/s/Other")],
                               added: [AddedApp(name: "Mine", path: "/Applications/Mine.app"), AddedApp(name: "Again", path: "/s/Truck")],
                               findApp: { "/Applications/\($0)" })
    equal(list.map(\.name), ["Truck", "Blocks", "Other", "Mine", "Rally"])
    equal(Set(list.map(\.id)).count, list.count)
    equal(list.map(\.isInstalled), [true, true, true, true, false])
    equal(list.last?.suggestedRotation, 540)
    check(list[0].contains(program: "/s/Truck/Truck.app"))
    check(list[0].contains(program: "/s/Truck"))
    check(!list[0].contains(program: "/s/Truck 2/Truck.app"))
    check(!list[4].contains(program: "/anything"))
}

func testState() throws {
    let game = GameEntry(id: "steam-2", name: "Rally", route: .windows), keys = GameEntry(id: "x", name: "Blocks", route: .keys)
    var state = PanelState()
    state.feel = Feel(rotation: 800, strength: 70)
    equal(state.feel(for: nil).rotation, 800)
    equal(state.feel(for: game).rotation, 800)
    state.games[game.id] = Feel(rotation: 540, strength: 30)
    equal(state.feel(for: game), Feel(rotation: 540, strength: 30))
    check(!state.usesKeys(game) && state.usesKeys(keys))
    state.modes = [game.id: true, keys.id: false]
    check(state.usesKeys(game) && !state.usesKeys(keys))
    equal(try JSONDecoder().decode(PanelState.self, from: JSONEncoder().encode(state)), state)

    // An older or damaged file keeps whatever can be read.
    let old = try JSONDecoder().decode(PanelState.self, from: Data(#"{"feel":{"rotation":360,"strength":50},"centring":"x","new":1}"#.utf8))
    equal(old.feel.rotation, 360)
    equal(old.centring, PanelState().centring)

    var w = WindowsForces()
    equal(w.text(for: Feel()), "# Written by TMX Control Panel\n-r 900\n-s 5000\n-F 10000,10000,10000,10000\n")
    (w.motor, w.periodic) = (100, 25)
    equal(w.text(for: Feel(rotation: 5000, strength: 250)), "# Written by TMX Control Panel\n-r 1080\n-s 10000\n-F 10000,2500,10000,10000\n")
}

func testPresets() {
    for preset in Preset.allCases {
        equal(Preset.matching(preset.config()), preset)
        let c = preset.config()
        check(max(c.spring_fast, c.damper_standstill) <= 0.6 && c.force_limit <= 0.3, preset.rawValue)
    }
    var own = Preset.balanced.config()
    own.bump_gain += 0.01
    equal(Preset.matching(own), nil)
    // Whatever is asked for, the motor code gets no more than its limits.
    for test in Motor.Test.allCases {
        for t in stride(from: 0.0, to: test.seconds, by: 0.01) {
            let c = test.command(at: t)
            check(c.spring <= 0.6 && c.damper <= 0.6 && abs(c.force) <= 0.3, test.rawValue)
        }
    }
    equal(Motor.centring(500).spring, 0.6)
    equal(Motor.centring(-1).spring, 0)
}

func testKeyPlanner() {
    let s = KeyboardSettings()
    /// The share of time a key is down over two seconds.
    func share(_ degrees: Double, _ key: Int) -> Double {
        var planner = KeyPlanner(), down = 0
        for i in 0..<1000 where planner.keys(for: input(), degrees: degrees, at: Double(i) * 0.002, s).contains(key) { down += 1 }
        return Double(down) / 1000
    }
    equal(share(0, s.left) + share(0, s.right) + share(3.9, s.right), 0)
    equal(share(120, s.right), 1)
    equal(share(-400, s.left), 1)
    equal(share(-400, s.right), 0)
    check(abs(share(62, s.right) - 0.5) < 0.05, "half way is half of the time")
    check(share(5, s.right) >= 0.14, "a small turn still does something")
    check(share(40, s.right) < share(80, s.right))

    var planner = KeyPlanner()
    func keys(_ i: WheelInput) -> Set<Int> { planner.keys(for: i, degrees: 0, at: 0, s) }
    equal(keys(input(gas: 0.12)), [])
    equal(keys(input(gas: 0.20)), [s.gas])
    equal(keys(input(gas: 0.12)), [s.gas]) // no rattling
    equal(keys(input(gas: 0.05)), [])
    equal(keys(input(brake: 1)), [s.brake])
    equal(keys(input(buttons: 0b11, hat: 0)), [12, 14, 126])
    equal(keys(input(buttons: 1 << 3)), []) // has no key
    equal(KeyboardSettings().controls.count, Int(TMX_CONTROL_COUNT))
    for key in KeyboardSettings().controls.compactMap({ $0 }) + [s.left, s.right, s.gas, s.brake] { check(KeyboardSettings.name(key) != "Nothing") }
    equal(Set(KeyboardSettings.keys.map(\.code)).count, KeyboardSettings.keys.count)
}

/// A wheel that is turned and pressed by the test, sixty times a second.
struct FakeWheel {
    var raw = tmx_input(), time = 0.0
    init() { (raw.steering, raw.gas, raw.brake, raw.clutch, raw.hat) = (32768, 1010, 1023, 1023, -1) }

    mutating func turn(_ degrees: Double, rotation: Double = 900) { raw.steering = UInt16(min(max((degrees / (rotation / 2) + 1) * 32767.5, 0), 65535)) }
    mutating func wait(_ seconds: Double, _ c: inout Calibrator) {
        for _ in 0..<Int((seconds * 60).rounded(.up)) { time += 1 / 60; c.feed(raw, at: time) }
    }
    mutating func press(_ pedal: WritableKeyPath<tmx_input, UInt16>, down to: UInt16, _ c: inout Calibrator) {
        let rest = raw[keyPath: pedal]
        for value in stride(from: Double(rest), through: Double(to), by: -30) { raw[keyPath: pedal] = UInt16(value); wait(0.01, &c) }
        raw[keyPath: pedal] = to
        wait(0.1, &c)
        raw[keyPath: pedal] = rest
        wait(0.05, &c)
    }
    mutating func push(_ button: Int, _ c: inout Calibrator) {
        raw.buttons = 1 << button
        wait(0.1, &c)
        raw.buttons = 0
        wait(0.05, &c)
    }
}

func testCalibration() throws {
    var wheel = FakeWheel(), c = Calibrator(old: Calibration(), rotation: 900)
    wheel.turn(4)
    wheel.wait(1, &c)
    equal(c.step, .centre) // waits for the user
    c.setCentre(wheel.raw)
    equal(c.step, .turn)
    check(abs(c.result.centre - 4) < 0.05)

    wheel.turn(-30); wheel.wait(0.2, &c)
    check(c.left > 0.5 && c.left < 0.6 && c.right == 0)
    wheel.turn(-80); wheel.wait(0.2, &c)
    wheel.turn(70); wheel.wait(0.2, &c)
    check(c.left == 1 && c.right == 1 && c.completed != nil && c.step == .turn)
    wheel.wait(1, &c)
    equal(c.step, .gas)

    // The wrong pedal is noticed, and does not count. A light touch does not either.
    wheel.raw.brake = 200; wheel.wait(0.1, &c)
    equal(c.problem, .wrongPedal)
    wheel.raw.brake = 1023; wheel.wait(0.1, &c)
    wheel.press(\.gas, down: 800, &c)
    equal(c.step, .gas)
    equal(c.problem, nil)
    check(c.completed == nil)
    wheel.press(\.gas, down: 60, &c)
    equal(c.result.gas, Calibration.Pedal(released: 1010, pressed: 60))
    wheel.wait(1, &c)
    equal(c.step, .brake)
    wheel.raw.clutch = 100; wheel.wait(0.1, &c)
    equal(c.problem, .pedalsAreSwapped)
    wheel.raw.clutch = 1023; wheel.wait(0.1, &c)
    wheel.press(\.brake, down: 0, &c)
    wheel.wait(1, &c)

    // Six buttons. One with a letter and one that was already used are refused.
    equal(c.step, .buttons)
    equal(c.place, .leftOuter)
    wheel.wait(0.1, &c)
    wheel.push(4, &c)
    equal(c.problem, .knownButton(4))
    wheel.push(6, &c)
    wheel.wait(1, &c)
    equal(c.place, .leftInner)
    wheel.wait(0.1, &c)
    wheel.push(6, &c)
    equal(c.problem, .knownButton(6))
    wheel.push(5, &c)
    wheel.wait(1, &c)
    c.skip() // inner RB
    equal(c.place, .rightOuter)
    c.skipAllButtons()
    equal(c.step, .finished)
    equal(c.result.buttons, ["leftOuter": 6, "leftInner": 5])
    equal(Controls.name(6, c.result), "Outer LB")
    equal(Controls.name(7, c.result), "Button 8")
    equal(Set(Controls.known(c.result) + Controls.unknown(c.result)).count, 17)
    check(!Controls.unknown(c.result).contains(6))

    // What the app shows afterwards: straight is 0, and the pedals use their whole range.
    wheel.turn(4)
    check(abs(WheelInput(wheel.raw, c.result, rotation: 900).steering) < 0.001)
    equal(WheelInput(wheel.raw, c.result, rotation: 900).gas, 0)
    wheel.raw.gas = 70
    equal(WheelInput(wheel.raw, c.result, rotation: 900).gas, 1)
    equal(try JSONDecoder().decode(Calibration.self, from: JSONEncoder().encode(c.result)), c.result)
}

func testT150() throws {
    var old = Calibration()
    old.kind = .t150
    var wheel = FakeWheel(), c = Calibrator(old: old, rotation: 1080)
    c.setCentre(wheel.raw)
    c.skip()
    wheel.press(\.gas, down: 0, &c); wheel.wait(1, &c)
    wheel.press(\.brake, down: 0, &c); wheel.wait(1, &c)
    equal(c.step, .finished) // it is not asked for buttons of a TMX
    equal(c.stepCount, 4)
    // As the manual numbers them, which counts from 1.
    for (number, name) in [(3, "Triangle"), (4, "Square"), (5, "Circle"), (6, "Cross"), (7, "Share (SE)"), (8, "Options (ST)"), (9, "R2"), (10, "L2"), (11, "L3"), (12, "R3"), (13, "PS")] {
        equal(Controls.name(number - 1, old), name)
    }
    equal(Controls.unknown(old), [])
    equal(Controls.name(0, old), "Left Paddle")
    equal(Controls.name(13, old), "D-pad Up")
    equal(Set(Controls.known(old) + Controls.unknown(old)).count, 17)
    // A calibration from before there was a choice stays valid.
    equal(try JSONDecoder().decode(Calibration.self, from: Data(#"{"centre":3,"gas":{"released":1000,"pressed":9},"brake":{"released":1023,"pressed":0},"buttons":{"view":7}}"#.utf8)).centre, 3)
}

@MainActor func testRotationLimit() {
    let model = Model(live: false)
    model.state.feel.rotation = 1080
    equal(model.feel.rotation, 900) // a TMX cannot turn further
    model.state.calibration.kind = .t150
    equal(model.feel.rotation, 1080)
}

@MainActor func testPause() {
    let model = Model(live: false)
    model.state.feel.strength = 70
    model.forcesPaused = true
    equal(model.feel.strength, 0)
    equal(model.chosenFeel.strength, 70) // what the slider shows
    model.adjust { $0.strength = 40 }
    equal(model.feel.strength, 0)
    model.forcesPaused = false
    equal(model.feel.strength, 40)
}

@MainActor func testWhoSendsForces() {
    let model = Model(live: false)
    check(!model.gameSendsForces)
    for (route, sends) in [(Route.plugin, true), (.windows, true), (.mac, false), (.keys, false)] {
        model.active = GameEntry(id: "x", name: "X", route: route)
        equal(model.gameSendsForces, sends)
    }
    let game = GameEntry(id: "w", name: "W", route: .windows)
    model.active = game
    model.useKeys(true, for: game)
    check(model.keysAreOn && !model.gameSendsForces)
    model.useKeys(false, for: game)
    check(model.state.modes.isEmpty) // back to the usual, nothing to remember
}

func testCalibrationDetours() {
    let old: Calibration = { var o = Calibration(); o.centre = 2; o.gas.pressed = 40; o.buttons = ["view": 7, "menu": 10]; return o }()
    var wheel = FakeWheel(), c = Calibrator(old: old, rotation: 540)
    wheel.turn(35, rotation: 540)
    c.setCentre(wheel.raw)
    equal(c.step, .centre)
    equal(c.problem, .centreIsFarOff) // software must not hide that
    wheel.turn(1, rotation: 540); wheel.wait(0.1, &c)
    equal(c.problem, nil)

    // Skipping everything changes nothing.
    for _ in 0..<4 { c.skip() }
    equal(c.step, .buttons)
    c.skipAllButtons()
    equal(c.step, .finished)
    equal(c.result, old)

    // Going back starts a step anew.
    c = Calibrator(old: old, rotation: 900)
    c.skip(); c.skip()
    wheel = FakeWheel()
    wheel.press(\.gas, down: 300, &c)
    equal(c.result.gas.pressed, 300)
    wheel.wait(1, &c)
    equal(c.step, .brake)
    c.back()
    equal(c.step, .gas)
    equal(c.pressed, 0)
    wheel.press(\.gas, down: 10, &c)
    equal(c.result.gas.pressed, 10)

    // A button that is held down from the start is not taken for an answer.
    c.skip(); c.skip()
    equal(c.step, .buttons)
    wheel.raw.buttons = 1 << 3
    wheel.wait(0.5, &c)
    check(c.result.buttons.isEmpty && c.completed == nil)
}

/// Every key that goes down has to come up again, whatever happens in between.
func testKeyboardDriver() {
    let lock = NSLock()
    var wheel: WheelInput? = input(gas: 1, buttons: 1), down = Set<Int>(), sent = 0
    let driver = KeyboardDriver(input: { lock.withLock { wheel } }, send: { key, isDown in
        lock.withLock {
            sent += 1
            check(down.contains(key) != isDown, "key \(key) twice")
            if isDown { down.insert(key) } else { down.remove(key) }
        }
    })
    /// Looks again until it is so: how soon the driver's thread gets its turn is up to a busy Mac.
    func expect(_ keys: Set<Int>, line: Int = #line) {
        let end = Date() + 5
        while lock.withLock({ down }) != keys, Date() < end { usleep(2_000) }
        let now = lock.withLock { down }
        check(now == keys, "\(now) is not \(keys)", line: line)
    }
    let s = KeyboardSettings()
    expect([])
    driver.update(s, rotation: 900, paused: false)
    expect([s.gas, 12])
    driver.update(s, rotation: 900, paused: true) // another program is in front
    expect([])
    driver.update(s, rotation: 900, paused: false)
    expect([s.gas, 12])
    lock.withLock { wheel = nil } // unplugged
    expect([])
    lock.withLock { wheel = input(brake: 1) }
    expect([s.brake])
    driver.update(nil, rotation: 900, paused: false)
    expect([])
    let before = lock.withLock { sent }
    usleep(100_000)
    expect([])
    equal(lock.withLock { sent }, before)
}

/// The surface of the wheel has no holes: every edge belongs to exactly two triangles.
func testWheelShape() {
    let mesh = WheelShape.mesh(step: 12)
    check(mesh.triangles.count > 10_000 && mesh.triangles.count % 3 == 0)
    var edges: [UInt64: Int] = [:]
    for t in stride(from: 0, to: mesh.triangles.count, by: 3) {
        for (a, b) in [(0, 1), (1, 2), (2, 0)] {
            let (x, y) = (mesh.triangles[t + a], mesh.triangles[t + b])
            edges[UInt64(min(x, y)) << 32 | UInt64(max(x, y)), default: 0] += 1
        }
    }
    equal(edges.values.filter { $0 % 2 != 0 }.count, 0)
    check(mesh.positions.allSatisfy { abs(WheelShape.distance($0)) < 1 && abs($0.x) < 505 && abs($0.y) < 505 })
    // Triangles look outwards, or the wheel would be seen from the inside.
    let inwards = stride(from: 0, to: mesh.triangles.count, by: 3).filter { t in
        let p = (0..<3).map { mesh.positions[Int(mesh.triangles[t + $0])] }
        return simd_dot(simd_cross(p[1] - p[0], p[2] - p[0]), mesh.normals[Int(mesh.triangles[t])]) < 0
    }
    check(inwards.count < mesh.triangles.count / 3 / 200, "\(inwards.count) triangles look inwards")
    check(WheelShape.grip(450, 0) == 1 && WheelShape.grip(-450, 0) == 1 && WheelShape.grip(0, 450) == 0 && WheelShape.grip(0, -450) == 0)
}

@MainActor func testSetup() {
    let model = Model(live: false)
    model.wakesByItself = false
    model.setup = .connect // without a wheel there is nothing to calibrate or to test
    model.continueSetup()
    equal(model.setup, .game)
    model.goBackInSetup()
    equal(model.setup, .connect)
    model.mode = .joystick
    model.setup = .welcome
    var seen: [SetupStep] = []
    while let step = model.setup, seen.count < 20 { seen.append(step); model.continueSetup() }
    equal(seen, SetupStep.allCases)
    check(model.state.guideDone)

    model.setup = .motor
    model.goBackInSetup()
    equal(model.setup, .calibrate)
    model.calibrator = Calibrator(old: Calibration(), rotation: 900)
    model.calibrator?.skip()
    model.goBackInSetup()
    check(model.setup == .calibrate && model.calibrator?.step == .centre)
    for _ in 0..<5 { model.skipCalibrationStep() } // the buttons count as one
    equal(model.calibrator?.step, .finished)
    model.saveCalibration()
    check(model.calibrator == nil && model.state.calibration.date != nil)
}

/// SwiftUI lays out the whole window when it hears of a change, so movements must not reach it.
@MainActor func testQuietUpdates() {
    let wheel = LiveInput()
    var heard = 0, moves = 0
    let a = wheel.objectWillChange.sink { heard += 1 }, b = wheel.moves.dropFirst().sink { _ in moves += 1 }
    wheel.input = input(gas: 0.1)
    equal(heard, 1) // connected
    for i in 1...50 { wheel.input = input(gas: Double(i) / 50) }
    check(heard == 1 && moves == 51)
    let same = wheel.input
    wheel.input = same
    equal(moves, 51)
    wheel.input = input(buttons: 0b101)
    check(heard == 2 && wheel.pressed == [0, 2])
    wheel.input = nil
    check(!wheel.isConnected && wheel.pressed.isEmpty)
    for listener in [a, b] { listener.cancel() }
}

/// Process numbers are used again, so a program is also known by when it started.
func testProcessStart() throws {
    let mine = Model.start(of: getpid()), now = UInt64(Date().timeIntervalSince1970 * 1_000_000)
    check(mine > 0 && mine <= now && now - mine < 3_600_000_000)
    equal(Model.start(of: getpid()), mine)
    let other = Process()
    other.executableURL = URL(fileURLWithPath: "/bin/sleep")
    other.arguments = ["5"]
    try other.run()
    check(Model.start(of: other.processIdentifier) > mine)
    other.terminate()
    other.waitUntilExit()
    equal(Model.start(of: -1), 0)
}

@MainActor func testModel() {
    let place = SetupPlace(line: "crossover\tMy games\t/a b/c\tinstalled")
    equal(place, SetupPlace(kind: "crossover", name: "My games", path: "/a b/c", installed: true))
    equal(SetupPlace(line: "agent\trunning"), nil)
    check(Model.isNewer("0.10.0", than: "0.9.1") && !Model.isNewer("0.3.0", than: "0.3.0") && !Model.isNewer("0.2.9", than: "0.3.0"))

    let model = Model(live: false)
    model.pretend(installed: ["Euro Truck Simulator 2", "DiRT Rally"])
    model.filter = .installed
    equal(model.shownGames.map(\.name), ["Euro Truck Simulator 2", "DiRT Rally"])
    model.filter = .all
    model.search = "farming"
    check(model.shownGames.count == 3 && model.shownGames.allSatisfy { $0.name.contains("Farming") })
    model.places = [SetupPlace(kind: "ats", name: "A", path: "1", installed: false), SetupPlace(kind: "ets2", name: "E", path: "2", installed: true)]
    equal(model.place(for: model.library[0])?.path, "2")

    model.setAction(3, "horn")
    equal(model.action(3), "horn")
    model.settings.config.bump_gain = 0.9
    model.resetForces()
    equal(model.action(3), "horn") // buttons are no forces
    equal(Preset.matching(model.settings.config), .balanced)

    equal(model.wheelTitle, "Wheel") // not connected
    model.state.calibration.kind = .t150
    model.mode = .powerOn
    equal(model.wheelTitle, "Wheel") // saved kind could be from another wheel while asleep
    model.mode = .switching
    equal(model.wheelTitle, "Wheel")
    model.mode = .joystick
    equal(model.wheelTitle, "Thrustmaster T150")
    model.state.calibration.kind = .tmx
    equal(model.wheelTitle, "Thrustmaster TMX")
}

@main enum Tests {
    @MainActor static func main() throws {
        testInput()
        testCatalogue()
        try testSteam()
        testLibrary()
        try testState()
        testPresets()
        testKeyPlanner()
        try testCalibration()
        testCalibrationDetours()
        try testT150()
        testRotationLimit()
        testPause()
        testWhoSendsForces()
        testKeyboardDriver()
        testWheelShape()
        testSetup()
        testQuietUpdates()
        try testProcessStart()
        testModel()
        testModelLibrary()
        testModelStateTransitions()
        try testArtwork()
        try testLiveModel() // before anything else listens to the fake wheel
        testMotorOnTheFakeWheel()
        testModelDrivesTheWheel()
        try testModelSaveFailure()
        print("app          \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
