import SwiftUI

/// The small panel behind the menu bar item: what you want to reach without leaving a game.
struct MenuBarPanel: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            module {
                HStack(spacing: 11) {
                    Image(systemName: model.mode == .joystick ? "steeringwheel" : "steeringwheel.slash").font(.system(size: 17, weight: .medium))
                        .foregroundStyle(model.mode == .joystick ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: 36, height: 36)
                        .background(model.mode == .joystick ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.kind.name).font(.headline)
                        Text(model.mode == .joystick ? model.statusTitle : model.statusDetail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
            module { game }
            module {
                slider("Strength", "\(Int(model.feel.strength))%", ("minus", "plus"),
                       Binding(get: { model.feel.strength }, set: { new in model.adjust { $0.strength = new } }), 0...100)
            }
            module {
                slider("Rotation", "\(model.feel.rotation)°", ("arrow.counterclockwise", "arrow.clockwise"),
                       Binding(get: { Double(model.feel.rotation) }, set: { new in model.adjust { $0.rotation = Int((new / 10).rounded()) * 10 } }), 270...Double(model.kind.furthest))
            }
            HStack {
                Button("Open Control Panel") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .capsuleButtons()
            .padding(.top, 2)
        }
        .padding(12)
        .frame(width: 304)
    }

    private func module(@ViewBuilder content: () -> some View) -> some View {
        content().padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var game: some View {
        Menu {
            Button("None") { model.active = nil }
            Divider()
            ForEach(model.library.filter { $0.isInstalled || model.state.games[$0.id] != nil }) { game in Button(game.name) { model.active = game } }
        } label: {
            HStack(spacing: 11) {
                if let game = model.active { Cover(game: game).frame(width: 36, height: 54).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.active?.name ?? "No Game").fontWeight(.medium).lineLimit(1)
                    Text(model.active == nil ? "Choose one" : model.activeIsRunning ? "Playing" : "Selected").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .disabled(model.activeIsRunning)
    }

    private func slider(_ title: String, _ value: String, _ symbols: (String, String), _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                Text(value).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: binding, in: range) { Text(title) } minimumValueLabel: { Image(systemName: symbols.0) } maximumValueLabel: { Image(systemName: symbols.1) }
                .labelsHidden().foregroundStyle(.secondary)
        }
    }
}
