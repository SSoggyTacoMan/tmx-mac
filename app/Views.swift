import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case wheel = "Wheel", forces = "Forces", buttons = "Buttons", games = "Games", help = "Help"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .wheel: return "steeringwheel"
        case .forces: return "waveform.path"
        case .buttons: return "circle.grid.2x2"
        case .games: return "gamecontroller"
        case .help: return "questionmark.circle"
        }
    }
}

struct MainView: View {
    @ObservedObject var model: Model

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                StatusBar(model: model)
                Divider()
                Group {
                    switch model.page {
                    case .wheel: WheelPage(model: model)
                    case .forces: ForcesPage(model: model)
                    case .buttons: ButtonsPage(model: model)
                    case .games: GamesPage(model: model)
                    case .help: HelpPage(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(minWidth: 780, minHeight: 540)
        .alert("TMX Control Panel", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Page.allCases) { item in
                Button { model.page = item } label: {
                    Label(item.rawValue, systemImage: item.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .background(model.page == item ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(model.page == item ? .white : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.page == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(10)
        .frame(width: 150)
        .background(.quaternary.opacity(0.4))
    }
}

struct StatusBar: View {
    @ObservedObject var model: Model

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let busy = model.busy {
                ProgressView().controlSize(.small)
                Text(busy).font(.caption)
            } else if model.mode == .powerOn {
                Button("Switch now") { model.switchNow() }.disabled(model.steamRuns)
            }
        }
        .padding(12)
    }

    private var color: Color {
        switch model.mode {
        case .joystick: return .green
        case .missing: return .gray
        default: return .orange
        }
    }
    private var title: String {
        switch model.mode {
        case .joystick: return "Wheel ready"
        case .powerOn: return "Wheel needs switching"
        case .switching: return "Wheel is switching"
        case .missing: return "No wheel found"
        }
    }
    private var detail: String {
        switch model.mode {
        case .joystick: return "Thrustmaster TMX, joystick mode"
        case .powerOn where model.steamRuns: return "Quit Steam first. It blocks the switch."
        case .powerOn where model.autoSwitch: return "This happens by itself in a few seconds. Hands off, it may spin."
        case .powerOn: return "Hands off when you press the button, it may spin."
        case .switching: return "Hands off, it may spin."
        case .missing: return "Plug in its USB cable and its power adapter."
        }
    }
}

// MARK: - Wheel

struct WheelPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let input = model.input ?? WheelInput()
        let degrees = input.steering * Double(model.settings.rotation) / 2
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 24) {
                VStack(spacing: 8) {
                    WheelDrawing(degrees: degrees, input: model.input).frame(width: 290, height: 290)
                    Text("\(Int(degrees.rounded()))°").font(.title2.monospacedDigit().weight(.semibold))
                }
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 20) {
                        PedalBar(name: "Brake", value: input.brake, color: .red)
                        PedalBar(name: "Gas", value: input.gas, color: .green)
                    }
                    .frame(height: 150)
                    lights(input)
                }
                Spacer()
            }
            GroupBox("Try the force feedback") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        ForEach(ForceTester.Test.allCases) { test in
                            Button(test.rawValue) { if model.warnedAboutMoving { model.test(test) } else { model.askingToTest = test } }
                                .disabled(!ready)
                                .help(test.explanation)
                        }
                        Spacer()
                        if model.runningTest != nil {
                            Button("Stop", role: .destructive) { model.stopTest() }.keyboardShortcut(.cancelAction)
                        } else {
                            Button("Loosen wheel") { model.loosen() }
                                .disabled(!ready)
                                .help("Switches the wheel's own spring off, if it is stiff outside a game")
                        }
                    }
                    Text(model.runningTest?.explanation ?? "Quit your game first. The power adapter must be connected.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(6)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .confirmationDialog("The wheel will move by itself", isPresented: Binding(get: { model.askingToTest != nil }, set: { if !$0 { model.askingToTest = nil } }),
                            presenting: model.askingToTest) { test in
            Button("Start") { model.warnedAboutMoving = true; model.test(test) }
        } message: { _ in
            Text("Put it on a stable surface and keep fingers, hair and cables out of the spokes. Unplug it if anything feels wrong.")
        }
    }

    private var ready: Bool { model.mode == .joystick && model.runningTest == nil && model.busy == nil }

    private func lights(_ input: WheelInput) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Other buttons").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                ForEach([3, 5, 6, 7, 10, 11, 12], id: \.self) {
                    ControlLight(text: "\($0 + 1)", pressed: input.isPressed($0))
                }
            }
        }
    }
}

