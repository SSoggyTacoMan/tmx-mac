import Foundation

/// Buttons that have no letter of their own. Which number each one has is found out by pressing it.
enum ButtonPlace: String, Codable, CaseIterable {
    case leftOuter, leftInner, rightInner, rightOuter, view, menu

    var name: String {
        switch self {
        case .leftOuter: return "Outer LB"
        case .leftInner: return "Inner LB"
        case .rightInner: return "Inner RB"
        case .rightOuter: return "Outer RB"
        case .view: return "View"
        case .menu: return "Menu"
        }
    }
}

/// The two wheels this works with. They speak the same language.
enum WheelKind: String, Codable {
    case tmx, t150

    var name: String { self == .tmx ? "Thrustmaster TMX" : "Thrustmaster T150" }
    var furthest: Int { self == .tmx ? 900 : 1080 } // degrees, lock to lock
}

/// What is particular about this one wheel.
struct Calibration: Codable, Equatable {
    struct Pedal: Codable, Equatable {
        var released = 1023.0, pressed = 0.0 // raw values
    }
    var centre = 0.0 // degrees at which the wheel is straight
    var gas = Pedal(), brake = Pedal()
    var buttons: [String: Int] = [:] // by the name of the place
    var date: Date?
    var kind: WheelKind? // nil until one has been seen

    func control(at place: ButtonPlace) -> Int? { buttons[place.rawValue] }
    func place(of control: Int) -> ButtonPlace? { ButtonPlace.allCases.first { buttons[$0.rawValue] == control } }
}

/// Leads through the calibration. Knows nothing of windows and timers: it is fed what the wheel sends, and when.
struct Calibrator: Equatable {
    enum Step: Int, CaseIterable { case centre, turn, gas, brake, buttons, finished }

    enum Problem: Equatable {
        case centreIsFarOff      // the wheel itself has lost its middle
        case wrongPedal          // the other one was pressed
        case pedalsAreSwapped    // the MODE light is green, so gas arrives as clutch
        case knownButton(Int)    // not the one that was asked for
    }

    private(set) var step = Step.centre
    private(set) var result: Calibration
    private(set) var problem: Problem?
    /// How far a step is, 0 to 1. Turning counts both sides on their own.
    private(set) var left = 0.0, right = 0.0, pressed = 0.0
    /// When the current step was completed. The next one follows a moment later, so that one can see it.
    private(set) var completed: Double?
    private(set) var place: ButtonPlace?

    private let old: Calibration, rotation: Double
    private var lowest = Double.infinity, highest = -Double.infinity
    private var wasDown: Set<Int>?
    private var resting: (gas: Double, brake: Double, clutch: Double)?

    static let turnFar = 60.0, pause = 0.8, leastTravel = 500.0

    init(old: Calibration, rotation: Int) {
        (self.old, self.rotation) = (old, Double(rotation))
        result = old
    }

    static func == (a: Calibrator, b: Calibrator) -> Bool {
        a.step == b.step && a.result == b.result && a.problem == b.problem && a.left == b.left && a.right == b.right
            && a.pressed == b.pressed && a.completed == b.completed && a.place == b.place
    }

    func degrees(_ raw: tmx_input) -> Double { (Double(raw.steering) / 32767.5 - 1) * rotation / 2 }

    /// The user says that the wheel is straight now.
    mutating func setCentre(_ raw: tmx_input) {
        guard step == .centre else { return }
        let here = degrees(raw)
        guard abs(here) <= Double(FFB_CENTRE_MAX) else { return problem = .centreIsFarOff }
        result.centre = (here * 100).rounded() / 100
        go(to: .turn)
    }

    /// Keeps what was known before about this step.
    mutating func skip() {
        switch step {
        case .centre: result.centre = old.centre
        case .turn, .finished: break
        case .gas: result.gas = old.gas
        case .brake: result.brake = old.brake
        case .buttons: return nextPlace()
        }
        next()
    }

    mutating func skipAllButtons() { if step == .buttons { next() } }

