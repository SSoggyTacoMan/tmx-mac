import SwiftUI

struct WheelPage: View {
    @ObservedObject var model: Model

    var body: some View {
        content
            .navigationTitle(model.kind.name)
            .navigationSubtitle(model.statusTitle)
            .toolbar {
                if model.mode == .powerOn, !model.autoSwitch {
                    ToolbarItem { Button("Wake Wheel") { model.switchNow() }.disabled(model.steamRuns || model.busy != nil) }
                }
                ToolbarItem {
                    Menu {
                        Section("Test") {
                            ForEach(Motor.Test.allCases) { test in
                                Button(test.rawValue, systemImage: test.symbol) {
                                    if model.warnedAboutMoving { model.test(test) } else { model.askingToTest = test }
                                }
                            }
                        }
                        Button("Loosen Wheel", systemImage: "lock.open.rotation") { model.loosen() }
                    } label: {
                        Label("Motor", systemImage: motorSymbol).labelStyle(.titleAndIcon).padding(.leading, 5)
                    }
                    .help("Test the motor, or loosen a stiff wheel")
                    .disabled(model.mode != .joystick || model.busy != nil || model.runningTest != nil)
                }
                ToolbarItem {
                    Button("Details", systemImage: "sidebar.trailing") { withAnimation(.smooth) { model.showsInspector.toggle() } }.help("Show or hide the details")
                }
            }
            .clearTitleBar()
    }

    private var content: some View {
        HStack(spacing: 0) {
            LiveWheel(model: model, wheel: model.wheel).frame(maxWidth: .infinity, maxHeight: .infinity)
            if model.showsInspector {
                // Scrolls only in a small window: the system shades the title bar above everything that can scroll.
                ViewThatFits(in: .vertical) {
                    cards
                    ScrollView { cards }.scrollIndicators(.never).unclipped()
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .frame(width: 296)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .background { Backdrop(game: model.active) }
    }

    private var cards: some View {
        GlassGroup {
            VStack(spacing: 14) {
                GameCard(model: model)
                PedalCard(wheel: model.wheel, calibration: model.state.calibration)
                CalibrationCard(model: model)
            }
            .padding([.trailing, .bottom, .top], 16)
            .padding(.leading, 6)
        }
    }
}

private struct LiveWheel: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    var body: some View {
        let degrees = (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2
        VStack(spacing: 14) {
            WheelView(degrees: degrees, input: wheel.input, calibration: model.state.calibration, isPaused: model.setup != nil || model.showsCalibration)
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 620)
            Group {
                if let test = model.runningTest {
                    HStack(spacing: 14) {
                        Text(test.explanation)
                        Button("Stop") { model.stopTest() }.keyboardShortcut(.cancelAction).capsuleButtons()
                    }
                    .padding(.leading, 20).padding(.trailing, 10).padding(.vertical, 9)
                    .glass(Capsule())
                } else if wheel.input != nil {
                    Text("\(Int(degrees.rounded()))°").font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                        .frame(minWidth: 66).padding(.horizontal, 16).padding(.vertical, 8)
                        .glass(Capsule())
                } else {
                    VStack(spacing: 2) {
                        Text(model.statusTitle).font(.headline)
                        Text(model.statusDetail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24).padding(.vertical, 12)
                    .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
            .frame(minHeight: 56)
        }
        .padding(20)
    }
}

private struct GameCard: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let game = model.active {
                Button { model.open(game) } label: {
                    HStack(spacing: 13) {
                        Cover(game: game).frame(width: 52, height: 78).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.activeIsRunning ? "Playing" : "Selected").font(.subheadline).foregroundStyle(.secondary)
                            Text(game.name).font(.headline).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                HStack(spacing: 10) {
                    fact("Rotation", "\(model.feel.rotation)°")
                    fact("Strength", "\(Int(model.feel.strength))%")
                }
                if !model.activeIsRunning { Button("Stop Using") { model.active = nil }.capsuleButtons() }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("No Game Running").font(.headline)
                    Text("Start one, and its settings apply by themselves.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Button("Choose a Game…") { model.page = .games }.capsuleButtons()
            }
        }
        .glassCard()
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
            Text(name).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct PedalCard: View {
    @ObservedObject var wheel: LiveInput
    let calibration: Calibration

    var body: some View {
        let input = wheel.input ?? WheelInput()
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                pedal("Brake", .brake, input)
                pedal("Accelerator", .gas, input)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Buttons").font(.subheadline).foregroundStyle(.secondary)
                Text(Controls.names.indices.filter(input.isPressed).map { Controls.name($0, calibration) }.joined(separator: ", ").ifEmpty("None pressed"))
                    .lineLimit(2, reservesSpace: true)
            }
            .accessibilityElement(children: .combine)
        }
        .glassCard()
    }

    private func pedal(_ name: String, _ part: PedalModel.Part, _ input: WheelInput) -> some View {
        let value = part == .brake ? input.brake : input.gas
        return VStack(spacing: 2) {
            PedalView(part: part, input: wheel.input).frame(height: 128)
            Text("\(Int((value * 100).rounded()))%").font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
            Text(name).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

private struct CalibrationCard: View {
    @ObservedObject var model: Model

    var body: some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Calibration").font(.headline)
                Group { if let date = model.state.calibration.date { Text(date, format: .dateTime.day().month().year()) } else { Text("Not done yet") } }
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Start…") { model.showsCalibration = true }.capsuleButtons().disabled(model.mode != .joystick || model.busy != nil)
                .accessibilityLabel("Calibrate the wheel")
        }
        .glassCard()
    }
}

extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
