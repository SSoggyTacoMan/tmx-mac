import AppKit
import Combine

/// One game, or one place for Windows games, as listed by "install.sh games".
struct Game: Identifiable, Equatable {
    let kind, name, path: String
    let installed: Bool
    var id: String { kind + path }
    var isWindows: Bool { kind == "crossover" || kind == "prefix" }

    init(kind: String, name: String, path: String, installed: Bool) {
        (self.kind, self.name, self.path, self.installed) = (kind, name, path, installed)
    }

    init?(line: Substring) {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count == 4 else { return nil }
        self.init(kind: f[0], name: f[1], path: f[2], installed: f[3] == "installed")
    }
}

/// What the background service for Windows games is told, in percent.
struct WindowsForces: Equatable {
    var overall = 100.0, constant = 100.0, periodic = 100.0, spring = 100.0, damper = 100.0

    /// The service's own format: its command line options, one per line.
    func text(rotation: Int) -> String {
        let n = { (percent: Double) in String(Int((percent * 100).rounded())) }
        return "# Written by TMX Control Panel\n-r \(rotation)\n-s \(n(overall))\n"
            + "-F \(n(constant)),\(n(periodic)),\(n(spring)),\(n(damper))\n"
    }

    init() {}
    init(text: String) {
        for line in text.split(separator: "\n") {
            let values = line.dropFirst(3).split(separator: ",").compactMap { Double($0) }.map { min(max($0 / 100, 0), 100) }
            if line.hasPrefix("-s "), values.count == 1 { overall = values[0] }
            if line.hasPrefix("-F "), values.count == 4 {
                (constant, periodic, spring, damper) = (values[0], values[1], values[2], values[3])
            }
        }
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var input: WheelInput?
    @Published var mode = WheelMode.missing
    @Published var steamRuns = false
    @Published var settings = ffb_settings_default() { didSet { settingsChanged() } }
    @Published var windows = WindowsForces() { didSet { settingsChanged() } }
    @Published var games: [Game] = []
    @Published var autoSwitch = false
    @Published var service = false
    @Published var busy: String?
    @Published var message: String?
    @Published var runningTest: ForceTester.Test?

    // What the window shows. Here and not in @State, which newer SDKs can only build with full Xcode.
    @Published var page = Page.wheel
    @Published var askingToTest: ForceTester.Test?
    @Published var askingToRemove = false
    var warnedAboutMoving = false

    private let reader = WheelReader(), tester = ForceTester()
    private var timers: [Timer] = []
    private var save: DispatchWorkItem?
    private var loading = false
    private var appliedRotation: Float = 0
    private let live: Bool

    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/tmxffb")
    private let windowsFile = support.appendingPathComponent("windows.conf")

    init(live: Bool = true) {
        self.live = live
        guard live else { return }
        load()
        reader.start()
        every(1 / 60) { $0.showInput() }
        every(2) { $0.checkSystem() }
        checkSystem()
        refresh()
    }

    private func every(_ seconds: Double, _ action: @escaping @MainActor (Model) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func showInput() {
        let newest = reader.input
        if newest != input { input = newest }
    }

    private func checkSystem() {
        let newMode = WheelMode.current()
        if newMode != mode {
            mode = newMode
            // Not at once: a wheel that has just been switched is still finding its centre.
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.applyRotation() }
        }
        let steam = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.valvesoftware.steam" }
        if steam != steamRuns { steamRuns = steam }
    }

    // MARK: Settings

    func load() {
        loading = true
        defer { loading = false }
        var path = [CChar](repeating: 0, count: 1024)
        var badLine: Int32 = 0
        if ffb_settings_path(&path, path.count) { ffb_settings_load(&settings, path, &badLine) }
        if let text = try? String(contentsOf: windowsFile, encoding: .utf8) { windows = WindowsForces(text: text) }
    }

    /// Saves a moment after the last change. ETS2 looks at the file every second.
    private func settingsChanged() {
        guard live, !loading else { return }
        save?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveNow() } }
        save = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func saveNow() {
        guard let work = save else { return }
        work.cancel()
        save = nil
        var path = [CChar](repeating: 0, count: 1024), text = [CChar](repeating: 0, count: 8192)
        guard ffb_settings_path(&path, path.count), ffb_settings_format(&settings, &text, text.count) else { return }
        do {
            let file = URL(fileURLWithPath: String(cString: path))
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try String(cString: text).write(to: file, atomically: true, encoding: .utf8)
            try windows.text(rotation: Int(settings.rotation)).write(to: windowsFile, atomically: true, encoding: .utf8)
        } catch {
            message = "Could not save the settings: \(error.localizedDescription)"
        }
        if settings.rotation != appliedRotation { applyRotation() }
        appliedRotation = settings.rotation
        if service { Self.launch("/bin/launchctl", ["kill", "SIGUSR1", "gui/\(getuid())/local.tmx-ffb"]) { _, _ in } }
    }

