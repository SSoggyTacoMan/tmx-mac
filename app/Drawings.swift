import SwiftUI

struct PedalBar: View {
    let name: String
    var value: Double
    var color: Color

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { area in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 6).fill(.quaternary)
                    RoundedRectangle(cornerRadius: 6).fill(color).frame(height: area.size.height * value)
                }
            }
            .frame(width: 34)
            Text(name).font(.caption)
            Text("\(Int((value * 100).rounded()))%").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

/// A control on the wheel, lit while it is pressed.
struct ControlLight: View {
    let text: String
    var pressed: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .frame(minWidth: 20, minHeight: 24)
            .padding(.horizontal, 7)
            .background(pressed ? Color.accentColor : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(pressed ? .white : .primary)
    }
}

enum Controls {
    /// In the order of the settings file. Buttons nobody has pressed yet have only a number.
    static let names = ["Left paddle", "Right paddle", "X", "Button 4", "A", "Button 6", "Button 7", "Button 8", "B", "Y",
                        "Button 11", "Button 12", "Button 13", "D-pad up", "D-pad right", "D-pad down", "D-pad left"]

    /// The game's own names for its actions, with something readable.
    static let actions: [(name: String, title: String)] = [
        ("", "Nothing"), ("geardown", "Gear down"), ("gearup", "Gear up"), ("activate", "Activate"), ("engine", "Engine"),
        ("parkingbrake", "Parking brake"), ("light", "Lights"), ("hblight", "High beam"), ("lighthorn", "Flash lights"),
        ("horn", "Horn"), ("airhorn", "Air horn"), ("wipers", "Wipers"), ("lblinker", "Left blinker"),
        ("rblinker", "Right blinker"), ("flasher4way", "Hazard lights"), ("beacon", "Beacon"),
        ("cruiectrl", "Cruise control"), ("cruiectrlinc", "Cruise faster"), ("cruiectrldec", "Cruise slower"),
        ("cruiectrlres", "Cruise resume"), ("motorbrake", "Engine brake"), ("retarderup", "Retarder up"),
        ("retarderdown", "Retarder down"), ("trailerbrake", "Trailer brake"), ("diflock", "Differential lock"),
        ("liftaxle", "Lift axle"), ("attach", "Attach trailer"), ("camcycle", "Next camera"), ("cam1", "Inside camera"),
        ("cam2", "Chase camera"), ("camreset", "Reset camera"), ("lookleft", "Look left"), ("lookright", "Look right"),
        ("navmap", "Map"), ("menu", "Menu"), ("quicksave", "Quick save"), ("photo_mode", "Photo mode"),
    ]
}
