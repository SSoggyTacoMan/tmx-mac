import SwiftUI

/// A slider in a form, with its value at the end, and what it does in a few plain words.
struct SliderRow: View {
    let title: String
    let detail: String?
    @Binding var value: Double
    var range = 0.0...100.0
    var unit = "%"

    init(_ title: String, _ detail: String? = nil, value: Binding<Double>, in range: ClosedRange<Double> = 0...100, unit: String = "%") {
        (self.title, self.detail, _value, self.range, self.unit) = (title, detail, value, range, unit)
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Slider(value: $value, in: range) { Text(title) }.labelsHidden().frame(minWidth: 120, maxWidth: 260)
                Text("\(Int(value.rounded()))\(unit)").monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
            }
        } label: {
            Text(title)
            if let detail { Text(detail) }
        }
    }
}

struct FeelRows: View {
    @Binding var feel: Feel
    let kind: WheelKind

    var body: some View {
        SliderRow("Rotation", value: Binding(get: { Double(feel.rotation) }, set: { feel.rotation = Int(($0 / 10).rounded()) * 10 }), in: 270...Double(kind.furthest), unit: "°")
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

    var menuSymbol: String {
        switch mode {
        case .joystick: return "steeringwheel"
        case .powerOn, .switching: return "steeringwheel.exclamationmark"
        case .missing: return "steeringwheel.slash"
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
