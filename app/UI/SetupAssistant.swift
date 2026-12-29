import SwiftUI

/// The first start, one thing at a time.
struct SetupAssistant: View {
    @ObservedObject var model: Model

    var body: some View {
        let step = model.setup ?? .finished
        VStack(spacing: 14) {
            ZStack {
                switch step {
                case .welcome: WelcomeStep(model: model).transition(.page)
                case .connect: ConnectStep(model: model).transition(.page)
                case .calibrate: CalibrationView(model: model).transition(.page)
                case .motor: MotorStep(model: model).transition(.page)
                case .game: GameStep(model: model).transition(.page)
                case .finished: FinishedStep(model: model).transition(.page)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(.smooth(duration: 0.35), value: step)
            footer(step)
        }
        .padding(24)
        .frame(width: 600, height: 670)
        .background { Backdrop() }
        .alert("TMX Control Panel", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
    }

    private func footer(_ step: SetupStep) -> some View {
        GlassGroup {
            ZStack {
                HStack(spacing: 7) {
                    ForEach(SetupStep.allCases, id: \.self) { page in
                        Capsule().fill(page == step ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.16))).frame(width: page == step ? 20 : 7, height: 7)
                    }
                }
                .animation(.smooth(duration: 0.3), value: step)
                .accessibilityElement()
                .accessibilityLabel("Page \(step.rawValue + 1) of \(SetupStep.allCases.count)")
                HStack(spacing: 10) {
                    if step == .welcome {
                        Button("Skip Setup") { model.endSetup() }.glassButton()
                    } else {
                        Button("Back") { model.goBackInSetup() }.glassButton().disabled(model.runningTest != nil)
                    }
                    Spacer()
                    next(step)
                }
            }
            .controlSize(.large)
        }
    }

    /// Return must never skip anything, so only going on is the default button.
    @ViewBuilder private func next(_ step: SetupStep) -> some View {
        if step == .connect, model.mode != .joystick {
            Button("Do This Later") { model.continueSetup() }.glassButton()
        } else if step == .calibrate, let calibrator = model.calibrator, calibrator.step != .centre, calibrator.step != .finished {
            Button("Skip Step") { model.skipCalibrationStep() }.glassButton().disabled(calibrator.completed != nil)
        } else if step == .calibrate, model.calibrator?.step != .finished {
            Button("Skip Calibration") { model.continueSetup() }.glassButton()
        } else {
            Button(step == .finished ? "Start Driving" : "Continue") { model.continueSetup() }.glassButton(prominent: true).keyboardShortcut(.defaultAction)
                .disabled(model.runningTest != nil || (step == .connect && model.settling))
        }
    }
}

private extension AnyTransition {
    static var page: AnyTransition { .asymmetric(insertion: .opacity.combined(with: .offset(x: 26)), removal: .opacity.combined(with: .offset(x: -26))) }
}

/// What every page starts with.
private struct Heading: View {
    let symbol: String, title: String, detail: String
    var color = Color.accentColor

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 54, weight: .regular)).foregroundStyle(color).frame(height: 66).accessibilityHidden(true)
            Words(title: title, detail: detail)
        }
        .padding(.top, 18)
        .padding(.bottom, 22)
    }
}

/// A symbol in front of a line, plain as in Apple's own welcome windows.
private struct Symbol: View {
    let name: String
    var color = AnyShapeStyle(.tint)

    var body: some View { Image(systemName: name).font(.system(size: 25)).foregroundStyle(color).accessibilityHidden(true) }
}

private struct Words: View {
    let title: String, detail: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text(detail).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Row<Icon: View, Accessory: View>: View {
    let title: String, detail: String
    @ViewBuilder var icon: Icon
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 14) {
            icon.frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            accessory
        }
        .padding(.vertical, 8)
    }
}

