import Foundation

/// What can differ from game to game.
struct Feel: Codable, Equatable {
    var rotation = 900
    var strength = 100.0 // percent
}

/// Sets of forces for ETS2 and ATS, for people who do not want nine sliders.
enum Preset: String, CaseIterable, Identifiable {
    case relaxed = "Relaxed", balanced = "Balanced", strong = "Strong"
    var id: String { rawValue }

    var explanation: String {
        switch self {
        case .relaxed: return "Light and calm. Easy on the arms."
        case .balanced: return "A bit of everything. Good to start with."
        case .strong: return "Heavy steering and hard bumps."
        }
    }

    func config() -> ffb_config {
        var c = ffb_config_default()
        switch self {
        case .relaxed:
            (c.spring_standstill, c.spring_fast, c.damper_standstill, c.damper_fast) = (0.10, 0.30, 0.15, 0.05)
            (c.lateral_gain, c.bump_gain) = (0.03, 0.10)
        case .balanced: break
        case .strong:
            (c.spring_standstill, c.spring_fast, c.damper_standstill, c.damper_fast) = (0.20, 0.60, 0.40, 0.15)
            (c.lateral_gain, c.bump_gain) = (0.09, 0.50)
        }
        return c
    }

    static func matching(_ config: ffb_config) -> Preset? { allCases.first { same($0.config(), config) } }

    private static func same(_ a: ffb_config, _ b: ffb_config) -> Bool {
        func values(_ c: ffb_config) -> [Float] {
            [c.spring_standstill, c.spring_fast, c.damper_standstill, c.damper_fast, c.speed_scale, c.lateral_gain, c.bump_gain,
             c.bump_deadzone, c.force_limit, c.slew_per_s]
        }
        return zip(values(a), values(b)).allSatisfy { abs($0 - $1) < 0.0005 }
    }
}

/// What the background service for Windows games is told, in percent.
struct WindowsForces: Equatable, Codable {
    var motor = 50.0 // of what a game asks for, because games can ask for everything
    var constant = 100.0, periodic = 100.0, spring = 100.0, damper = 100.0

    /// The service's own format: its command line options, one per line.
    func text(for feel: Feel) -> String {
        let n = { (percent: Double) in String(Int((min(max(percent, 0), 100) * 100).rounded())) }
        return "# Written by TMX Control Panel\n-r \(min(max(feel.rotation, 270), 1080))\n-s \(n(feel.strength * motor / 100))\n"
            + "-F \(n(constant)),\(n(periodic)),\(n(spring)),\(n(damper))\n"
    }
}

/// Everything the control panel remembers itself, in panel.json.
struct PanelState: Codable, Equatable {
    var feel = Feel()
    var games: [String: Feel] = [:]
    var modes: [String: Bool] = [:] // whether a game uses keyboard mode, where that differs from the usual
    var added: [AddedApp] = []
    var windows = WindowsForces()
    var keyboard = KeyboardSettings()
    var centring = 40.0 // percent, in games that have no force feedback of their own
    var menuBar = true
    var guideDone = false
    var calibration = Calibration()

    init() {}

    /// Missing or damaged parts fall back to their defaults, so that an update never loses the rest.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        let d = PanelState()
        feel = read(.feel, d.feel)
        games = read(.games, d.games)
        modes = read(.modes, d.modes)
        added = read(.added, d.added)
        windows = read(.windows, d.windows)
        keyboard = read(.keyboard, d.keyboard)
        centring = read(.centring, d.centring)
        menuBar = read(.menuBar, d.menuBar)
        guideDone = read(.guideDone, d.guideDone)
        calibration = read(.calibration, d.calibration)
    }

    func feel(for game: GameEntry?) -> Feel { game.flatMap { games[$0.id] } ?? feel }

    func usesKeys(_ game: GameEntry) -> Bool { modes[game.id] ?? (game.route == .keys) }
}