    mutating func back() { if step != .centre { go(to: Step(rawValue: step.rawValue - 1)!) } }

    mutating func feed(_ raw: tmx_input, at time: Double) {
        if let completed {
            if time - completed >= Self.pause { step == .buttons ? nextPlace() : next() }
            return
        }
        switch step {
        case .centre: if problem == .centreIsFarOff, abs(degrees(raw)) <= Double(FFB_CENTRE_MAX) { problem = nil }
        case .turn:
            let turned = degrees(raw) - result.centre
            left = max(left, min(-turned / Self.turnFar, 1))
            right = max(right, min(turned / Self.turnFar, 1))
            if left == 1, right == 1 { completed = time }
        case .gas: follow(Double(raw.gas), raw, at: time) { $0.gas = $1 }
        case .brake: follow(Double(raw.brake), raw, at: time) { $0.brake = $1 }
        case .buttons: listen(raw, at: time)
        case .finished: break
        }
    }

    /// A pedal is done when it has gone far and come back.
    private mutating func follow(_ value: Double, _ raw: tmx_input, at time: Double, store: (inout Calibration, Calibration.Pedal) -> Void) {
        lowest = min(lowest, value)
        highest = max(highest, value)
        let travel = highest - lowest
        pressed = max(pressed, min(travel / 1000, 1))
        let now = (gas: Double(raw.gas), brake: Double(raw.brake), clutch: Double(raw.clutch)), start = resting ?? now
        resting = start
        if travel < 100 {
            if start.clutch - now.clutch > 300 { problem = .pedalsAreSwapped }
            if (step == .gas ? start.brake - now.brake : start.gas - now.gas) > 300 { problem = .wrongPedal }
        } else {
            problem = nil
        }
        if travel >= Self.leastTravel, value >= highest - 0.05 * travel {
            store(&result, Calibration.Pedal(released: highest, pressed: lowest))
            completed = time
        }
    }

    private mutating func listen(_ raw: tmx_input, at time: Double) {
        let input = WheelInput(raw), down = Set((0..<Int(TMX_CONTROL_COUNT)).filter(input.isPressed))
        let new = down.subtracting(wasDown ?? down) // what is held from the start does not count
        wasDown = down
        guard let button = new.first, let place else { return }
        if Controls.lettered(result).contains(button) || result.buttons.contains(where: { $0.value == button && $0.key != place.rawValue }) {
            problem = .knownButton(button)
        } else {
            result.buttons[place.rawValue] = button
            problem = nil
            completed = time
        }
    }

    private mutating func nextPlace() {
        let all = ButtonPlace.allCases, following = place.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        (completed, problem) = (nil, nil)
        if following < all.count { place = all[following] } else { next() }
    }

    private mutating func next() { go(to: Step(rawValue: step.rawValue + 1) ?? .finished) }

    /// The places of a T150's buttons are not known, so it is not asked for them.
    var stepCount: Int { old.kind == .t150 ? 4 : 5 }

    private mutating func go(to wanted: Step) {
        let new = wanted == .buttons && old.kind == .t150 ? .finished : wanted
        step = new
        (problem, completed, resting, wasDown) = (nil, nil, nil, nil)
        (left, right, pressed, lowest, highest) = (0, 0, 0, .infinity, -.infinity)
        place = new == .buttons ? ButtonPlace.allCases.first : nil
        if new == .buttons { result.buttons = [:] } // asked for anew, or an old mistake could never be corrected
        if new == .finished {
            for (name, button) in old.buttons where result.buttons[name] == nil && !result.buttons.values.contains(button) { result.buttons[name] = button }
        }
    }
}

/// The first start, page by page.
enum SetupStep: Int, CaseIterable {
    case welcome, connect, calibrate, motor, game, finished

    var next: SetupStep { SetupStep(rawValue: rawValue + 1) ?? .finished }
    var previous: SetupStep? { SetupStep(rawValue: rawValue - 1) }
}
