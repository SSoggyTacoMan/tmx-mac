import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let model = Model()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { !Self.model.state.menuBar }
    }

    func applicationWillTerminate(_ notification: Notification) { MainActor.assumeIsolated { Self.model.shutDown() } }
}

struct ControlPanel: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = AppDelegate.model

    var body: some Scene {
        Window("TMX Control Panel", id: "main") { MainView(model: model) }
            .defaultSize(width: 1060, height: 700)
            .commands {
                CommandGroup(after: .appSettings) { SetupCommands(model: model) }
                CommandGroup(replacing: .help) { Link("TMX Control Panel Help", destination: Model.project) }
                CommandGroup(before: .sidebar) {
                    ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, page in
                        Button(page.rawValue) { model.page = page }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    }
                    Divider()
                    Button("Back to All Games") { model.path = [] }.keyboardShortcut("[").disabled(model.page != .games || model.path.isEmpty)
                    Divider()
                }
            }
        Settings { SettingsWindow(model: model) }
        MenuBarExtra(isInserted: menuBar) {
            MenuBarPanel(model: model)
        } label: {
            Image(systemName: model.mode == .joystick ? "steeringwheel" : "steeringwheel.slash").accessibilityLabel("TMX wheel")
        }
        .menuBarExtraStyle(.window)
    }

    /// SwiftUI also writes the value back that it has just read. Taking that as a change would go round in circles.
    private var menuBar: Binding<Bool> {
        Binding(get: { model.state.menuBar }, set: { new in
            DispatchQueue.main.async { if model.state.menuBar != new { model.state.menuBar = new } }
        })
    }
}

private struct SetupCommands: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Setup Assistant…") {
            openWindow(id: "main")
            model.setup = .welcome
        }
        .disabled(model.setup != nil || model.showsCalibration)
        Button("Calibrate Wheel…") {
            openWindow(id: "main")
            model.showsCalibration = true
        }
        .disabled(model.mode != .joystick || model.setup != nil || model.showsCalibration || model.busy != nil)
    }
}

@main
enum Main {
    @MainActor static func main() throws {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == "--icon" { return try Pictures.icon(to: URL(fileURLWithPath: arguments[2])) }
        if arguments.count == 3, arguments[1] == "--pictures" { return Pictures.pages(into: URL(fileURLWithPath: arguments[2])) }
        ControlPanel.main()
    }
}