// MARK: - Forces

/// A slider with its name and value, for a share of full strength.
struct PercentSlider: View {
    let title: String
    let help: String
    @Binding var percent: Double
    var most = 100.0

    var body: some View {
        GridRow {
            Text(title).gridColumnAlignment(.trailing)
            Slider(value: $percent, in: 0...most) { Text(title) }.labelsHidden()
            Text("\(Int(percent.rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
        }
        .help(help)
    }
}

struct ForcesPage: View {
    @ObservedObject var model: Model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Wheel, all games") {
                    Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                        GridRow {
                            Text("Rotation").gridColumnAlignment(.trailing)
                            Slider(value: rotation, in: 270...900) { Text("Rotation") }.labelsHidden()
                            Text("\(Int(model.settings.rotation))°").monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                        .help("How far the wheel turns, lock to lock. Trucks 900, racing cars often 360 to 540")
                    }
                    .padding(8)
                }
                GroupBox("Euro Truck Simulator 2 and American Truck Simulator") {
                    Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                        PercentSlider(title: "Overall", help: "Scales everything below", percent: share(\.strength))
                        Divider()
                        PercentSlider(title: "Centring when slow", help: "Pull to the middle while standing or parking",
                                      percent: share(\.config.spring_standstill), most: 60)
                        PercentSlider(title: "Centring when fast", help: "Pull to the middle at high speed",
                                      percent: share(\.config.spring_fast), most: 60)
                        PercentSlider(title: "Weight when slow", help: "How heavy the wheel is while parking",
                                      percent: share(\.config.damper_standstill), most: 60)
                        PercentSlider(title: "Weight when fast", help: "How heavy the wheel is at high speed",
                                      percent: share(\.config.damper_fast), most: 60)
                        PercentSlider(title: "Corners", help: "Push back towards straight ahead in corners",
                                      percent: share(\.config.lateral_gain, full: 0.15))
                        PercentSlider(title: "Bumps", help: "Kicks from the road",
                                      percent: share(\.config.bump_gain, full: 1))
                        Divider()
                        PercentSlider(title: "Calmer steering", help: "Less reaction around the middle. Full lock stays full lock",
                                      percent: share(\.steering_softness))
                    }
                    .padding(8)
                }
                GroupBox("Windows games") {
                    Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                        PercentSlider(title: "Overall", help: "Scales everything the game sends", percent: $model.windows.overall)
                        Divider()
                        PercentSlider(title: "Steady forces", help: "Mostly what the tyres do", percent: $model.windows.constant)
                        PercentSlider(title: "Vibration", help: "Engine, kerbs, gravel", percent: $model.windows.periodic)
                        PercentSlider(title: "Centring", help: "Springs the game asks for", percent: $model.windows.spring)
                        PercentSlider(title: "Weight", help: "Resistance the game asks for", percent: $model.windows.damper)
                    }
                    .padding(8)
                }
                HStack {
                    Text("Changes are saved at once and work while you drive.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Back to defaults") { model.resetForces() }
                }
            }
            .padding(20)
        }
    }

    private var rotation: Binding<Double> {
        Binding(get: { Double(model.settings.rotation) }, set: { model.settings.rotation = Float(($0 / 10).rounded() * 10) })
    }

    private func share(_ key: WritableKeyPath<ffb_settings, Float>, full: Double = 1) -> Binding<Double> {
        Binding(get: { Double(model.settings[keyPath: key]) / full * 100 },
                set: { model.settings[keyPath: key] = Float($0.rounded() / 100 * full) })
    }
}

// MARK: - Buttons

