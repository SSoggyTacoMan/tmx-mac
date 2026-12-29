import SwiftUI

struct WheelPage: View {
    @ObservedObject var model: Model

    var body: some View {
        content
            .navigationTitle("Wheel")
            .navigationSubtitle(model.statusTitle)
            .toolbar {
                if model.mode == .powerOn, !model.autoSwitch {
                    ToolbarItem { Button("Wake Wheel") { model.switchNow() }.disabled(model.steamRuns || model.busy != nil) }
                }
                ToolbarItem {
                    Menu("Motor", systemImage: "waveform.path") {
                        Section("Test") {
                            ForEach(Motor.Test.allCases) { test in
                                Button(test.rawValue, systemImage: test.symbol) {
                                    if model.warnedAboutMoving { model.test(test) } else { model.askingToTest = test }
                                }
                            }
                        }
                        Button("Loosen Wheel", systemImage: "lock.open.rotation") { model.loosen() }
                    }
                    .labelStyle(.titleAndIcon)
                    .help("Test the motor, or loosen a stiff wheel")
                    .disabled(model.mode != .joystick || model.busy != nil || model.runningTest != nil)
                }
                ToolbarItem {
                    Button("Inspector", systemImage: "sidebar.trailing") { model.showsInspector.toggle() }.help("Show or hide the details")
                }
            }
    }

    @ViewBuilder private var content: some View {
        let wheel = LiveWheel(model: model, wheel: model.wheel).frame(maxWidth: .infinity, maxHeight: .infinity)
        if #available(macOS 14, *) {
            wheel.inspector(isPresented: $model.showsInspector) { details.inspectorColumnWidth(min: 260, ideal: 290, max: 360) }
        } else {
            HStack(spacing: 0) {
                wheel
                if model.showsInspector { details.frame(width: 290) }
            }
        }
    }

    private var details: some View {
        Form {
            if !model.state.guideDone { SetupSection(model: model) }
            GameSection(model: model)
            PedalSection(wheel: model.wheel)
        }
        .formStyle(.grouped)
    }
}

private struct LiveWheel: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    var body: some View {
        let degrees = (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2
        VStack(spacing: 10) {
            WheelView(degrees: degrees, input: wheel.input).aspectRatio(1, contentMode: .fit).frame(maxWidth: 620)
            VStack(spacing: 2) {
                if let test = model.runningTest {
                    HStack(spacing: 14) {
                        Text(test.explanation)
                        Button("Stop") { model.stopTest() }.keyboardShortcut(.cancelAction)
                    }
                    .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 8)
                    .floatingGlass()
                } else if wheel.input != nil {
                    Text("\(Int(degrees.rounded()))°").font(.title.weight(.medium).monospacedDigit())
                } else {
                    Text(model.statusTitle).font(.title2.weight(.medium))
                    Text(model.statusDetail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .frame(height: 50)
        }
        .padding(20)
    }
}

private struct PedalSection: View {
    @ObservedObject var wheel: LiveInput

    var body: some View {
        let input = wheel.input ?? WheelInput()
        Section("Pedals") {
            LabeledContent("Accelerator") { ProgressView(value: input.gas).frame(width: 130) }
            LabeledContent("Brake") { ProgressView(value: input.brake).frame(width: 130) }
        }
        Section("Buttons") {
            LabeledContent("Pressed") {
                Text((Controls.named + Controls.unnamed).filter(input.isPressed).map { Controls.names[$0] }.joined(separator: ", ").ifEmpty("None"))
            }
        }
    }
}

private struct GameSection: View {
    @ObservedObject var model: Model

    var body: some View {
        Section("Game") {
            if let game = model.active {
                Button { model.open(game) } label: {
                    HStack(spacing: 10) {
                        Cover(game: game).frame(width: 36, height: 54).clipShape(RoundedRectangle(cornerRadius: 5))
                        VStack(alignment: .leading) {
                            Text(game.name)
                            Text(model.activeIsRunning ? "Playing" : "Selected").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                LabeledContent("Rotation", value: "\(model.feel.rotation)°")
                LabeledContent("Strength", value: "\(Int(model.feel.strength))%")
                if !model.activeIsRunning { Button("Stop Using") { model.active = nil } }
            } else {
                Text("Start a game, and its settings apply by themselves.").foregroundStyle(.secondary)
                Button("Choose a Game…") { model.page = .games }
            }
        }
    }
}

/// What to do the first time.
private struct SetupSection: View {
    @ObservedObject var model: Model

    var body: some View {
        let connected = model.mode == .joystick, game = model.places.contains(where: \.installed)
        Section {
            step("Wake the wheel automatically", done: model.autoSwitch) {
                Button("Turn On") { model.install("agent", title: "Turning On") }.disabled(model.busy != nil)
            }
            step("Quit Steam, then connect the wheel", done: connected) { EmptyView() }
            step("Set up a game", done: game) { Button("Games") { model.page = .games } }
        } header: {
            HStack {
                Text("Get Started")
                Spacer()
                Button(model.autoSwitch && connected && game ? "Done" : "Hide") { model.state.guideDone = true }.buttonStyle(.link)
            }
        } footer: {
            Text("Keep your hands off the wheel for 15 seconds after you connect it. It may spin.").foregroundStyle(.secondary)
        }
    }

    private func step(_ title: String, done: Bool, @ViewBuilder button: () -> some View) -> some View {
        HStack {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
            Text(title)
            Spacer()
            if !done { button() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : "To do")
    }
}

extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
