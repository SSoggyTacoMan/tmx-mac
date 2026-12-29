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
    equal(w.text(for: Feel(rotation: 5000, strength: 250)), "# Written by TMX Control Panel\n-r 900\n-s 10000\n-F 10000,2500,10000,10000\n")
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
    func state() -> Set<Int> { usleep(60_000); return lock.withLock { down } }
    let s = KeyboardSettings()
    equal(state(), [])
    driver.update(s, rotation: 900, paused: false)
    equal(state(), [s.gas, 12])
    driver.update(s, rotation: 900, paused: true) // another program is in front
    equal(state(), [])
    driver.update(s, rotation: 900, paused: false)
    equal(state(), [s.gas, 12])
    lock.withLock { wheel = nil } // unplugged
    equal(state(), [])
    lock.withLock { wheel = input(brake: 1) }
    equal(state(), [s.brake])
    driver.update(nil, rotation: 900, paused: false)
    equal(state(), [])
    let before = lock.withLock { sent }
    equal(state(), [])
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
        testKeyboardDriver()
        testWheelShape()
        testModel()
        print("app          \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
