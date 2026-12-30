import Foundation
import IOKit

/// What the wheel is doing right now.
struct WheelInput: Equatable {
    var steering = 0.0 // -1 left ... 1 right
    var gas = 0.0, brake = 0.0, clutch = 0.0
    var buttons: UInt16 = 0
    var hat = -1

    /// Buttons 1-13, then d-pad up, right, down, left: the order of the settings file.
    func isPressed(_ control: Int) -> Bool {
        control < TMX_BUTTON_COUNT
            ? buttons >> control & 1 == 1
            : hat == (control - TMX_BUTTON_COUNT) * 2
    }

    init() {}
    init(_ r: tmx_input, _ c: Calibration = Calibration(), rotation: Int = 900) {
        steering = Double(ffb_wheel_position(UInt32(r.steering), Float(c.centre), Float(rotation)))
        gas = Double(ffb_pedal_position(UInt32(r.gas), Float(c.gas.released), Float(c.gas.pressed)))
        brake = Double(ffb_pedal_position(UInt32(r.brake), Float(c.brake.released), Float(c.brake.pressed)))
        clutch = tmx_pedal_pressed(r.clutch, true)
        buttons = r.buttons
        hat = Int(r.hat)
    }
}

enum WheelMode {
    case missing, powerOn, switching, joystick

    /// Which wheel is ready to use, if one is.
    static func kind() -> WheelKind? { isAttached(0xb67f) ? .tmx : isAttached(0xb677) ? .t150 : nil }

    static func current() -> WheelMode {
        if kind() != nil { return .joystick }
        if isAttached(0xb67e) { return .powerOn }
        return isAttached(0xb65d) ? .switching : .missing
    }

    private static func isAttached(_ product: Int) -> Bool {
        guard let match = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary? else { return false }
        match["idVendor"] = 0x044f
        match["idProduct"] = product
        let service = IOServiceGetMatchingService(kIOMainPortDefault, match)
        defer { if service != 0 { IOObjectRelease(service) } }
        return service != 0
    }
}

/// Reads the wheel on a thread of its own. Only listens, so it never disturbs a game.
final class WheelReader {
    private let lock = NSLock()
    private var newest: tmx_input?
    private var calibration = Calibration(), rotation = 900

    /// Just what the wheel sent last. nil while there is no wheel in joystick mode.
    var raw: tmx_input? { lock.withLock { newest } }
    var input: WheelInput? { lock.withLock { newest.map { WheelInput($0, calibration, rotation: rotation) } } }

    func use(_ calibration: Calibration, rotation: Int) { lock.withLock { (self.calibration, self.rotation) = (calibration, rotation) } }

    func start() {
        let thread = Thread { [self] in while true { autoreleasepool { followWheel() } } }
        thread.name = "wheel reader"
        thread.start()
    }

    private func followWheel() {
        guard let wheel = tmx_hid_open() else { return Thread.sleep(forTimeInterval: 1) }
        var report = [UInt8](repeating: 0, count: 64)
        var untouched = tmx_input() // until it sends something
        (untouched.steering, untouched.gas, untouched.brake, untouched.clutch, untouched.hat) = (32768, 1023, 1023, 1023, -1)
        store(untouched)
        let length = tmx_hid_read_now(wheel, &report, report.count) // first: an argument list would copy the empty report
        store(report, length)
        tmx_hid_listen(wheel, { context, bytes, length in
            let reader = Unmanaged<WheelReader>.fromOpaque(context!).takeUnretainedValue()
            reader.store(Array(UnsafeBufferPointer(start: bytes, count: length)), length)
        }, Unmanaged.passUnretained(self).toOpaque())
        while !tmx_hid_gone(wheel) { CFRunLoopRunInMode(.defaultMode, 0.2, false) }
        tmx_hid_close(wheel)
        store(nil)
    }

    private func store(_ report: [UInt8], _ length: Int) {
        var decoded = tmx_input()
        if tmx_report_decode(report, length, &decoded) == TMX_REPORT_OK { store(decoded) }
    }

    private func store(_ input: tmx_input?) { lock.withLock { newest = input } }
}

/// The motor, for everything that is not a game: tests, and centring for games that send no forces.
/// Goes through the same code and limits as the ETS2 plugin, and waits while a game has the motor.
final class Motor {
    enum Test: String, CaseIterable, Identifiable {
        case left = "Turn Left", right = "Turn Right", centre = "Pull to Centre", heavy = "Heaviness", bumps = "Bumps"
        var id: String { rawValue }

