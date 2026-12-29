import SwiftUI

/// The small panel behind the menu bar item: what you want to reach without leaving a game.
struct MenuBarPanel: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Thrustmaster TMX").font(.headline)
                    Text(model.statusTitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: model.mode == .joystick ? "steeringwheel" : "steeringwheel.slash").font(.title2)
                    .foregroundStyle(model.mode == .joystick ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            if model.mode != .joystick { Text(model.statusDetail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            Menu {
                Button("None") { model.active = nil }
                Divider()
                ForEach(model.library.filter { $0.isInstalled || model.state.games[$0.id] != nil }) { game in Button(game.name) { model.active = game } }
            } label: {
                HStack(spacing: 10) {
                    if let game = model.active { Cover(game: game).frame(width: 30, height: 45).clipShape(RoundedRectangle(cornerRadius: 4)) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.active?.name ?? "No Game").lineLimit(1)
                        Text(model.active == nil ? "Choose one" : model.activeIsRunning ? "Playing" : "Selected").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .disabled(model.activeIsRunning)
            slider("Strength", "\(Int(model.feel.strength))%", Binding(get: { model.feel.strength }, set: { new in model.adjust { $0.strength = new } }), 0...100)
            slider("Rotation", "\(model.feel.rotation)°", Binding(get: { Double(model.feel.rotation) },
                                                                set: { new in model.adjust { $0.rotation = Int((new / 10).rounded()) * 10 } }), 270...900)
            Divider()
            HStack {
                Button("Open TMX Control Panel") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 290)
    }

    private func slider(_ title: String, _ value: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(value).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: binding, in: range) { Text(title) }.labelsHidden()
        }
    }
}
