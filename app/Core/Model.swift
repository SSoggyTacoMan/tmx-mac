import AppKit
import Combine
import CryptoKit
import UniformTypeIdentifiers

/// A place the installer can set up, as listed by "install.sh games": ETS2, ATS, a CrossOver bottle or a Heroic game.
struct SetupPlace: Identifiable, Equatable {
    let kind, name, path: String
    let installed: Bool
    var id: String { kind + path }
    var isWindows: Bool { kind == "crossover" || kind == "prefix" }
    var origin: String { kind == "crossover" ? "CrossOver bottle" : kind == "prefix" ? "Heroic" : "Mac" }

    init(kind: String, name: String, path: String, installed: Bool) {
        (self.kind, self.name, self.path, self.installed) = (kind, name, path, installed)
    }

    init?(line: Substring) {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count == 4 else { return nil }
        self.init(kind: f[0], name: f[1], path: f[2], installed: f[3] == "installed")
    }
}

enum Page: String, CaseIterable, Identifiable {
    case wheel = "Wheel", games = "Games", forces = "Force Feedback", buttons = "Buttons"
    var id: String { rawValue }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case installed = "Installed", wheel = "Made for Wheels", all = "All"
    var id: String { rawValue }
}

/// Where the wheel is right now. Apart from the rest, because it changes sixty times a second.
/// SwiftUI only hears of what changes now and then. What moves with the wheel listens to `moves` and draws itself.
@MainActor
final class LiveInput: ObservableObject {
    let moves = CurrentValueSubject<WheelInput?, Never>(nil)
    @Published private(set) var isConnected = false
    @Published private(set) var pressed: [Int] = []

    var input: WheelInput? {
        get { moves.value }
        set {
            guard newValue != moves.value else { return }
            moves.send(newValue)
            let now = newValue.map { input in Controls.names.indices.filter(input.isPressed) } ?? []
            if now != pressed { pressed = now }
            if (newValue != nil) != isConnected { isConnected = newValue != nil }
        }
    }
}

@MainActor
final class Model: ObservableObject {
    // The wheel and this Mac
    let wheel = LiveInput()
    @Published var mode = WheelMode.missing
    @Published var steamRuns = false
    @Published var places: [SetupPlace] = []
    @Published var autoSwitch = false
    @Published var service = false
    @Published var keyboardAllowed = false

    // Settings
    @Published var state = PanelState() { didSet { if state != oldValue { changed() } } }
    @Published var settings = ffb_settings_default() { didSet { changed() } }

    // Games
    @Published var library: [GameEntry] = []
    @Published var active: GameEntry? { didSet { if active != oldValue { changed() } } }
    private(set) var activeIsRunning = false
    @Published var forcesPaused = false { didSet { if forcesPaused != oldValue { changed() } } }

    // What the window shows. Here and not in @State, which newer SDKs can only build with full Xcode.
    @Published var page = Page.wheel
    @Published var path: [String] = [] // the id of the game whose page is open
    @Published var filter = LibraryFilter.installed
    @Published var search = ""
    @Published var buttonsForKeys = false
    @Published var showsInspector = true
    @Published var tunesTrucks = false
    @Published var tunesWindows = false
    @Published var askingToTest: Motor.Test?
    @Published var askingToRemove = false
    @Published var busy: String?
    @Published var message: String?
    @Published var runningTest: Motor.Test?
    @Published var newVersion: String?

    // The setup assistant and the calibration, while they are open
    @Published var setup: SetupStep?
    @Published var calibrator: Calibrator?
    @Published var calibrationProblem: String?
    @Published var showsCalibration = false
    @Published var settling = false // just woken up, and still finding its centre
    @Published var wakesByItself = true // what the assistant will turn on
    @Published var triedMotor = false
    @Published var feltMotor: Bool?
    var warnedAboutMoving = false

