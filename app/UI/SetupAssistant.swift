import SwiftUI

/// The first start, one thing at a time.
struct SetupAssistant: View {
    @ObservedObject var model: Model

    var body: some View {
        let step = model.setup ?? .finished
        VStack(spacing: 0) {
            Group {
                switch step {
                case .welcome: WelcomeStep(model: model)
                case .connect: ConnectStep(model: model)
                case .calibrate: CalibrationView(model: model)
                case .motor: MotorStep(model: model)
                case .game: GameStep(model: model)
                case .finished: FinishedStep(model: model)
                }
            }
            .frame(width: 460, height: 520)
            .padding(.top, 26)
            .padding(.bottom, 10)
            Divider()
            HStack {
                if step != .welcome { Button("Back") { model.goBackInSetup() }.disabled(model.runningTest != nil) }
                if step == .welcome { Button("Skip Setup") { model.endSetup() } }
                Spacer()
                if step == .calibrate { CalibrationSteps(model: model) }
                // Return must never skip anything.
                if skips(step) {
                    Button(title(step)) { model.continueSetup() }
                } else {
                    Button(title(step)) { model.continueSetup() }.keyboardShortcut(.defaultAction).disabled(model.runningTest != nil || (step == .connect && model.settling))
                }
            }
            .padding(16)
        }
        .frame(width: 580)
        .alert("TMX Control Panel", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
    }

    private func skips(_ step: SetupStep) -> Bool {
        (step == .connect && model.mode != .joystick) || (step == .calibrate && model.calibrator?.step != .finished)
    }

    private func title(_ step: SetupStep) -> String {
        switch step {
        case .connect where model.mode != .joystick: return "Do This Later"
        case .calibrate where model.calibrator?.step != .finished: return "Skip Calibration"
        case .finished: return "Start Driving"
        default: return "Continue"
        }
    }
}

/// What every page starts with.
private struct Heading: View {
    let symbol: String, title: String, detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 46, weight: .light)).foregroundStyle(.tint).frame(height: 60)
            Text(title).font(.title.weight(.semibold)).multilineTextAlignment(.center)
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 14)
    }
}

private struct Row<Accessory: View>: View {
    let symbol: String, title: String, detail: String
    var color = AnyShapeStyle(.tint)
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            accessory
        }
        .padding(.vertical, 7)
    }
}

