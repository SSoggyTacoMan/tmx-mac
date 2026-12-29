import SwiftUI

/// The steps themselves, for the assistant and for the window of their own.
struct CalibrationView: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    init(model: Model) { (self.model, wheel) = (model, model.wheel) }

    var body: some View {
        let steps = model.calibrator
        VStack(spacing: 18) {
            ZStack {
                if steps?.step == .gas || steps?.step == .brake {
                    PedalView(input: wheel.input, asked: steps?.completed == nil ? steps?.step : nil).transition(.opacity)
                } else {
                    WheelView(degrees: (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2, input: wheel.input,
                              calibration: steps?.result ?? model.state.calibration, asked: steps?.completed == nil ? steps?.place : nil).transition(.opacity)
                }
            }
            .frame(width: 320, height: 300)
            .animation(.smooth(duration: 0.3), value: steps?.step)
            Group {
                if let steps {
                    VStack(spacing: 12) {
                        words(for: steps)
                        action(for: steps).frame(height: 56)
                        if let problem = problem(steps) {
                            Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Text("Calibrate the Wheel").font(.title2.weight(.semibold))
                        Text(model.calibrationProblem ?? (model.busy == nil ? "Set the centre, the pedals and the buttons." : "Getting the wheel ready…"))
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if model.busy != nil { ProgressView().controlSize(.small) } else {
                            Button(model.calibrationProblem == nil ? "Start" : "Try Again") { model.startCalibration() }.controlSize(.large).capsuleButtons()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150)
            .padding(18)
            .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .animation(.smooth(duration: 0.25), value: steps?.step)
            Spacer(minLength: 0)
        }
        .onAppear { if model.calibrator == nil { model.startCalibration() } }
    }

    private func words(for steps: Calibrator) -> some View {
        let (title, detail) = text(steps)
        return VStack(spacing: 4) {
            if steps.step != .finished {
                Text("Step \(steps.step.rawValue + 1) of \(steps.stepCount)").font(.subheadline.weight(.medium)).foregroundStyle(.tint)
            }
            Text(title).font(.title2.weight(.semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func text(_ steps: Calibrator) -> (String, String) {
        switch steps.step {
        case .centre: return ("Hold the Wheel Straight", "Line it up by eye, with the logo upright. Then click Set Centre.")
        case .turn: return ("Turn It Left, Then Right", "Until both rings are full. The wheel on the screen should follow.")
        case .gas: return ("Press the Accelerator", "The blue pedal, all the way down. Then let go.")
        case .brake: return ("Press the Brake", "The blue pedal, all the way down. Then let go.")
        case .buttons:
            return ("Press the Blue Button", "\(steps.place?.name ?? ""). This teaches the app which button is which.")
        case .finished: return ("Calibration Complete", summary(steps.result))
        }
    }

    private func summary(_ c: Calibration) -> String {
        let off = abs(c.centre) < 0.5 ? "The centre was already right." : "The centre was \(String(format: "%.1f", abs(c.centre)))° to the \(c.centre < 0 ? "left" : "right")."
        // The motor knows only the wheel's own centre, and pulls towards that.
        let motor = abs(c.centre) < 4 ? "" : " The motor still pulls towards the old one. To fix that too, connect the wheel again with your hands off, then calibrate again."
        if c.kind == .t150 { return "\(off)\(motor)" }
        return "\(off)\(motor) \(c.buttons.count) of \(ButtonPlace.allCases.count) extra buttons are known."
    }

    @ViewBuilder private func action(for steps: Calibrator) -> some View {
        if steps.completed != nil {
            Label("Got it", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
        } else {
            switch steps.step {
            case .centre: Button("Set Centre") { model.setCentre() }.controlSize(.large).glassButton(prominent: true).keyboardShortcut(.defaultAction)
            case .turn:
                HStack(spacing: 26) {
                    side("Left", "arrow.counterclockwise", steps.left)
                    side("Right", "arrow.clockwise", steps.right)
                }
            case .gas, .brake: Dial(name: "Pedal", value: steps.pressed) { Text("\(Int((steps.pressed * 100).rounded()))") }
            case .buttons:
                let number = steps.place.flatMap { ButtonPlace.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 1
                Text("\(number) of \(ButtonPlace.allCases.count)").font(.title3.monospacedDigit()).foregroundStyle(.secondary)
            case .finished: Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
            }
        }
    }

    @ViewBuilder private func side(_ name: String, _ symbol: String, _ value: Double) -> some View {
        if value >= 1 {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green).frame(width: 52).accessibilityLabel("\(name), done")
        } else {
            Dial(name: name, value: value) { Image(systemName: symbol) }.frame(width: 52)
        }
    }

    private func problem(_ steps: Calibrator) -> String? {
        switch steps.problem {
        case nil: return nil
        case .centreIsFarOff: return "That is more than \(FFB_CENTRE_MAX)° off. Disconnect the wheel and connect it again with your hands off. It then finds its own centre."
        case .wrongPedal: return "That was the other pedal."
        case .pedalsAreSwapped: return "The wheel has its pedals swapped. Press MODE on its base, so that the light turns red."
        case .knownButton(let button): return "That was \(Controls.name(button, steps.result)). Press the one that is blue."
        }
    }
}

struct CalibrationSheet: View {
    @ObservedObject var model: Model

    var body: some View {
        let step = model.calibrator?.step
        VStack(spacing: 14) {
            CalibrationView(model: model)
            GlassGroup {
                HStack(spacing: 10) {
                    Button("Cancel", role: .cancel) { model.showsCalibration = false }.keyboardShortcut(.cancelAction).glassButton()
                    Spacer()
                    if let step {
                        if step != .centre { Button("Back") { model.calibrator?.back() }.glassButton() }
                        if step != .finished {
                            Button("Skip Step") { model.skipCalibrationStep() }.glassButton().disabled(model.calibrator?.completed != nil)
                        } else {
                            Button("Save") {
                                model.saveCalibration()
                                model.showsCalibration = false
                            }
                            .glassButton(prominent: true).keyboardShortcut(.defaultAction)
                        }
                    }
                }
                .controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 560, height: 640)
        .background { Backdrop() }
    }
}
