import SwiftUI

extension View {
    /// For controls that float above content. Standard buttons and bars get their glass from the system.
    @ViewBuilder func floatingGlass() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { glassEffect(.regular, in: .capsule) } else { background(.regularMaterial, in: Capsule()) }
        #else
        background(.regularMaterial, in: Capsule())
        #endif
    }
}

/// A slider in a form, with its value at the end.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    var range = 0.0...100.0
    var unit = "%"

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double> = 0...100, unit: String = "%") {
        (self.title, _value, self.range, self.unit) = (title, value, range, unit)
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range) { Text(title) }.labelsHidden().frame(minWidth: 120, maxWidth: 260)
                Text("\(Int(value.rounded()))\(unit)").monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
            }
        }
    }
}

struct FeelRows: View {
    @Binding var feel: Feel

    var body: some View {
        SliderRow("Rotation", value: Binding(get: { Double(feel.rotation) }, set: { feel.rotation = Int(($0 / 10).rounded()) * 10 }), in: 270...900, unit: "°")
        SliderRow("Strength", value: $feel.strength)
    }
}

/// Loads one picture, from this Mac if it is there.
@MainActor
final class ArtLoader: ObservableObject {
    @Published var image: NSImage?

    func load(_ id: Int, _ kind: Artwork.Kind) async {
        guard Artwork.local(id, kind) == nil else { return }
        image = await Artwork.download(id, kind)
    }
}

struct Art: View {
    let id: Int
    let kind: Artwork.Kind
    @StateObject private var loader = ArtLoader()

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay { if let image = Artwork.local(id, kind) ?? loader.image { Image(nsImage: image).resizable().scaledToFill() } }
            .clipped()
            .task(id: id) { await loader.load(id, kind) }
    }
}

/// The cover of a game, or the icon of a program.
struct Cover: View {
    let game: GameEntry

    var body: some View {
        if let id = game.steam {
            Art(id: id, kind: .cover)
        } else {
            Rectangle().fill(.quaternary).overlay {
                if let path = game.path {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit().padding()
                } else {
                    Image(systemName: "gamecontroller").font(.largeTitle).foregroundStyle(.secondary)
                }
            }
        }
    }
}

enum Controls {
    /// In the order of the settings file. Buttons nobody has pressed yet have only a number.
    static let names = ["Left Paddle", "Right Paddle", "X", "Button 4", "A", "Button 6", "Button 7", "Button 8", "B", "Y",
                        "Button 11", "Button 12", "Button 13", "D-pad Up", "D-pad Right", "D-pad Down", "D-pad Left"]
    static let named = [0, 1, 4, 8, 2, 9, 13, 15, 16, 14], unnamed = [3, 5, 6, 7, 10, 11, 12]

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

extension Model {
    var statusTitle: String {
        if let busy { return busy }
        switch mode {
        case .joystick: return "Connected"
        case .powerOn: return "Asleep"
        case .switching: return "Waking Up"
        case .missing: return "Not Connected"
        }
    }

    var statusDetail: String {
        switch mode {
        case .joystick where keysAreOn && !keyboardAllowed: return "Keyboard mode needs your permission."
        case .joystick: return keysAreOn ? "Keyboard mode is on." : "Ready to use."
        case .powerOn where steamRuns: return "Quit Steam, then unplug the wheel and plug it back in."
        case .powerOn where autoSwitch: return "It wakes up in a few seconds. Keep your hands off, it may spin."
        case .powerOn: return "Keep your hands off when you wake it, it may spin."
        case .switching: return "Keep your hands off, it may spin."
        case .missing: return "Connect the power adapter, then the USB cable."
        }
    }

    func summary(_ game: GameEntry) -> String {
        if state.usesKeys(game) { return "Keyboard" }
        switch game.route {
        case .plugin: return "Force Feedback"
        case .windows: return "Windows"
        case .mac, .keys: return "Mac"
        }
    }
}