struct ButtonsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("What the buttons do in ETS2 and ATS. Press one on the wheel to find it. Restart the game after a change. "
                     + "In other games, set the buttons in the game's own menu.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 8) {
                    ForEach(Controls.names.indices, id: \.self) { control in
                        HStack {
                            ControlLight(text: Controls.names[control], pressed: model.input?.isPressed(control) ?? false)
                            Spacer()
                            Picker(Controls.names[control], selection: action(control)) {
                                ForEach(choices(control), id: \.name) { Text($0.title).tag($0.name) }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func action(_ control: Int) -> Binding<String> {
        Binding(get: { model.action(control) }, set: { model.setAction(control, $0) })
    }

    /// Whatever is in the settings file stays selectable, even if it is not in our list.
    private func choices(_ control: Int) -> [(name: String, title: String)] {
        let current = model.action(control)
        return Controls.actions.contains { $0.name == current } ? Controls.actions : Controls.actions + [(current, current)]
    }
}

// MARK: - Games

struct GamesPage: View {
    @ObservedObject var model: Model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Mac games") {
                    list(model.games.filter { !$0.isWindows }, empty: "Euro Truck Simulator 2 and American Truck Simulator are not installed.")
                    note("Other Mac games: if they support USB joysticks, choose the wheel in the game's own controls menu. "
                         + "They get steering, pedals and buttons, but no force feedback.")
                }
                GroupBox("Windows games") {
                    list(model.games.filter(\.isWindows),
                         empty: "No CrossOver bottle or Heroic game found. Install a Windows game with one of them first.")
                    note("Works for games that use DirectInput, as many racing games do. "
                         + "Quit the game and its launcher before you set it up.")
                }
                GroupBox("Running in the background") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: toggle(model.autoSwitch, "agent", "agent-off")) {
                            Text("Get the wheel ready when it is plugged in")
                            Text("It may spin by itself a few seconds later. Plug it in before you open Steam.")
                        }
                        Toggle(isOn: toggle(model.service, "service", "service-off")) {
                            Text("Force feedback for Windows games")
                            Text("Lets go of the wheel by itself while ETS2 or ATS uses it.")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
            }
            .padding(20)
            .disabled(model.busy != nil)
        }
        .onAppear { model.refresh() }
    }

    private func toggle(_ value: Bool, _ on: String, _ off: String) -> Binding<Bool> {
        Binding(get: { value }, set: { model.install($0 ? on : off, title: $0 ? "Turning on" : "Turning off") })
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.bottom, 6)
    }

    @ViewBuilder private func list(_ games: [Game], empty: String) -> some View {
        VStack(spacing: 8) {
            if games.isEmpty {
                Text(empty).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(games) { game in
                HStack {
                    Image(systemName: game.installed ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(game.installed ? .green : .secondary)
                    VStack(alignment: .leading) {
                        Text(game.name)
                        Text(game.kind == "crossover" ? "CrossOver bottle" : game.kind == "prefix" ? "Heroic" : "Mac")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if game.installed {
                        Button("Remove") { model.install("remove", game.kind, game.path, title: "Removing") }
                    }
                    Button(game.installed ? "Update" : "Set up") {
                        model.install("add", game.kind, game.path, title: "Setting up \(game.name)")
                    }
                }
            }
        }
        .padding(8)
    }
}

// MARK: - Help

struct HelpPage: View {
    @ObservedObject var model: Model

    private static let answers = [
        ("The wheel does nothing", "Quit Steam, unplug the wheel, wait 5 seconds and plug it back in. Hands off, it may spin."),
        ("The wheel is stiff", "Normal until a game takes it. Press Loosen wheel on the Wheel page."),
        ("ETS2 ignores the wheel", "Press OK on its message about advanced SDK features, every time it starts. After a game update, press Update on the Games page."),
        ("ETS2 steering is delayed or too sensitive", "Quit the game and press Update on the Games page. Don't set up the wheel in the game's menu."),
        ("A Windows game has no force feedback", "Turn on the background service on the Games page before you start the game. Turn force feedback on in the game too."),
        ("A Windows game steers too much or too little", "Set the same rotation here and in the game."),
        ("Something feels wrong", "Unplug the wheel. That always stops it."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Self.answers, id: \.0) { problem, answer in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(problem).font(.headline)
                        Text(answer).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                HStack {
                    Link("Project page", destination: URL(string: "https://github.com/SSoggyTacoMan/tmx-mac")!)
                    Button("Show logs") {
                        let logs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
                        NSWorkspace.shared.activateFileViewerSelecting(
                            ["tmx-switch.log", "tmx-ffb.log"].map(logs.appendingPathComponent)
                                .filter { FileManager.default.fileExists(atPath: $0.path) })
                    }
                    Spacer()
                    Button("Remove everything", role: .destructive) { model.askingToRemove = true }.disabled(model.busy != nil)
                }
                Text("Not affiliated with Thrustmaster. Force feedback for Windows games is based on crossover-wheel by Renaud Allard.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .confirmationDialog("Remove everything from this Mac?", isPresented: $model.askingToRemove) {
            Button("Remove", role: .destructive) { model.install("uninstall", title: "Removing everything") }
        } message: {
            Text("Takes the plugin out of your games and stops the background programs. Your settings stay. Move this app to the Trash afterwards.")
        }
    }
}