    static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
        ?? NSDictionary(contentsOfFile: "app/Info.plist")?["CFBundleShortVersionString"]) as? String ?? "0"
    static let project = URL(string: "https://github.com/SSoggyTacoMan/tmx-mac")!
    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/tmxffb")

    private let reader = WheelReader(), motor = Motor()
    private lazy var keyboard = KeyboardDriver(input: { [reader] in reader.input }, send: sendKey)
    private let sendKey: (Int, Bool) -> Void
    private let live: Bool
    private var known: [KnownGame] = []
    private var timers: [Timer] = [], follower: Timer?
    private var save: DispatchWorkItem?
    private var loading = false
    private var appliedRotation = 0
    private var checkedBefore = false
    private var halfWay = 0
    private var programs: [pid_t: (started: UInt64, id: String?, path: String?)] = [:]

    init(live: Bool = true, sendKey: @escaping (Int, Bool) -> Void = KeyboardDriver.post) {
        self.live = live
        self.sendKey = sendKey
        known = KnownGame.load(from: Self.resources.appendingPathComponent("games.json"))
        guard live else { return }
        load()
        changed() // if the app ended while the forces were paused, the files still say so
        rescan()
        reader.start()
        follow(every: Self.unseen)
        every(2) { $0.checkSystem() }
        checkSystem()
        refresh()
        if !state.guideDone { setup = .welcome }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSystem() }
        }
    }

    private func every(_ seconds: Double, _ action: @escaping @MainActor (Model) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        timer.tolerance = seconds / 4
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private static let unseen = 0.25

    /// Looks at the wheel as often as somebody can see it: seldom while no window is open, and half as often behind a game.
    private func follow(every seconds: Double) {
        follower?.invalidate()
        var looked = 0.0
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.showInput()
                let now = ProcessInfo.processInfo.systemUptime
                guard now - looked >= Self.unseen * 0.9 else { return }
                looked = now
                let wanted = self.pace
                if wanted != seconds { self.follow(every: wanted) }
            }
        }
        timer.tolerance = seconds == Self.unseen ? 0.05 : 0
        RunLoop.main.add(timer, forMode: .common)
        follower = timer
    }

    private var pace: Double {
        if calibrator != nil { return 1 / 60 }
        // The item in the menu bar is a window too, but only an icon wide.
        let isSeen = NSApp?.windows.contains { $0.frame.width > 100 && $0.occlusionState.contains(.visible) } ?? false
        return !isSeen || wheel.input == nil ? Self.unseen : NSApp.isActive ? 1 / 60 : 1 / 30
    }

    private func showInput() {
        // While calibrating, show the wheel the way it will be afterwards.
        let newest = calibrator.map { steps in reader.raw.map { WheelInput($0, steps.result, rotation: feel.rotation) } } ?? reader.input
        if newest != wheel.input { wheel.input = newest }
        guard var steps = calibrator else { return }
        guard let raw = reader.raw else { return stopCalibration(because: "The wheel was disconnected. Connect it, then start again.") }
        steps.feed(raw, at: ProcessInfo.processInfo.systemUptime)
        if steps != calibrator { calibrator = steps }
    }

    /// When a process started, in microseconds. 0 if the system does not tell.
    nonisolated static func start(of process: pid_t) -> UInt64 {
        var info = proc_bsdinfo()
        guard proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return 0 }
        return info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }

    private func checkSystem() {
        // Asking the system what a program is takes long, even whether two are the same, so each is asked about once.
        // It is known by its number and by when it started, because numbers are used again.
        programs = Dictionary(NSWorkspace.shared.runningApplications.compactMap { app in
            let id = app.processIdentifier, started = Self.start(of: id)
            guard id >= 0 else { return nil }
            if let known = programs[id], known.started == started { return (id, known) }
            return (id, (started, app.bundleIdentifier, app.bundleURL?.path))
        }, uniquingKeysWith: { first, _ in first })
        var newMode = WheelMode.current()
        // A TMX is only passing through here. A T150 starts here, and stays until it is woken.
        halfWay = newMode == .switching ? halfWay + 1 : 0
        if halfWay > 3 { newMode = .powerOn }
        if newMode == .joystick, let kind = WheelMode.kind(), kind != state.calibration.kind {
            // What was learned about one wheel is wrong for the other.
            let first = state.calibration.kind == nil
            if !first { state.calibration = Calibration() }
            state.calibration.kind = kind
        }
        if newMode != mode {
            settling = newMode == .joystick && checkedBefore
            mode = newMode
            appliedRotation = 0
            // Not at once: a wheel that has just been switched is still finding its centre.
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                self?.settling = false
                self?.applyToWheel()
            }
        }
        checkedBefore = true
        let steam = programs.values.contains { $0.id == "com.valvesoftware.steam" }
        if steam != steamRuns { steamRuns = steam }
        let allowed = KeyboardDriver.isAllowed
        if allowed != keyboardAllowed { keyboardAllowed = allowed }

        // The game that runs decides about rotation, strength and keyboard mode.
        if let game = library.first(where: { entry in programs.values.contains { $0.path.map(entry.contains(program:)) ?? false } }) {
            if !activeIsRunning || active != game { (activeIsRunning, active) = (true, game) } // assigning alone would redraw every view
        } else if activeIsRunning {
            activeIsRunning = false
            active = nil
            forcesPaused = false // or the next game would seem broken
        }
        applyToWheel()
    }

    // MARK: Games

    /// Beside the app's own resources there is everything install.sh needs. Outside an app, while building, the source folder does.
    static let resources = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.resourceURL! : URL(fileURLWithPath: "app")

    func rescan() {
        library = Library.entries(known: known, installed: SteamLibrary.installed(steam: Artwork.steam), added: state.added, findApp: Library.findApp)
    }

    /// Fills the library with made-up installations, for pictures.
    func pretend(installed names: Set<String>) {
        library = Library.entries(known: known, installed: known.filter { names.contains($0.name) }.compactMap { g in
            g.steam.map { ($0, g.name, "/pretend/\(g.name)") }
        }, added: [], findApp: { _ in nil })
    }

    var selected: GameEntry? { path.last.flatMap { id in library.first { $0.id == id } } }

    func open(_ game: GameEntry) {
        page = .games
        path = [game.id]
    }

    var shownGames: [GameEntry] {
        library.filter { game in
            switch filter {
            case .installed: return game.isInstalled
            case .wheel: return game.route != .keys
            case .all: return true
            }
        }.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    func place(for game: GameEntry) -> SetupPlace? {
        guard game.route == .plugin else { return nil }
        return places.first { $0.kind == (game.steam == 227300 ? "ets2" : "ats") }
    }

    /// Starts a game, and remembers it as the one that is played.
    func play(_ game: GameEntry) {
        active = game
        activeIsRunning = false
        if let id = game.steam {
            NSWorkspace.shared.open(URL(string: "steam://rungameid/\(id)")!)
        } else if let path = game.path {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    /// Programs dropped onto the library.
    func add(_ files: [URL]) -> Bool {
        let apps = files.filter { $0.pathExtension == "app" }
        for app in apps where !library.contains(where: { $0.path == app.path }) {
            state.added.append(AddedApp(name: app.deletingPathExtension().lastPathComponent, path: app.path))
        }
        if !apps.isEmpty { rescan() }
        return !apps.isEmpty
    }

    func addGame() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Add"
        panel.message = "Choose a game or program to use with the wheel."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = add([url])
        if let game = library.first(where: { $0.path == url.path }) { open(game) }
    }

    func forget(_ game: GameEntry) {
        state.added.removeAll { $0.path == game.path }
        state.games[game.id] = nil
        state.modes[game.id] = nil
        path = []
        rescan()
    }

    // MARK: Settings

    /// What is set for the game that is played, or for all.
    var chosenFeel: Feel {
        var feel = state.feel(for: active)
        feel.rotation = min(feel.rotation, kind.furthest)
        return feel
    }

    /// What counts at this moment.
    var feel: Feel {
        var feel = chosenFeel
        if forcesPaused { feel.strength = 0 }
        return feel
    }

    /// ETS2, ATS and Windows games bring their own forces, and set the rotation themselves. The others only get centring.
    var gameSendsForces: Bool { active?.route == .plugin || (active?.route == .windows && !keysAreOn) }

    func useKeys(_ on: Bool, for game: GameEntry) { state.modes[game.id] = on == (game.route == .keys) ? nil : on }
    var kind: WheelKind { state.calibration.kind ?? .tmx }
    var wheelTitle: String { mode == .joystick ? kind.name : "Wheel" }
    var keysAreOn: Bool { active.map(state.usesKeys) ?? false }

    private var file: URL { Self.support.appendingPathComponent("panel.json") }

    func load() {
        loading = true
        defer { loading = false }
        var path = [CChar](repeating: 0, count: 1024)
        var badLine: Int32 = 0
        if ffb_settings_path(&path, path.count) { ffb_settings_load(&settings, path, &badLine) }
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(PanelState.self, from: data) {
            state = saved
        } else {
            state.feel = Feel(rotation: Int(settings.rotation), strength: Double(settings.strength) * 100)
        }
    }

    /// Saves a moment after the last change. ETS2 looks at its file every second.
    private func changed() {
        guard live, !loading else { return }
        applyToWheel()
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
        var effective = settings
        effective.rotation = Float(feel.rotation)
        effective.strength = Float(feel.strength / 100)
        let c = state.calibration
        effective.wheel_centre = Float(c.centre)
        (effective.gas_released, effective.gas_pressed) = (Float(c.gas.released), Float(c.gas.pressed))
        (effective.brake_released, effective.brake_pressed) = (Float(c.brake.released), Float(c.brake.pressed))
        guard ffb_settings_path(&path, path.count), ffb_settings_format(&effective, &text, text.count) else { return }
        do {
            try FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state).write(to: file, options: .atomic)
            try String(cString: text).write(to: URL(fileURLWithPath: String(cString: path)), atomically: true, encoding: .utf8)
            try state.windows.text(for: feel).write(to: Self.support.appendingPathComponent("windows.conf"), atomically: true, encoding: .utf8)
        } catch {
            message = "Your settings could not be saved. \(error.localizedDescription)"
        }
        if service { Self.launch("/bin/launchctl", ["kill", "SIGUSR1", "gui/\(getuid())/local.tmx-ffb"]) { _, _ in } }
    }

    /// Brings keyboard mode, centring and rotation in line with the game. Cheap when nothing changed.
    private func applyToWheel() {
        guard live else { return }
        let ready = mode == .joystick
        reader.use(state.calibration, rotation: feel.rotation)
        keyboard.update(ready && keysAreOn && keyboardAllowed && calibrator == nil ? state.keyboard : nil, rotation: feel.rotation, paused: !gameIsInFront)

        let ownForces = gameSendsForces
        let hold = ready && active != nil && !ownForces && state.centring > 0 && !forcesPaused && runningTest == nil && calibrator == nil
        motor.hold(hold ? Motor.centring(state.centring) : nil, rotation: feel.rotation)
        if ready, !hold, !ownForces, !service, appliedRotation != feel.rotation, runningTest == nil, busy == nil {
            motor.prepare(rotation: feel.rotation) { _ in }
        }
        if ready { appliedRotation = feel.rotation }
    }

    /// Keys must only ever reach the game: a brake pedal should not type an S into somebody's homework.
    private var gameIsInFront: Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return false }
        guard activeIsRunning, let active else { return true } // a Windows game, which we cannot recognise
        return front.bundleURL.map { active.contains(program: $0.path) } ?? false
    }

    func resetForces() {
        var fresh = ffb_settings_default()
        for i in 0..<Int32(TMX_CONTROL_COUNT) { settings_set_action(&fresh, i, action(Int(i))) }
        settings = fresh
        state.feel = Feel()
        state.windows = WindowsForces()
        state.centring = PanelState().centring
    }

    func action(_ control: Int) -> String {
        withUnsafePointer(to: settings) { String(cString: settings_action($0, Int32(control))) }
    }

    func setAction(_ control: Int, _ name: String) {
        var changed = settings
        settings_set_action(&changed, Int32(control), name)
        settings = changed
    }

    /// Changes the strength or rotation that counts at this moment, whichever place it comes from.
    func adjust(_ change: (inout Feel) -> Void) {
        if let id = active?.id, var own = state.games[id] {
            change(&own)
            state.games[id] = own
        } else {
            change(&state.feel)
        }
    }

    // MARK: Motor

    func test(_ test: Motor.Test) {
        guard live, runningTest == nil, busy == nil else { return }
        runningTest = test
        motor.run(test, rotation: feel.rotation) { [weak self] problem in
            self?.runningTest = nil
            self?.message = problem
        }
    }

    func stopTest() { motor.stopTest() }

    /// The page around it has told what will happen. The question follows only if the motor really ran.
    func testMotorInSetup() {
        guard live, runningTest == nil, busy == nil else { return }
        (runningTest, triedMotor, feltMotor) = (.centre, false, nil)
        motor.run(.centre, rotation: feel.rotation) { [weak self] problem in
            self?.runningTest = nil
            self?.triedMotor = true
            if problem != nil { self?.feltMotor = false }
        }
    }

    func loosen() {
        busy = "Loosening the wheel"
        motor.prepare(rotation: feel.rotation) { [weak self] problem in
            self?.busy = nil
            self?.message = problem
        }
    }

    /// Lets go of every key and force. They would also end by themselves.
    func shutDown() {
        stopTest()
        forcesPaused = false // is not kept, so the files must not say so either
        motor.hold(nil, rotation: feel.rotation)
        keyboard.update(nil, rotation: feel.rotation, paused: true)
        saveNow()
        Thread.sleep(forTimeInterval: 0.05)
    }

    // MARK: Calibration and setup

    /// The wheel has to be loose, and has to turn as far as we think, or its degrees would mean something else.
    func startCalibration() {
        calibrationProblem = nil
        guard live, busy == nil, runningTest == nil else { return }
        busy = "Preparing the Wheel"
        motor.hold(nil, rotation: feel.rotation)
        motor.prepare(rotation: feel.rotation) { [weak self] problem in
            guard let self else { return }
            self.busy = nil
            self.calibrationProblem = problem
            if problem == nil { self.calibrator = Calibrator(old: self.state.calibration, rotation: self.feel.rotation) }
        }
    }

    func setCentre() { if let raw = reader.raw { calibrator?.setCentre(raw) } }

    /// The buttons are one step, although they are asked for one by one.
    func skipCalibrationStep() {
        if calibrator?.step == .buttons { calibrator?.skipAllButtons() } else { calibrator?.skip() }
    }

    func stopCalibration(because problem: String? = nil) {
        calibrator = nil
        calibrationProblem = problem
    }

    func saveCalibration() {
        guard var result = calibrator?.result else { return }
        result.date = Date()
        calibrator = nil
        state.calibration = result
    }

    func continueSetup() {
        guard let step = setup else { return }
        if step == .welcome, wakesByItself, !autoSwitch { install("agent", title: "Turning On") }
        if step == .calibrate { calibrator?.step == .finished ? saveCalibration() : stopCalibration() }
        (triedMotor, feltMotor) = (false, nil)
        switch step {
        case .finished: endSetup()
        case .connect where mode != .joystick: setup = .game // nothing to calibrate or to test yet
        default: setup = step.next
        }
    }

    func goBackInSetup() {
        // Within the calibration, first through its own steps.
        if setup == .calibrate, let step = calibrator?.step, step != .centre {
            calibrator?.back()
            return
        }
        stopCalibration()
        (triedMotor, feltMotor) = (false, nil)
        setup = setup == .game && mode != .joystick ? .connect : setup?.previous ?? setup
    }

    func endSetup() {
        stopCalibration()
        stopTest()
        setup = nil
        state.guideDone = true
    }

    func quitSteam() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.valvesoftware.steam").forEach { $0.terminate() }
    }

    // MARK: Installing

    func install(_ arguments: String..., title: String) {
        run(Self.resources.appendingPathComponent("install.sh").path, arguments, title: title)
    }

    func switchNow() {
        run(Self.resources.appendingPathComponent("bin/tmx-switch").path, ["--confirm"], title: "Getting the wheel ready. Hands off")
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
        guard live else { return }
        Self.launch(Self.resources.appendingPathComponent("install.sh").path, ["games"]) { [weak self] status, output in
            guard let self, status == 0 else { return }
            let lines = output.split(separator: "\n")
            self.places = lines.compactMap(SetupPlace.init(line:))
            self.autoSwitch = lines.contains("agent\trunning")
            self.service = lines.contains("service\trunning")
        }
    }

    func copyReport() {
        Self.launch(Self.resources.appendingPathComponent("install.sh").path, ["status"]) { [weak self] _, output in
            let system = ProcessInfo.processInfo.operatingSystemVersionString
            let learned = self?.state.calibration.buttons.sorted { $0.value < $1.value }.map { "\($0.key) \($0.value + 1)" } ?? []
            let buttons = "buttons: " + (learned.isEmpty ? "not learned" : learned.joined(separator: ", "))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("TMX Control Panel \(Self.version), macOS \(system)\n\(output)\n\(buttons)", forType: .string)
            self?.message = "Copied. Paste it into your report. It has no names or serial numbers in it."
        }
    }

    // MARK: Updates

    private struct Release: Decodable {
        let tag_name: String
        let assets: [Asset]
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
    }
    /// The newest release's disk image and checksums, kept while the alert is up.
    private var update: (image: URL, sums: URL?)?

    func lookForUpdate() {
        busy = "Looking for a new version"
        update = nil
        Task {
            let address = URL(string: "https://api.github.com/repos/SSoggyTacoMan/tmx-mac/releases?per_page=1")!
            let newest = (try? await URLSession.shared.data(from: address)).flatMap { try? JSONDecoder().decode([Release].self, from: $0.0) }?.first
            busy = nil
            guard let newest else { return message = "GitHub could not be reached. Try again later." }
            let version = newest.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            guard Self.isNewer(version, than: Self.version) else { return message = "You have the newest version, \(Self.version)." }
            guard let image = newest.assets.first(where: { $0.name == "TMX-Control-Panel.dmg" })?.browser_download_url else {
                return message = "Version \(version) has no app to download. Get it from the releases page instead."
            }
            update = (image, newest.assets.first { $0.name == "SHA256SUMS" }?.browser_download_url)
            newVersion = version
        }
    }

    /// Downloads the disk image from GitHub, checks it, puts the app where this one is and opens it.
    func installUpdate() {
        guard let update, let version = newVersion else { return }
        newVersion = nil
        busy = "Downloading version \(version)"
        Task { [weak self] in
            do {
                try await Self.fetchAndInstall(update, version: version) { [weak self] text in
                    Task { @MainActor in self?.busy = text }
                }
                self?.update = nil
                self?.busy = nil
                self?.message = "Version \(version) is installed. The app opens again now."
                Self.launch("/usr/bin/open", ["-n", Self.destination.path]) { [weak self] status, _ in
                    guard let self else { return }
                    if status == 0 { NSApp?.terminate(nil) } else { self.message = "Installed. Open \(Self.destination.lastPathComponent) yourself." }
                }
            } catch {
                self?.busy = nil
                self?.message = (error as? UpdateError)?.text ?? "The update did not finish: \(error.localizedDescription)"
            }
        }
    }

    /// All the download, check, mount and swap work, off the main thread. Cleans up after itself either way.
    nonisolated private static func fetchAndInstall(_ update: (image: URL, sums: URL?), version: String,
                                                    progress: @MainActor @Sendable (String) -> Void) async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("tmx-update-\(version)")
        try? files.removeItem(at: folder)
        defer { try? files.removeItem(at: folder) }
        let image = folder.appendingPathComponent("TMX-Control-Panel.dmg")
        let mount = folder.appendingPathComponent("image")
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        let (downloaded, _) = try await URLSession.shared.download(from: update.image)
        try files.moveItem(at: downloaded, to: image)
        try await check(image, against: update.sums)
        await progress("Installing version \(version)")
        _ = try await run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, image.path])
        do {
            let app = mount.appendingPathComponent("TMX Control Panel.app")
            guard files.fileExists(atPath: app.path) else { throw UpdateError.noApp }
            try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try replace(at: destination, with: app)
            _ = try? await run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])
        } catch {
            _ = try? await run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])
            throw error
        }
    }

    /// Where the new app goes: next to this one when that folder can be written, else ~/Applications.
    nonisolated private static var destination: URL {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app", FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path) {
            return bundle
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/TMX Control Panel.app")
    }

    /// Moves the old app aside and copies the new one in its place. If the copy fails halfway,
    /// clears the half-written app so the old one can move back.
    nonisolated private static func replace(at place: URL, with app: URL) throws {
        let files = FileManager.default
        let old = place.deletingLastPathComponent().appendingPathComponent(".\(place.lastPathComponent).old-\(ProcessInfo.processInfo.processIdentifier)")
        try? files.removeItem(at: old)
        if files.fileExists(atPath: place.path) { try files.moveItem(at: place, to: old) }
        do {
            try files.copyItem(at: app, to: place)
        } catch {
            try? files.removeItem(at: place)
            try? files.moveItem(at: old, to: place)
            throw error
        }
        try? files.removeItem(at: old)
    }

    /// Compares the image's digest with the release's SHA256SUMS. Without the file, says so rather than guessing.
    nonisolated private static func check(_ image: URL, against sums: URL?) async throws {
        guard let sums else { throw UpdateError.noChecksums }
        let (data, _) = try await URLSession.shared.data(from: sums)
        let wanted = String(decoding: data, as: UTF8.self).split(separator: "\n").first { line in
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            return fields.count == 2 && fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "*")) == image.lastPathComponent
        }?.split(separator: " ").first.map(String.init)
        guard let wanted else { throw UpdateError.noChecksums }
        let digest = SHA256.hash(data: try Data(contentsOf: image)).map { String(format: "%02x", $0) }.joined()
        guard digest == wanted else { throw UpdateError.wrongChecksum }
    }

    private enum UpdateError: Error {
        case noApp, noChecksums, wrongChecksum, failed(String)
        var text: String {
            switch self {
            case .noApp: "The downloaded image has no app in it. Get it from the releases page instead."
            case .noChecksums: "The release has no checksums to check against, so nothing was installed."
            case .wrongChecksum: "The download does not match its checksum. Nothing was installed - try again later."
            case .failed(let why): "The update did not finish. \(why)"
            }
        }
    }

    /// Like `launch`, but throws instead of calling back, so async update steps can use it.
    nonisolated private static func run(_ program: String, _ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { done in
            launch(program, arguments) { status, output in
                if status == 0 { done.resume(returning: output) } else { done.resume(throwing: UpdateError.failed(output)) }
            }
        }
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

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
