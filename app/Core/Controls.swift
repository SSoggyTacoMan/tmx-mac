import Foundation

enum Controls {
    /// In the order of the settings file. Buttons nobody has pressed yet have only a number.
    static let names = ["Left Paddle", "Right Paddle", "X", "Button 4", "A", "Button 6", "Button 7", "Button 8", "B", "Y",
                        "Button 11", "Button 12", "Button 13", "D-pad Up", "D-pad Right", "D-pad Down", "D-pad Left"]
    /// The buttons of a T150 between the paddles and the d-pad, from the page "PC mapping" of its manual.
    private static let t150 = ["Triangle", "Square", "Circle", "Cross", "Share (SE)", "Options (ST)", "R2", "L2", "L3", "R3", "PS"]
    /// Those that can be told by what is printed on the wheel. The rest are learned.
    static func lettered(_ c: Calibration) -> [Int] { c.kind == .t150 ? [0, 1, 9, 8, 2, 3, 4, 5, 6, 7, 12, 10, 11, 13, 15, 16, 14] : [0, 1, 4, 8, 2, 9, 13, 15, 16, 14] }

    /// First the known ones, in the order in which they lie on the wheel, then those that are only a number.
    static func known(_ c: Calibration) -> [Int] { lettered(c) + ButtonPlace.allCases.compactMap(c.control) }
    static func unknown(_ c: Calibration) -> [Int] { names.indices.filter { !known(c).contains($0) } }
    static func name(_ control: Int, _ c: Calibration) -> String {
        if c.kind == .t150, (2...12).contains(control) { return t150[control - 2] }
        return c.place(of: control)?.name ?? names[control]
    }

    /// The game's own names for its actions, with something readable.
    static let actions: [(name: String, title: String)] = [
        ("", "None"), ("geardown", "Gear Down"), ("gearup", "Gear Up"), ("activate", "Activate"), ("engine", "Engine"),
        ("parkingbrake", "Parking Brake"), ("light", "Lights"), ("hblight", "High Beam"), ("lighthorn", "Flash Lights"),
        ("horn", "Horn"), ("airhorn", "Air Horn"), ("wipers", "Wipers"), ("lblinker", "Left Turn Signal"),
        ("rblinker", "Right Turn Signal"), ("flasher4way", "Hazard Lights"), ("beacon", "Beacon"),
        ("cruiectrl", "Cruise Control"), ("cruiectrlinc", "Cruise Faster"), ("cruiectrldec", "Cruise Slower"),
        ("cruiectrlres", "Cruise Resume"), ("motorbrake", "Engine Brake"), ("retarderup", "Retarder Up"),
        ("retarderdown", "Retarder Down"), ("trailerbrake", "Trailer Brake"), ("diflock", "Differential Lock"),
        ("liftaxle", "Lift Axle"), ("attach", "Attach Trailer"), ("camcycle", "Next Camera"), ("cam1", "Inside Camera"),
        ("cam2", "Chase Camera"), ("camreset", "Reset Camera"), ("lookleft", "Look Left"), ("lookright", "Look Right"),
        ("navmap", "Map"), ("menu", "Menu"), ("quicksave", "Quick Save"), ("photo_mode", "Photo Mode"),
    ]
}