        var explanation: String {
            switch self {
            case .left, .right: return "The wheel turns by itself. Keep your hands off."
            case .centre: return "Turn the wheel. It should pull back to the centre."
            case .heavy: return "Turn the wheel. It should feel heavy."
            case .bumps: return "Hold the wheel loosely. It should shake."
            }
        }

        var symbol: String {
            switch self {
            case .left: return "arrow.counterclockwise"
            case .right: return "arrow.clockwise"
            case .centre: return "arrow.right.and.line.vertical.and.arrow.left"
            case .heavy: return "scalemass"
            case .bumps: return "waveform.path"
            }
        }

        func command(at t: Double) -> ffb_command {
            switch self {
            case .left: return ffb_command(spring: 0.2, damper: 0.2, force: -0.28)
            case .right: return ffb_command(spring: 0.2, damper: 0.2, force: 0.28)
            case .centre: return ffb_command(spring: 0.5, damper: 0.1, force: 0)
            case .heavy: return ffb_command(spring: 0, damper: 0.6, force: 0)
            case .bumps: return ffb_command(spring: 0.1, damper: 0, force: sin(t * 2 * .pi * 8) > 0 ? 0.28 : -0.28)
            }
        }

        var seconds: Double { self == .left || self == .right ? 1.5 : self == .bumps ? 2 : 6 }
    }

    /// What centring at a given strength, in percent, asks of the motor.
    static func centring(_ percent: Double) -> ffb_command {
        ffb_command(spring: Float(min(max(percent, 0), 100) / 100 * 0.6), damper: 0.1, force: 0)
    }

    static let unavailable = "The motor isn't available. Quit your game, and check that the wheel is plugged in."

    private let queue = DispatchQueue(label: "motor") // the C code wants one caller at a time
    private let lock = NSLock()
    private var cancelled = false
    private var held: ffb_command?
    private var holding = false

    /// Keeps a force on until it is called again with nil.
    func hold(_ command: ffb_command?, rotation: Int) {
        lock.lock()
        defer { lock.unlock() }
        held = command
        wheel_output_set_rotation(Int32(rotation)) // has a lock of its own
        guard command != nil, !holding else { return }
        holding = true
        queue.async { [self] in keepHolding() }
    }

    private func keepHolding() {
        guard wheel_output_start() else { return lock.withLock { holding = false } }
        while let command = lock.withLock({ () -> ffb_command? in
            if held == nil || interrupted { holding = false; return nil }
            return held
        }) {
            wheel_output_submit(command)
            usleep(8_000)
        }
        wheel_output_stop()
    }

    private var interrupted = false

    /// Runs something short on the motor, pausing whatever is held.
    private func interrupt(rotation: Int, finished: @escaping (String?) -> Void, _ body: @escaping () -> Void) {
        lock.withLock { interrupted = true; cancelled = false }
        queue.async { [self] in
            wheel_output_set_rotation(Int32(rotation))
            var problem: String? = Self.unavailable
            if wheel_output_start() {
                let deadline = Date() + 2.5
                while !wheel_output_connected() && Date() < deadline { usleep(20_000) }
                if wheel_output_connected() {
                    body()
                    problem = nil
                }
                wheel_output_stop()
            }
            let resume = lock.withLock { () -> Bool in
                interrupted = false
                guard held != nil, !holding else { return false }
                holding = true
                return true
            }
            if resume { queue.async { [self] in keepHolding() } }
            DispatchQueue.main.async { finished(problem) }
        }
    }

    /// Calls back on the main queue, with a message if it could not run.
    func run(_ test: Test, rotation: Int, finished: @escaping (String?) -> Void) {
        interrupt(rotation: rotation, finished: finished) { [self] in
            let start = Date()
            while case let t = Date().timeIntervalSince(start), t < test.seconds, !lock.withLock({ cancelled }) {
                wheel_output_submit(test.command(at: t))
                usleep(8_000)
            }
        }
    }

    func stopTest() { lock.withLock { cancelled = true } }

    /// Sets how far the wheel turns, and switches its own spring off, so that it turns freely.
    func prepare(rotation: Int, finished: @escaping (String?) -> Void) {
        interrupt(rotation: rotation, finished: finished) { usleep(50_000) } // the rotation goes out right after connecting
    }
}
