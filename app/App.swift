import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: Model?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            model?.stopTest() // the forces also end by themselves within a second
            model?.saveNow()
        }
    }
}

struct ControlPanel: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        Window("TMX Control Panel", id: "main") {
            MainView(model: model).onAppear { delegate.model = model }
        }
        .defaultSize(width: 820, height: 600)
    }
}

/// "--pictures FOLDER" draws every page with made-up values, for the README and for checking the layout.
@MainActor
func drawPictures(into folder: URL) throws {
    func save(_ view: some View, _ name: String, _ size: CGSize, scale: CGFloat = 2) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date() + 0.3)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let model = Model(live: false)
    var input = WheelInput()
    (input.steering, input.gas, input.brake, input.buttons, input.hat) = (0.04, 0.65, 0.08, 0b1_0010, 2)
    model.input = input
    model.mode = .joystick
    model.autoSwitch = true
    model.service = true
    model.games = [Game(kind: "ets2", name: "Euro Truck Simulator 2", path: "a", installed: true),
                   Game(kind: "crossover", name: "Racing games", path: "b", installed: true),
                   Game(kind: "prefix", name: "Rally game", path: "c", installed: false)]
    for page in Page.allCases {
        model.page = page
        try save(MainView(model: model).background(Color(nsColor: .windowBackgroundColor)),
                 page.rawValue.lowercased(), CGSize(width: 820, height: 600))
    }
    let icon = ZStack {
        RoundedRectangle(cornerRadius: 185)
            .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.84)], startPoint: .top, endPoint: .bottom))
        WheelDrawing(degrees: 0, input: WheelInput(), showsBase: false).frame(width: 690, height: 690)
    }
    .frame(width: 824, height: 824)
    try save(icon, "icon", CGSize(width: 1024, height: 1024), scale: 1)
}

@main
enum Main {
    @MainActor static func main() throws {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == "--pictures" {
            _ = NSApplication.shared
            return try drawPictures(into: URL(fileURLWithPath: arguments[2]))
        }
        ControlPanel.main()
    }
}