private struct WelcomeStep: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 136, height: 136)
            Words(title: "Welcome to TMX Control Panel", detail: "Get your wheel ready in about two minutes.").padding(.top, 4).padding(.bottom, 22)
            GlassGroup {
                VStack(spacing: 14) {
                    VStack(spacing: 2) {
                        row("powerplug", "Connect", "The app wakes the wheel, so that your Mac can use it.")
                        row("steeringwheel", "Calibrate", "Set the centre, the pedals and the buttons.")
                        row("gamecontroller", "Play", "Choose a game, and the app sets it up.")
                    }
                    .glassCard(28)
                    Toggle(isOn: Binding(get: { model.autoSwitch || model.wakesByItself }, set: { model.wakesByItself = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Wake the wheel automatically").font(.headline)
                            Text(model.autoSwitch ? "Already on. You can turn it off in Settings." : "Runs a small program in the background.").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .disabled(model.autoSwitch)
                    .glassCard(28)
                }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        Row(title: title, detail: detail) { Symbol(name: symbol) } accessory: { EmptyView() }
    }
}

private struct ConnectStep: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    init(model: Model) { (self.model, wheel) = (model, model.wheel) }

    var body: some View {
        if model.mode == .joystick, !model.settling {
            VStack(spacing: 20) {
                WheelView(degrees: (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2, input: wheel.input, calibration: model.state.calibration)
                    .frame(width: 330, height: 330)
                Words(title: "Your Wheel Is Connected", detail: "Turn it a little. The one on the screen should follow.")
                Label("Ready", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green).padding(.horizontal, 18).padding(.vertical, 10).glass(Capsule())
            }
        } else {
            VStack(spacing: 0) {
                Heading(symbol: "powerplug", title: "Connect Your Wheel", detail: "Put it on a stable surface first. It spins by itself when it wakes up.")
                VStack(spacing: 4) {
                    line(1, done: !model.steamRuns, "Quit Steam", "It blocks the wheel while it is asleep. You can open it again afterwards.") {
                        if model.steamRuns { Button("Quit Steam") { model.quitSteam() }.capsuleButtons() }
                    }
                    line(2, done: model.mode != .missing, "Connect the power adapter, then USB", "Already connected, but nothing happens? Unplug USB and plug it back in.") { EmptyView() }
                    line(3, done: false, "Keep your hands off for 15 seconds", waking) {
                        if model.busy != nil || model.settling || model.mode == .switching { ProgressView().controlSize(.small) }
                        else if model.mode == .powerOn, !model.autoSwitch { Button("Wake Wheel") { model.switchNow() }.capsuleButtons().disabled(model.steamRuns) }
                    }
                }
                .glassCard(28)
            }
        }
    }

    private var waking: String {
        switch model.mode {
        case .joystick: return "The wheel is awake. It is finding its centre."
        case .switching: return "The wheel is waking up."
        case .powerOn: return "The wheel is found, but still asleep."
        case .missing: return "It wakes up after you connect it."
        }
    }

    private func line(_ number: Int, done: Bool, _ title: String, _ detail: String, @ViewBuilder accessory: () -> some View) -> some View {
        Row(title: title, detail: detail) { Symbol(name: done ? "checkmark.circle.fill" : "\(number).circle", color: done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)) } accessory: { accessory() }
            .accessibilityElement(children: .combine)
            .accessibilityValue(done ? "Done" : "To do")
    }
}

private struct MotorStep: View {
    @ObservedObject var model: Model
    @ObservedObject var wheel: LiveInput

    init(model: Model) { (self.model, wheel) = (model, model.wheel) }

    var body: some View {
        VStack(spacing: 18) {
            WheelView(degrees: (wheel.input?.steering ?? 0) * Double(model.feel.rotation) / 2, input: wheel.input, calibration: model.state.calibration)
                .frame(width: 290, height: 290)
            Words(title: "Try the Motor", detail: "Keep fingers, hair and cables away from the spokes. To stop it at any time, disconnect the wheel.")
            VStack(alignment: .leading, spacing: 8) {
                Row(title: title, detail: detail) { Symbol(name: motorSymbol) } accessory: { buttons }
                if model.feltMotor == false {
                    Divider()
                    VStack(alignment: .leading, spacing: 7) {
                        Label("Check the power adapter. USB alone doesn't run the motor.", systemImage: "powerplug")
                        Label("Quit any game that is using the wheel.", systemImage: "gamecontroller")
                        Label("Disconnect the wheel, wait 5 seconds and connect it again.", systemImage: "arrow.clockwise")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .glassCard(28)
            .animation(.smooth(duration: 0.25), value: model.feltMotor)
        }
    }

    private var works: Bool { model.feltMotor == true }
    private var asks: Bool { model.triedMotor && model.feltMotor == nil && model.runningTest == nil }

    private var title: String {
        if model.runningTest != nil { return "Turn the wheel and let go" }
        if works { return "The motor works" }
        if asks { return "Did it pull back?" }
        return model.feltMotor == false ? "Let's check a few things" : "Centring test"
    }

    private var detail: String {
        if model.runningTest != nil { return "It should pull back to the centre." }
        if works { return "Your games can use force feedback." }
        if asks { return "You should have felt it turn to the centre." }
        return model.feltMotor == false ? "Then try again." : "Runs for 6 seconds."
    }

    @ViewBuilder private var buttons: some View {
        if model.runningTest != nil {
            Button("Stop") { model.stopTest() }.keyboardShortcut(.cancelAction).controlSize(.large).capsuleButtons()
        } else if works {
            Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
        } else if asks {
            HStack(spacing: 8) {
                Button("No") { model.feltMotor = false }
                Button("Yes") { model.feltMotor = true }
            }
            .controlSize(.large).capsuleButtons()
        } else {
            Button(model.triedMotor ? "Try Again" : "Start Test") { model.testMotorInSetup() }.controlSize(.large).capsuleButtons()
                .disabled(model.mode != .joystick || model.busy != nil)
        }
    }
}

private struct GameStep: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            Heading(symbol: "gamecontroller", title: "Set Up Your Games", detail: "These can have force feedback. Quit them before you set them up.")
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 4) {
                        ForEach(model.places) { place in
                            Row(title: place.name, detail: place.origin) { icon(place) } accessory: {
                                if place.installed {
                                    Label("Ready", systemImage: "checkmark.circle.fill").fontWeight(.medium).foregroundStyle(.green)
                                } else {
                                    Button("Set Up") { model.install("add", place.kind, place.path, title: "Setting Up") }.capsuleButtons().disabled(model.busy != nil)
                                }
                            }
                        }
                        if model.places.isEmpty {
                            Text("No truck simulator, CrossOver bottle or Heroic game found. You can set one up later under Games.")
                                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                    }
                    .glassCard(28)
                    Text("Your other games are under Games, with a short guide for each. Games that don't know wheels can use keyboard mode.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                .padding(2)
            }
            .scrollIndicators(.never)
        }
        .onAppear { model.refresh() }
    }

    @ViewBuilder private func icon(_ place: SetupPlace) -> some View {
        if let game = model.library.first(where: { model.place(for: $0) == place }) {
            Cover(game: game).frame(width: 38, height: 57).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            Symbol(name: "macwindow", color: AnyShapeStyle(.secondary))
        }
    }
}

private struct FinishedStep: View {
    @ObservedObject var model: Model

    var body: some View {
        let ready = model.mode == .joystick
        VStack(spacing: 0) {
            Heading(symbol: ready ? "checkmark.circle" : "steeringwheel", title: ready ? "You're Ready to Drive" : "Almost Ready",
                    detail: ready ? "Three things to remember:" : "Connect the wheel when you have it, then start the calibration on the Wheel page.", color: ready ? .green : .accentColor)
            VStack(spacing: 4) {
                row("powerplug", "Wheel first, then Steam", "Connect the wheel before you open Steam, every time.")
                row("menubar.rectangle", "Look in the menu bar", "The wheel icon changes strength and rotation while you play.")
                row("hand.raised", "Something feels wrong?", "Disconnect the wheel. That always stops it.")
            }
            .glassCard(28)
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        Row(title: title, detail: detail) { Symbol(name: symbol) } accessory: { EmptyView() }
    }
}