private struct WelcomeStep: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 128, height: 128)
            Text("Welcome to TMX Control Panel").font(.title.weight(.semibold)).padding(.top, 6)
            Text("Get your wheel ready in about two minutes.").foregroundStyle(.secondary).padding(.top, 4).padding(.bottom, 22)
            Row(symbol: "cable.connector", title: "Connect", detail: "The app wakes the wheel, so that your Mac can use it.") { EmptyView() }
            Row(symbol: "scope", title: "Calibrate", detail: "Set the centre, the pedals and the buttons.") { EmptyView() }
            Row(symbol: "gamecontroller", title: "Play", detail: "Choose a game, and the app sets it up.") { EmptyView() }
            Divider().padding(.vertical, 14)
            if model.autoSwitch {
                Label("The wheel wakes automatically", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            } else {
                Toggle(isOn: $model.wakesByItself) {
                    Text("Wake the wheel automatically when I connect it")
                    Text("Runs a small program in the background.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ConnectStep: View {
    @ObservedObject var model: Model

    var body: some View {
        let ready = model.mode == .joystick && !model.settling
        VStack(spacing: 0) {
            Heading(symbol: ready ? "steeringwheel" : "cable.connector", title: ready ? "Your Wheel Is Connected" : "Connect Your Wheel",
                    detail: ready ? "Everything is ready for the next step." : "Put it on a stable surface first. It spins by itself when it wakes up.")
            if ready {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(.green).padding(.top, 40)
            } else {
                line(done: !model.steamRuns, "Quit Steam", "It blocks the wheel while it is asleep. You can open it again afterwards.") {
                    if model.steamRuns { Button("Quit Steam") { model.quitSteam() } }
                }
                line(done: model.mode != .missing, "Connect the power adapter, then USB", "If the wheel is connected already but nothing happens, unplug USB and plug it back in.") { EmptyView() }
                line(done: false, "Keep your hands off for 15 seconds", waking) {
                    if model.busy != nil || model.settling || model.mode == .switching { ProgressView().controlSize(.small) }
                    else if model.mode == .powerOn, !model.autoSwitch { Button("Wake Wheel") { model.switchNow() }.disabled(model.steamRuns) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var waking: String {
        switch model.mode {
        case .joystick: return "The wheel is awake. It is finding its centre."
        case .switching: return "The wheel is waking up."
        case .powerOn: return "The wheel is found, but still asleep."
        default: return "It wakes up after you connect it."
        }
    }

    private func line(done: Bool, _ title: String, _ detail: String, @ViewBuilder accessory: () -> some View) -> some View {
        Row(symbol: done ? "checkmark.circle.fill" : "circle", title: title, detail: detail, color: done ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary), accessory: accessory)
            .accessibilityElement(children: .combine)
            .accessibilityValue(done ? "Done" : "To do")
    }
}

private struct MotorStep: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    init(model: Model) { (self.model, wheel) = (model, model.wheel) }

    var body: some View {
        VStack(spacing: 0) {
            WheelView(degrees: (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2, input: wheel.input, calibration: model.state.calibration)
                .frame(width: 230, height: 230).padding(.bottom, 14)
            Text("Try the Motor").font(.title.weight(.semibold))
            Text("Keep fingers, hair and cables away from the spokes. To stop it at any time, disconnect the wheel.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if model.runningTest != nil {
                Text("Turn the wheel a little and let go.").font(.title3).padding(.top, 20)
                Text("It should pull back to the centre.").foregroundStyle(.secondary).padding(.top, 2).padding(.bottom, 18)
                Button("Stop") { model.stopTest() }.controlSize(.large).keyboardShortcut(.cancelAction)
            } else if model.feltMotor == true {
                Label("The motor works", systemImage: "checkmark.circle.fill").font(.title3).foregroundStyle(.green).padding(.top, 28)
            } else {
                Button(model.triedMotor ? "Try Again" : "Start Test") { model.testMotorInSetup() }.controlSize(.large).padding(.top, 20)
                    .disabled(model.mode != .joystick || model.busy != nil)
                if model.triedMotor, model.feltMotor == nil {
                    Text("Did it pull back to the centre?").padding(.top, 18).padding(.bottom, 8)
                    HStack {
                        Button("No") { model.feltMotor = false }
                        Button("Yes") { model.feltMotor = true }
                    }
                }
                if model.feltMotor == false {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Check that the power adapter is connected. USB alone does not run the motor.", systemImage: "powerplug")
                        Label("Quit any game that is using the wheel.", systemImage: "gamecontroller")
                        Label("Disconnect the wheel, wait 5 seconds and connect it again.", systemImage: "arrow.clockwise")
                    }
                    .foregroundStyle(.secondary).padding(.top, 18)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct GameStep: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            Heading(symbol: "gamecontroller", title: "Set Up Your Games", detail: "These can have force feedback. Quit them before you set them up.")
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.places) { place in
                        HStack(spacing: 12) {
                            if let game = model.library.first(where: { model.place(for: $0) == place }) {
                                Cover(game: game).frame(width: 32, height: 48).clipShape(RoundedRectangle(cornerRadius: 4))
                            } else {
                                Image(systemName: "macwindow").font(.title2).foregroundStyle(.secondary).frame(width: 32, height: 48)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).fontWeight(.medium)
                                Text(place.origin).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if place.installed {
                                Label("Set Up", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            } else {
                                Button("Set Up") { model.install("add", place.kind, place.path, title: "Setting Up") }.disabled(model.busy != nil)
                            }
                        }
                        .padding(.vertical, 6)
                        Divider()
                    }
                    if model.places.isEmpty {
                        Text("No truck simulator, CrossOver bottle or Heroic game found. You can set one up later under Games.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.vertical, 24)
                    }
                    Text("Your other games are under Games, with a short guide for each. Games that don't know wheels can use keyboard mode.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
                }
            }
        }
        .onAppear { model.refresh() }
    }
}

private struct FinishedStep: View {
    @ObservedObject var model: Model

    var body: some View {
        let ready = model.mode == .joystick
        VStack(spacing: 0) {
            Heading(symbol: "checkmark.circle", title: ready ? "You're Ready to Drive" : "Almost Ready",
                    detail: ready ? "Three things to remember:" : "Connect the wheel when you have it, then click Calibrate on the Wheel page.")
            Row(symbol: "1.circle", title: "Wheel first, then Steam", detail: "Connect the wheel before you open Steam, every time.") { EmptyView() }
            Row(symbol: "2.circle", title: "Look in the menu bar", detail: "The wheel icon changes strength and rotation while you play.") { EmptyView() }
            Row(symbol: "3.circle", title: "Something feels wrong?", detail: "Disconnect the wheel. That always stops it.") { EmptyView() }
            Spacer(minLength: 0)
        }
    }
}
