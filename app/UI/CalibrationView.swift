import SwiftUI

/// The steps themselves, for the assistant and for the window of their own.
struct CalibrationView: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    init(model: Model) { (self.model, wheel) = (model, model.wheel) }

    var body: some View {
        let steps = model.calibrator
        VStack(spacing: 14) {
            WheelView(degrees: (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2, input: wheel.input,
                      calibration: steps?.result ?? model.state.calibration, asked: steps?.completed == nil ? steps?.place : nil)
                .frame(width: 290, height: 290)
            if let steps {
                Text(steps.step == .finished ? " " : "Step \(steps.step.rawValue + 1) of \(Calibrator.Step.finished.rawValue)").font(.callout).foregroundStyle(.secondary)
                words(for: steps)
                action(for: steps).frame(height: 52)
                Text(problem(steps) ?? " ").foregroundStyle(.orange).multilineTextAlignment(.center).frame(height: 36, alignment: .top)
            } else {
                Text("Calibrate the Wheel").font(.title2.weight(.semibold))
                Text(model.calibrationProblem ?? (model.busy == nil ? "Set the centre, the pedals and the buttons." : "Getting the wheel ready…")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if model.busy != nil { ProgressView().controlSize(.small) } else { Button(model.calibrationProblem == nil ? "Start" : "Try Again") { model.startCalibration() }.controlSize(.large) }
                Spacer(minLength: 0)
            }
        }
        .frame(width: 440, height: 520, alignment: .top)
        .onAppear { if model.calibrator == nil { model.startCalibration() } }
    }

    private func words(for steps: Calibrator) -> some View {
        let (title, detail) = text(steps)
        return VStack(spacing: 4) {
            Text(title).font(.title2.weight(.semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 66, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    private func text(_ steps: Calibrator) -> (String, String) {
        switch steps.step {
        case .centre: return ("Hold the Wheel Straight", "Line it up by eye, with the logo upright. Then click Set Centre.")
        case .turn: return ("Turn It Left, Then Right", "Until both bars are full. The wheel on the screen should follow.")
        case .gas: return ("Press the Accelerator", "All the way down, then let go.")
        case .brake: return ("Press the Brake", "All the way down, then let go.")
        case .buttons:
            let number = steps.place.flatMap { ButtonPlace.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 1
            return ("Press the Blue Button", "\(steps.place?.name ?? ""), \(number) of \(ButtonPlace.allCases.count). This teaches the app which button is which.")
        case .finished: return ("Calibration Complete", summary(steps.result))
        }
    }

    private func summary(_ c: Calibration) -> String {
        let off = abs(c.centre) < 0.5 ? "The centre was already right." : "The centre was \(String(format: "%.1f", abs(c.centre)))° to the \(c.centre < 0 ? "left" : "right")."
        // The motor knows only the wheel's own centre, and pulls towards that.
        let motor = abs(c.centre) < 4 ? "" : " The motor still pulls towards the old one. To fix that too, connect the wheel again with your hands off, then calibrate again."
        return "\(off)\(motor) \(c.buttons.count) of \(ButtonPlace.allCases.count) extra buttons are known."
    }

    @ViewBuilder private func action(for steps: Calibrator) -> some View {
        if steps.completed != nil {
            Label("Got it", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
        } else {
            switch steps.step {
            case .centre: Button("Set Centre") { model.setCentre() }.controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            case .turn:
                HStack(spacing: 12) {
                    Text("Left")
                    ProgressView(value: steps.left).frame(width: 110).scaleEffect(x: -1) // fills towards the left
                    ProgressView(value: steps.right).frame(width: 110)
                    Text("Right")
                }
            case .gas, .brake: ProgressView(value: steps.pressed).frame(width: 260)
            case .buttons: Button("Skip the Remaining Buttons") { model.calibrator?.skipAllButtons() }.buttonStyle(.link)
            case .finished: Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
            }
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

/// Going back and skipping are the same everywhere.
struct CalibrationSteps: View {
    @ObservedObject var model: Model

    var body: some View {
        if let steps = model.calibrator, steps.step != .finished {
            if steps.step != .centre { Button("Previous Step") { model.calibrator?.back() } }
            Button("Skip Step") { model.calibrator?.skip() }.disabled(steps.completed != nil)
        }
    }
}

struct CalibrationSheet: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            CalibrationView(model: model).padding(.top, 24).padding(.horizontal, 40)
            Divider()
            HStack {
                let finished = model.calibrator?.step == .finished
                Button("Cancel", role: .cancel) { model.showsCalibration = false }.keyboardShortcut(.cancelAction)
                Spacer()
                CalibrationSteps(model: model)
                if finished {
                    Button("Save") {
                        model.saveCalibration()
                        model.showsCalibration = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: 560)
    }
}
