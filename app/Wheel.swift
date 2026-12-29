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
    init(_ r: tmx_input) {
        steering = Double(r.steering) / 32767.5 - 1
        gas = tmx_pedal_pressed(r.gas, true)
        brake = tmx_pedal_pressed(r.brake, true)
        clutch = tmx_pedal_pressed(r.clutch, true)
        buttons = r.buttons
        hat = Int(r.hat)
    }
}

enum WheelMode {
    case missing, powerOn, switching, joystick

    static func current() -> WheelMode {
        if isAttached(0xb67f) { return .joystick }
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
    private var newest: WheelInput?

    /// nil while there is no wheel in joystick mode.
    var input: WheelInput? { lock.withLock { newest } }

    func start() {
        let thread = Thread { [self] in while true { autoreleasepool { followWheel() } } }
        thread.name = "wheel reader"
        thread.start()
    }

    private func followWheel() {
        guard let wheel = tmx_hid_open() else { return Thread.sleep(forTimeInterval: 1) }
        var report = [UInt8](repeating: 0, count: 64)
        store(WheelInput())
        store(report, tmx_hid_read_now(wheel, &report, report.count))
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
        if tmx_report_decode(report, length, &decoded) == TMX_REPORT_OK { store(WheelInput(decoded)) }
    }

    private func store(_ input: WheelInput?) { lock.withLock { newest = input } }
}

/// Short forces to try out the motor, through the same code and limits as in a game.
final class ForceTester {
    enum Test: String, CaseIterable, Identifiable {
        case left = "Push left", right = "Push right", centre = "Centring", heavy = "Heavy", bumps = "Bumps"
        var id: String { rawValue }

        var explanation: String {
            switch self {
            case .left, .right: return "The rim turns by itself. Hands off."
            case .centre: return "Turn the wheel: it pulls back to the middle."
            case .heavy: return "Turn the wheel: it moves like through honey."
            case .bumps: return "Hold the wheel loosely: it shakes."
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

    private let queue = DispatchQueue(label: "force test") // the C code wants one caller at a time
    private let lock = NSLock()
    private var cancelled = false

    func stop() { lock.withLock { cancelled = true } }

    /// Calls back on the main queue, with a message if it could not run.
    func run(_ test: Test, rotation: Int, finished: @escaping (String?) -> Void) {
        lock.withLock { cancelled = false }
        queue.async { [self] in
            wheel_output_set_rotation(Int32(rotation))
            var problem: String?
            if wheel_output_start() {
                let deadline = Date() + 2.5
                while !wheel_output_connected() && Date() < deadline { usleep(20_000) }
                if wheel_output_connected() {
                    let start = Date()
                    while case let t = Date().timeIntervalSince(start), t < test.seconds, !lock.withLock({ cancelled }) {
                        wheel_output_submit(test.command(at: t))
                        usleep(8_000)
                    }
                } else {
                    problem = "The wheel is not available. Is a game using it?"
                }
                wheel_output_stop()
            } else {
                problem = "Could not start the test."
            }
            DispatchQueue.main.async { finished(problem) }
        }
    }

    /// Sets how far the wheel turns, and switches its own spring off, so that it turns freely.
    func prepare(rotation: Int, finished: @escaping (String?) -> Void) {
        queue.async {
            wheel_output_set_rotation(Int32(rotation))
            let ok = wheel_output_start()
            let deadline = Date() + 2.5
            while ok && !wheel_output_connected() && Date() < deadline { usleep(20_000) }
            let connected = ok && wheel_output_connected()
            if connected { usleep(50_000) } // the rotation goes out right after connecting
            if ok { wheel_output_stop() }
            DispatchQueue.main.async { finished(connected ? nil : "The wheel is not available. Is a game using it?") }
        }
    }
}