    func resetForces() {
        var fresh = ffb_settings_default()
        for i in 0..<Int32(TMX_CONTROL_COUNT) { settings_set_action(&fresh, i, action(Int(i))) }
        settings = fresh
        windows = WindowsForces()
    }

    func action(_ control: Int) -> String {
        withUnsafePointer(to: settings) { String(cString: settings_action($0, Int32(control))) }
    }

    func setAction(_ control: Int, _ name: String) {
        var changed = settings
        settings_set_action(&changed, Int32(control), name)
        settings = changed
    }

    // MARK: Force tests

    func test(_ test: ForceTester.Test) {
        guard live, runningTest == nil, busy == nil else { return }
        runningTest = test
        tester.run(test, rotation: Int(settings.rotation)) { [weak self] problem in
            self?.runningTest = nil
            self?.message = problem
        }
    }

    func stopTest() { tester.stop() }

    func loosen() {
        busy = "Loosening the wheel"
        tester.prepare(rotation: Int(settings.rotation)) { [weak self] problem in
            self?.busy = nil
            self?.message = problem
        }
    }

    /// For games that know nothing of us. ETS2, ATS and the service for Windows games set the rotation themselves.
    private func applyRotation() {
        guard mode == .joystick, !service, runningTest == nil, busy == nil else { return }
        tester.prepare(rotation: Int(settings.rotation)) { _ in }
    }

    // MARK: Installing

    /// Beside the app's own resources there is everything install.sh needs.
    private static let resources = Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")

    func install(_ arguments: String..., title: String) {
        run(Self.resources.appendingPathComponent("install.sh").path, arguments, title: title)
    }

    func switchNow() {
        run(Self.resources.appendingPathComponent("bin/tmx-switch").path, ["--confirm"], title: "Switching the wheel. Hands off")
    }

    private func run(_ program: String, _ arguments: [String], title: String) {
        guard live, busy == nil else { return }
        saveNow()
        busy = title
        Self.launch(program, arguments) { [weak self] status, output in
            self?.busy = nil
            if status != 0 {
                self?.message = output.isEmpty ? "That did not work (\(status))." : output
            } else {
                self?.message = output.split(separator: "\n").first { $0.hasPrefix("Note: ") }.map { String($0.dropFirst(6)) }
            }
            self?.refresh()
        }
    }

    func refresh() {
        Self.launch(Self.resources.appendingPathComponent("install.sh").path, ["games"]) { [weak self] status, output in
            guard let self, status == 0 else { return }
            let lines = output.split(separator: "\n")
            self.games = lines.compactMap(Game.init(line:))
            self.autoSwitch = lines.contains("agent\trunning")
            self.service = lines.contains("service\trunning")
        }
    }

    nonisolated private static func launch(_ program: String, _ arguments: [String],
                                           finished: @escaping @MainActor (Int32, String) -> Void) {
        DispatchQueue.global().async {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: program)
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice
            var status: Int32 = -1, output = ""
            do {
                try process.run()
                output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
                status = process.terminationStatus
            } catch {
                output = error.localizedDescription
            }
            let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async { finished(status, text) }
        }
    }
}
