import CoreGraphics
import Foundation

/// Keyboard mode: the wheel and the pedals press keys, for games that know no wheels.
struct KeyboardSettings: Codable, Equatable {
    var fullLock = 120.0                       // degrees at which the steering key is held down all the time
    var left = 0, right = 2, gas = 13, brake = 1 // A, D, W, S
    /// In the order of the wheel's controls. nil presses nothing.
    var controls: [Int?] = [12, 14, 3, nil, 49, nil, nil, nil, 53, 8, nil, nil, nil, 126, 124, 125, 123]

    static let keys: [(code: Int, name: String)] = [
        (0, "A"), (11, "B"), (8, "C"), (2, "D"), (14, "E"), (3, "F"), (5, "G"), (4, "H"), (34, "I"), (38, "J"), (40, "K"), (37, "L"),
        (46, "M"), (45, "N"), (31, "O"), (35, "P"), (12, "Q"), (15, "R"), (1, "S"), (17, "T"), (32, "U"), (9, "V"), (13, "W"),
        (7, "X"), (16, "Y"), (6, "Z"), (18, "1"), (19, "2"), (20, "3"), (21, "4"), (23, "5"), (22, "6"), (26, "7"), (28, "8"),
        (25, "9"), (29, "0"), (49, "Space"), (36, "Return"), (53, "Esc"), (48, "Tab"), (56, "Shift"), (59, "Control"),
        (58, "Option"), (126, "↑"), (125, "↓"), (123, "←"), (124, "→"),
    ]
    static func name(_ code: Int?) -> String { code.flatMap { c in keys.first { $0.code == c }?.name } ?? "Nothing" }
}

/// Decides which keys are down. Holds no timers and sends nothing, so it can be tested.
struct KeyPlanner {
    static let deadZone = 4.0  // degrees around the middle where nothing is pressed
    static let period = 0.12   // seconds in which a steering key goes down and up once
    private var gasDown = false, brakeDown = false

    /// A key is either down or up, so half way is pressed half of the time.
    mutating func keys(for input: WheelInput, degrees: Double, at time: Double, _ settings: KeyboardSettings) -> Set<Int> {
        var down = Set<Int>()
        let turned = max(0, abs(degrees) - Self.deadZone) / max(1, settings.fullLock - Self.deadZone)
        let phase = time.truncatingRemainder(dividingBy: Self.period) / Self.period
        if turned > 0, turned >= 0.9 || phase < max(turned, 0.15) { down.insert(degrees < 0 ? settings.left : settings.right) }
        // Two thresholds, so that a trembling foot does not rattle the key.
        gasDown = input.gas > (gasDown ? 0.10 : 0.18)
        brakeDown = input.brake > (brakeDown ? 0.10 : 0.18)
        if gasDown { down.insert(settings.gas) }
        if brakeDown { down.insert(settings.brake) }
        for (control, key) in settings.controls.enumerated() where input.isPressed(control) { if let key { down.insert(key) } }
        return down
    }
}

/// Presses the keys, on a thread of its own so that it stays even while the window is busy.
final class KeyboardDriver {
    private let lock = NSLock()
    private var settings: KeyboardSettings?
    private var rotation = 900.0
    private var paused = false
    private var running = false
    private let input: () -> WheelInput?
    private let send: (Int, Bool) -> Void

    init(input: @escaping () -> WheelInput?, send: @escaping (Int, Bool) -> Void = KeyboardDriver.post) {
        self.input = input
        self.send = send
    }

    static var isAllowed: Bool { CGPreflightPostEventAccess() }
    static func askForPermission() { CGRequestPostEventAccess() }

    static func post(_ key: Int, _ down: Bool) {
        CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: down)?.post(tap: .cghidEventTap)
    }

    /// nil lets go of everything and ends it. Paused does the same, but only for a while.
    func update(_ settings: KeyboardSettings?, rotation: Int, paused: Bool) {
        lock.lock()
        defer { lock.unlock() }
        self.settings = settings
        self.rotation = Double(rotation)
        self.paused = paused
        guard settings != nil, !running else { return }
        running = true
        let thread = Thread { [self] in run() }
        thread.name = "keyboard mode"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func run() {
        var planner = KeyPlanner(), down = Set<Int>()
        while true {
            lock.lock()
            let now = settings, rotation = self.rotation, paused = self.paused
            if now == nil { running = false }
            lock.unlock()
            var wanted = Set<Int>(), isIdle = true
            if let now, !paused, let wheel = input() {
                isIdle = false
                wanted = planner.keys(for: wheel, degrees: wheel.steering * rotation / 2, at: ProcessInfo.processInfo.systemUptime, now)
            }
            for key in down.subtracting(wanted) { send(key, false) }
            for key in wanted.subtracting(down) { send(key, true) }
            down = wanted
            if now == nil { return }
            Thread.sleep(forTimeInterval: isIdle ? 0.03 : 0.008)
        }
    }
}
