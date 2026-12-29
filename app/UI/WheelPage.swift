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
            GameSection(model: model)
            PedalSection(wheel: model.wheel, calibration: model.state.calibration)
            CalibrationSection(model: model)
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
            WheelView(degrees: degrees, input: wheel.input, calibration: model.state.calibration, isPaused: model.setup != nil || model.showsCalibration).aspectRatio(1, contentMode: .fit).frame(maxWidth: 620)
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
    let calibration: Calibration

    var body: some View {
        let input = wheel.input ?? WheelInput()
        Section("Pedals") {
            LabeledContent("Accelerator") { ProgressView(value: input.gas).frame(width: 130) }
            LabeledContent("Brake") { ProgressView(value: input.brake).frame(width: 130) }
        }
        Section("Buttons") {
            LabeledContent("Pressed") {
                Text(Controls.names.indices.filter(input.isPressed).map { Controls.name($0, calibration) }.joined(separator: ", ").ifEmpty("None"))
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

private struct CalibrationSection: View {
    @ObservedObject var model: Model

    var body: some View {
        Section("Calibration") {
            LabeledContent("Calibrated") {
                if let date = model.state.calibration.date { Text(date, format: .dateTime.day().month().year()) } else { Text("Not Yet") }
            }
            Button("Calibrate…") { model.showsCalibration = true }.disabled(model.mode != .joystick || model.busy != nil)
        }
    }
}

extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
