import SwiftUI

/// The few settings that matter, each with what it does. The rest is one click away.
struct ForcesPage: View {
    @ObservedObject var model: Model

    var body: some View {
        Form {
            Section {
                SliderRow("Strength", "How hard games can push the wheel. At 0%, they can't.", value: $model.state.feel.strength)
                SliderRow("Rotation", "How far the wheel turns, from one end to the other.",
                          value: Binding(get: { Double(model.state.feel.rotation) }, set: { model.state.feel.rotation = Int(($0 / 10).rounded()) * 10 }), in: 270...Double(model.kind.furthest), unit: "°")
            } header: {
                Text("All Games")
            } footer: {
                Text("Trucks turn 900°, rally cars about 540° and Formula cars about 360°. A game can have its own settings, on its page under Games.").foregroundStyle(.secondary)
            }
            trucks
            if model.service || model.places.contains(where: { $0.isWindows && $0.installed }) { windows }
            Section("Games Without Force Feedback") {
                SliderRow("Pull to centre", "These games don't move the wheel, so this app pulls it back to the middle.", value: $model.state.centring)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle("Force Feedback")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Reset") { model.resetForces() }.help("Go back to the original settings on this page") } }
    }

    private var trucks: some View {
        let preset = Preset.matching(model.settings.config)
        return Section("Euro Truck Simulator 2 and American Truck Simulator") {
            LabeledContent {
                Picker("Steering feel", selection: Binding(get: { preset }, set: { if let new = $0 { model.settings.config = new.config() } })) {
                    ForEach(Preset.allCases) { Text($0.rawValue).tag(Preset?.some($0)) }
                    if preset == nil { Text("Custom").tag(Preset?.none) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            } label: {
                Text("Steering feel")
                Text(preset?.explanation ?? "Your own mix. Choose another to replace it.")
            }
            DisclosureGroup("Fine-Tune", isExpanded: $model.tunesTrucks) {
                SliderRow("Pull to centre when slow", value: share(\.config.spring_standstill), in: 0...60)
                SliderRow("Pull to centre when fast", value: share(\.config.spring_fast), in: 0...60)
                SliderRow("Heaviness when slow", value: share(\.config.damper_standstill), in: 0...60)
                SliderRow("Heaviness when fast", value: share(\.config.damper_fast), in: 0...60)
                SliderRow("Pull in corners", value: share(\.config.lateral_gain, full: 0.15))
                SliderRow("Bumps in the road", value: share(\.config.bump_gain, full: 1))
                SliderRow("Softer steering", "Small movements do less. All the way still counts in full.", value: share(\.steering_softness))
                SliderRow("Softer accelerator", value: share(\.gas_softness))
                SliderRow("Softer brake", value: share(\.brake_softness))
            }
        }
    }

    private var windows: some View {
        Section("Windows Games") {
            SliderRow("Motor power", "These games can use all of it. Start low, and raise it once you know the game.", value: $model.state.windows.motor)
            DisclosureGroup("Fine-Tune", isExpanded: $model.tunesWindows) {
                SliderRow("Pushes", "Most of what you feel in corners and crashes.", value: $model.state.windows.constant)
                SliderRow("Vibration", value: $model.state.windows.periodic)
                SliderRow("Pull to centre", value: $model.state.windows.spring)
                SliderRow("Heaviness", value: $model.state.windows.damper)
            }
        }
    }

    private func share(_ key: WritableKeyPath<ffb_settings, Float>, full: Double = 1) -> Binding<Double> {
        Binding(get: { Double(model.settings[keyPath: key]) / full * 100 },
                set: { model.settings[keyPath: key] = Float($0.rounded() / 100 * full) })
    }
}

struct ButtonsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        Form {
            if model.buttonsForKeys {
                Section {
                    keyPicker("Steer Left", key(\.left))
                    keyPicker("Steer Right", key(\.right))
                    keyPicker("Accelerate", key(\.gas))
                    keyPicker("Brake", key(\.brake))
                    SliderRow("Full steering at", value: $model.state.keyboard.fullLock, in: 30...270, unit: "°")
                } header: {
                    Text("Driving")
                } footer: {
                    Text("Turn the wheel this far to hold the steering key down. Turn it less to tap the key.").foregroundStyle(.secondary)
                }
            }
            let unknown = Controls.unknown(model.state.calibration), later = model.buttonsForKeys ? "" : "Changes apply the next time you start the game."
            Section {
                ForEach(Controls.known(model.state.calibration), id: \.self, content: row)
            } header: {
                Text("Wheel")
            } footer: {
                if unknown.isEmpty { Text(later).foregroundStyle(.secondary) }
            }
            if !unknown.isEmpty {
                Section {
                    ForEach(unknown, id: \.self, content: row)
                } header: {
                    Text("Other Buttons")
                } footer: {
                    Text("Calibrate the wheel to give these their names. \(later)").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle("Buttons")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Buttons for", selection: $model.buttonsForKeys) {
                    Text("Truck Simulators").tag(false)
                    Text("Keyboard Mode").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
    }

    @ViewBuilder private func row(_ control: Int) -> some View {
        HStack {
            PressedDot(wheel: model.wheel, control: control)
            if model.buttonsForKeys { keyPicker(Controls.name(control, model.state.calibration), $model.state.keyboard.controls[control]) } else { actionPicker(control) }
        }
    }

    private func key(_ path: WritableKeyPath<KeyboardSettings, Int>) -> Binding<Int?> {
        Binding(get: { model.state.keyboard[keyPath: path] }, set: { if let new = $0 { model.state.keyboard[keyPath: path] = new } })
    }

    private func keyPicker(_ name: String, _ selection: Binding<Int?>) -> some View {
        Picker(name, selection: selection) {
            Text("None").tag(Int?.none)
            ForEach(KeyboardSettings.keys, id: \.code) { Text($0.name).tag(Int?.some($0.code)) }
        }
    }

    private func actionPicker(_ control: Int) -> some View {
        // Whatever is in the settings file stays selectable, even if it is not in our list.
        let current = model.action(control)
        let choices = Controls.actions.contains { $0.name == current } ? Controls.actions : Controls.actions + [(current, current)]
        return Picker(Controls.name(control, model.state.calibration), selection: Binding(get: { current }, set: { model.setAction(control, $0) })) {
            ForEach(choices, id: \.name) { Text($0.title).tag($0.name) }
        }
    }
}

private struct PressedDot: View {
    @ObservedObject var wheel: LiveInput
    let control: Int

    var body: some View {
        let pressed = wheel.pressed.contains(control)
        Image(systemName: pressed ? "circle.fill" : "circle").imageScale(.small)
            .foregroundStyle(pressed ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
            .accessibilityLabel(pressed ? "Pressed" : "Not pressed")
    }
}

/// The app's Settings window.
struct SettingsWindow: View {
    @ObservedObject var model: Model

    var body: some View {
        TabView {
            GeneralSettings(model: model).tabItem { Label("General", systemImage: "gearshape") }
            HelpSettings().tabItem { Label("Troubleshooting", systemImage: "wrench.and.screwdriver") }
            AboutSettings(model: model).tabItem { Label("About", systemImage: "info.circle") }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct GeneralSettings: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            toggle("Wake the wheel automatically", "A few seconds after you connect it. Connect it before you open Steam.",
                   Binding(get: { model.autoSwitch }, set: { model.install($0 ? "agent" : "agent-off", title: $0 ? "Turning On" : "Turning Off") }))
            toggle("Force feedback for Windows games", "Pauses while Euro Truck Simulator 2 or American Truck Simulator is running.",
                   Binding(get: { model.service }, set: { model.install($0 ? "service" : "service-off", title: $0 ? "Turning On" : "Turning Off") }))
            toggle("Show in the menu bar", "Keeps the app running when you close its window, so that keyboard mode and the pull to the centre keep working.", $model.state.menuBar)
            LabeledContent("Setup assistant") {
                Button("Open…") {
                    model.setup = .welcome
                    openWindow(id: "main")
                }
            }
        }
        .disabled(model.busy != nil)
        .frame(height: 280)
    }

    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Text(title)
            Text(detail)
        }
    }
}

private struct HelpSettings: View {
    private static let answers = [
        ("The wheel doesn't respond", "Quit Steam, disconnect the wheel, wait 5 seconds and connect it again. Keep your hands off, it may spin."),
        ("The wheel or the pedals are off", "Open Wheel and click Calibrate. This corrects this app, keyboard mode and the truck simulators. Other games have a calibration of their own."),
        ("The wheel is stiff", "This is normal until a game uses it. Choose Motor > Loosen Wheel."),
        ("Euro Truck Simulator 2 ignores the wheel", "Click OK when the game asks about SDK features. After a game update, open the game's page and click Repair."),
        ("Steering in Euro Truck Simulator 2 is late or too sensitive", "Quit the game, open its page and click Repair. Don't set up the wheel in the game's own options."),
        ("A Windows game has no force feedback", "Set up its bottle on the game's page, and turn on force feedback in the game. Then restart the game."),
        ("Keyboard mode doesn't work", "Allow this app in System Settings > Privacy & Security > Accessibility."),
        ("Something feels wrong", "Disconnect the wheel. That always stops it."),
    ]

    var body: some View {
        Form {
            ForEach(Self.answers, id: \.0) { problem, answer in
                DisclosureGroup(problem) { Text(answer).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .frame(height: 380)
    }
}

private struct AboutSettings: View {
    @ObservedObject var model: Model

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: Model.version)
                LabeledContent("Updates") { Button("Check for Updates") { model.lookForUpdate() } }
                LabeledContent("Report a problem") {
                    Button("Copy Report") { model.copyReport() }
                    Button("Show Logs") { showLogs() }
                }
                LabeledContent("Project") { Link("GitHub", destination: Model.project) }
                LabeledContent("Uninstall") { Button("Remove Everything…", role: .destructive) { model.askingToRemove = true } }
            } footer: {
                Text("Not affiliated with Thrustmaster, SCS Software or Valve. Force feedback for Windows games is based on crossover-wheel by Renaud Allard. "
                     + "Wheel support is listed by PCGamingWiki. Cover art comes from Steam and belongs to its owners.").foregroundStyle(.secondary)
            }
        }
        .disabled(model.busy != nil)
        .frame(height: 330)
        .modifier(Alerts(model: model))
    }

    private func showLogs() {
        let logs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
        let files = ["tmx-switch.log", "tmx-ffb.log"].map(logs.appendingPathComponent).filter { FileManager.default.fileExists(atPath: $0.path) }
        NSWorkspace.shared.activateFileViewerSelecting(files.isEmpty ? [logs] : files)
    }
}

/// Answers to what is asked in this window.
private struct Alerts: ViewModifier {
    @ObservedObject var model: Model

    func body(content: Content) -> some View {
        content
            .alert("Version \(model.newVersion ?? "") Is Available", isPresented: Binding(get: { model.newVersion != nil }, set: { if !$0 { model.newVersion = nil } })) {
                Button("Download and Install") { model.installUpdate() }
                Button("Open Download Page") { NSWorkspace.shared.open(Model.project.appendingPathComponent("releases")) }
                Button("Later", role: .cancel) {}
            }
            .alert("Remove Everything from This Mac?", isPresented: $model.askingToRemove) {
                Button("Remove", role: .destructive) { model.install("uninstall", title: "Removing") }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the plug-in from your games and stops the background programs. Your settings are kept. You can then move this app to the Trash.")
            }
    }
}
