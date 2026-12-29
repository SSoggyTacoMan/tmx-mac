import SwiftUI

/// The small panel behind the menu bar item: what you want to reach without leaving a game. Laid out like Control Center.
struct MenuBarPanel: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            WheelTile(model: model, wheel: model.wheel)
            module { game }
            HStack(spacing: 10) {
                forces
                keyboard
            }
            module { strength }
            module { rotation }
            footer
        }
        .padding(12)
        .frame(width: 320)
    }

    private func module(@ViewBuilder content: () -> some View) -> some View { content().menuModule() }

    // MARK: The game

    private var game: some View {
        HStack(spacing: 8) {
            Menu {
                Button("None") { model.active = nil }
                Divider()
                ForEach(model.library.filter { $0.isInstalled || model.state.games[$0.id] != nil }) { game in Button(game.name) { model.active = game } }
            } label: {
                HStack(spacing: 12) {
                    if let game = model.active {
                        Cover(game: game).frame(width: 40, height: 60).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    } else {
                        Image(systemName: "gamecontroller").font(.title2).foregroundStyle(.secondary).frame(width: 40, height: 40)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.active?.name ?? "No Game").fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.leading)
                        HStack(spacing: 4) {
                            Text(model.active == nil ? "Choose one" : model.activeIsRunning ? "Playing" : "Selected")
                            if !model.activeIsRunning { Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .disabled(model.activeIsRunning)
            if let game = model.active, game.isInstalled, !model.activeIsRunning {
                Button { model.play(game) } label: { Image(systemName: "play.fill").frame(width: 34, height: 34).background(.tint, in: Circle()).foregroundStyle(.white) }
                    .buttonStyle(.plain).help("Play \(game.name)").accessibilityLabel("Play")
            }
        }
    }

    // MARK: Switches

    private var forces: some View {
        SwitchTile(symbol: "waveform.path", title: "Forces", state: model.forcesPaused ? "Paused" : "On", isOn: !model.forcesPaused) { model.forcesPaused.toggle() }
            .help(model.forcesPaused ? "Turn the forces back on" : "Pause all forces until you turn them back on, or the game ends")
    }

    private var keyboard: some View {
        let possible = model.active.map { $0.route != .plugin } ?? false, needsPermission = model.keysAreOn && !model.keyboardAllowed
        return SwitchTile(symbol: "keyboard", title: "Keyboard", state: needsPermission ? "Allow…" : model.keysAreOn ? "On" : possible ? "Off" : "Not needed", isOn: model.keysAreOn && !needsPermission) {
            guard let game = model.active else { return }
            if needsPermission { KeyboardDriver.askForPermission() } else { model.useKeys(!model.keysAreOn, for: game) }
        }
        .disabled(!possible)
        .help("The wheel presses keys, for games that don't support wheels")
    }

    // MARK: Sliders

    @ViewBuilder private var strength: some View {
        Group {
            if model.active == nil || model.gameSendsForces {
                slider("Strength", "\(Int(model.chosenFeel.strength))%", Binding(get: { model.chosenFeel.strength }, set: { new in model.adjust { $0.strength = new } }), 0...100)
            } else { // this game sends no forces, so centring is all there is
                slider("Centring", "\(Int(model.state.centring))%", $model.state.centring, 0...100)
            }
        }
        .disabled(model.forcesPaused)
        .opacity(model.forcesPaused ? 0.45 : 1)
    }

    private var rotation: some View {
        VStack(spacing: 9) {
            slider("Rotation", "\(model.chosenFeel.rotation)°",
                   Binding(get: { Double(model.chosenFeel.rotation) }, set: { new in model.adjust { $0.rotation = Int((new / 10).rounded()) * 10 } }), 270...Double(model.kind.furthest))
            HStack(spacing: 6) {
                ForEach([360, 540, 720, model.kind.furthest], id: \.self) { degrees in
                    let isNow = model.chosenFeel.rotation == degrees
                    Button { model.adjust { $0.rotation = degrees } } label: {
                        Text("\(degrees)°").font(.callout.weight(.medium).monospacedDigit()).frame(maxWidth: .infinity).padding(.vertical, 5)
                            .background(isNow ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.08)), in: Capsule())
                            .foregroundStyle(isNow ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isNow ? .isSelected : [])
                }
            }
        }
    }

    private func slider(_ title: String, _ value: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).fontWeight(.semibold)
                Spacer()
                Text(value).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: binding, in: range) { Text(title) }.labelsHidden()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 4) {
            Button("Open Control Panel") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .capsuleButtons()
            Spacer()
            SettingsButton()
            Button { NSApp.terminate(nil) } label: { FooterIcon(symbol: "power") }.buttonStyle(.plain).help("Quit").accessibilityLabel("Quit")
        }
    }
}

private extension View {
    func menuModule() -> some View {
        padding(13).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// The wheel itself, as it is turned right now.
private struct WheelTile: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    var body: some View {
        let degrees = (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2, ready = model.mode == .joystick
        HStack(spacing: 14) {
            WheelView(degrees: degrees, input: wheel.input, calibration: model.state.calibration, isPaused: model.setup != nil || model.showsCalibration)
                .frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.kind.name).font(.headline)
                HStack(spacing: 5) {
                    Circle().fill(ready ? Color.green : model.mode == .missing ? .gray : .orange).frame(width: 7, height: 7)
                    Text(model.statusTitle).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                if ready, wheel.input != nil {
                    Text("\(Int(degrees.rounded()))°").font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                } else if model.busy == nil {
                    Text(model.statusDetail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if model.mode == .powerOn, !model.autoSwitch, !model.steamRuns { Button("Wake Wheel") { model.switchNow() }.capsuleButtons().padding(.top, 3) }
                }
            }
            Spacer(minLength: 0)
        }
        .menuModule()
    }
}

/// A round button with its state beside it, as in Control Center.
private struct SwitchTile: View {
    let symbol: String, title: String, state: String, isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .frame(width: 34, height: 34).background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.10)), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold)
                    Text(state).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .menuModule()
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(state)
        .accessibilityAddTraits(.isButton)
    }
}

private struct FooterIcon: View {
    let symbol: String
    var body: some View { Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).frame(width: 30, height: 28).contentShape(Rectangle()) }
}

private struct SettingsButton: View {
    var body: some View {
        Group {
            if #available(macOS 14, *) { Opener() } else {
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                } label: { FooterIcon(symbol: "gearshape") }
            }
        }
        .buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
    }

    @available(macOS 14, *)
    private struct Opener: View {
        @Environment(\.openSettings) private var openSettings
        var body: some View {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            } label: { FooterIcon(symbol: "gearshape") }
        }
    }
}
