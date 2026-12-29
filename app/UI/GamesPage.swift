import SwiftUI

struct GamesPage: View {
    @ObservedObject var model: Model

    var body: some View {
        NavigationStack(path: $model.path) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 22)], spacing: 26) {
                    ForEach(model.shownGames) { game in
                        NavigationLink(value: game.id) { GameTile(game: game, summary: model.summary(game), active: game == model.active) }.buttonStyle(.plain)
                            .contextMenu { menu(for: game) }
                    }
                }
                .padding(24)
            }
            .background { Backdrop() }
            .overlay { if model.shownGames.isEmpty { empty } }
            .dropDestination(for: URL.self) { files, _ in model.add(files) }
            .navigationTitle("Games")
            .searchable(text: $model.search, prompt: "Search")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $model.filter) { ForEach(LibraryFilter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Game", systemImage: "plus") { model.addGame() }.help("Add a game or program that isn't in the list")
                }
            }
            .navigationDestination(for: String.self) { id in
                if let game = model.library.first(where: { $0.id == id }) { GamePage(model: model, game: game) }
            }
        }
    }

    @ViewBuilder private func menu(for game: GameEntry) -> some View {
        if game.isInstalled { Button("Play") { model.play(game) } }
        Button(model.active == game ? "Stop Using" : "Use Now") { model.active = model.active == game ? nil : game }
        Divider()
        if let path = game.path { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) } }
        if let id = game.steam { Link("View on Steam", destination: URL(string: "https://store.steampowered.com/app/\(id)")!) }
        if game.isAdded { Button("Remove from Library", role: .destructive) { model.forget(game) } }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "gamecontroller").font(.system(size: 40)).foregroundStyle(.tertiary).padding(.bottom, 4)
            Text(model.search.isEmpty ? "No Games Installed" : "No Results").font(.title2.weight(.semibold))
            Text(model.search.isEmpty ? "Choose All to see what works with your wheel." : "Check the spelling, or choose All.").foregroundStyle(.secondary)
        }
    }
}

private struct GameTile: View {
    let game: GameEntry
    let summary: String
    let active: Bool
    @StateObject private var hover = Hover()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 3) {
            Cover(game: game)
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.18)) }
                .overlay(alignment: .topTrailing) {
                    if active { Image(systemName: "checkmark").font(.footnote.bold()).padding(8).glass(Circle()).padding(9) }
                }
                .shadow(color: .black.opacity(hover.isOver ? 0.32 : 0.18), radius: hover.isOver ? 14 : 7, y: hover.isOver ? 8 : 3)
                .scaleEffect(hover.isOver ? 1.025 : 1)
                .animation(.smooth(duration: 0.2), value: hover.isOver)
                .padding(.bottom, 7)
            Text(game.name).fontWeight(.medium).lineLimit(1)
            Text(active ? "Selected" : summary).font(.subheadline).foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).lineLimit(1)
        }
        .contentShape(Rectangle())
        .onHover { hover.isOver = $0 }
        .accessibilityElement(children: .combine)
    }
}

struct GamePage: View {
    @ObservedObject var model: Model
    let game: GameEntry

    var body: some View {
        let keys = model.state.usesKeys(game)
        ScrollView {
            VStack(spacing: 0) {
                header
                Form {
                    if let place = model.place(for: game) { plugIn(place) }
                    settings
                    if game.route != .plugin { control(keys) }
                    if game.route == .windows, !keys { WindowsSection(model: model) }
                    howToPlay(keys)
                    links
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(maxWidth: 720)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background { Backdrop(game: game) }
        .navigationTitle(game.name)
        .navigationBarBackButtonHidden() // ours is always there, also when the page was opened from somewhere else
        .toolbar {
            ToolbarItem(placement: .navigation) { Button("Back", systemImage: "chevron.backward") { model.path = [] }.help("Back to all games") }
        }
        .clearTitleBar()
    }

    private var header: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Group { if let id = game.steam { Art(id: id, kind: .hero) } else { Cover(game: game) } }
            .frame(height: 270)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 16) {
                    Cover(game: game).frame(width: 88, height: 132).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).shadow(radius: 8, y: 3)
                    VStack(alignment: .leading, spacing: 9) {
                        Text(game.name).font(.largeTitle.bold()).foregroundStyle(.white).lineLimit(2)
                        GlassGroup(spacing: 8) {
                            HStack(spacing: 8) { ForEach([game.known?.style, model.summary(game)].compactMap { $0 }, id: \.self, content: chip) }
                        }
                    }
                    Spacer(minLength: 0)
                    mainButton.controlSize(.large).disabled(model.busy != nil)
                }
                .padding(18)
                .background { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom) }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.16)) }
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
            .padding(.horizontal, 20)
            .padding(.top, 12)
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.callout.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 5).glass(Capsule())
    }

    @ViewBuilder private var mainButton: some View {
        if let place = model.place(for: game), !place.installed {
            Button("Set Up") { model.install("add", place.kind, place.path, title: "Setting Up") }.glassButton(prominent: true)
        } else if game.isInstalled {
            Button("Play", systemImage: "play.fill") { model.play(game) }.labelStyle(.titleAndIcon).glassButton(prominent: true)
        } else if model.active == game {
            Button("Stop Using") { model.active = nil }.glassButton()
        } else {
            Button("Use Now") { model.active = game }.glassButton(prominent: true)
                .help("Applies this game's settings to the wheel. Needed for games that this app can't see, such as Windows games.")
        }
    }

    private func plugIn(_ place: SetupPlace) -> some View {
        Section {
            LabeledContent("Plug-in", value: place.installed ? "Installed" : "Not Installed")
            if place.installed {
                HStack {
                    Spacer()
                    Button("Remove") { model.install("remove", place.kind, place.path, title: "Removing") }
                    Button("Repair") { model.install("add", place.kind, place.path, title: "Repairing") }
                }
                .disabled(model.busy != nil)
            }
        } footer: {
            Text("Gives the game steering, pedals, buttons and force feedback. Repair it after a game update.").foregroundStyle(.secondary)
        }
    }

    private var settings: some View {
        let own = model.state.games[game.id]
        return Section {
            Toggle("Custom settings for this game", isOn: Binding(get: { own != nil }, set: { on in
                model.state.games[game.id] = on ? Feel(rotation: game.suggestedRotation, strength: model.state.feel.strength) : nil
            }))
            if own != nil {
                FeelRows(feel: Binding(get: { model.state.games[game.id] ?? model.state.feel }, set: { model.state.games[game.id] = $0 }), kind: model.kind)
            } else {
                LabeledContent("Rotation", value: "\(model.state.feel.rotation)°")
                LabeledContent("Strength", value: "\(Int(model.state.feel.strength))%")
            }
        } footer: {
            if own == nil, game.suggestedRotation != model.state.feel.rotation {
                Text("A rotation of \(game.suggestedRotation)° suits this kind of game.").foregroundStyle(.secondary)
            }
        }
    }

    private func control(_ keys: Bool) -> some View {
        Section {
            Picker("Use the wheel as", selection: Binding(get: { keys }, set: { model.state.modes[game.id] = $0 == (game.route == .keys) ? nil : $0 })) {
                Text("Steering Wheel").tag(false)
                Text("Keyboard").tag(true)
            }
            if keys, !model.keyboardAllowed {
                LabeledContent("macOS must allow this app to press keys.") { Button("Allow…") { KeyboardDriver.askForPermission() } }
            }
        } footer: {
            Text(keys ? "The wheel presses keys. Works with any game you can play on a keyboard, but steering is less precise."
                      : "For games that support wheels or joysticks.").foregroundStyle(.secondary)
        }
    }

    private func howToPlay(_ keys: Bool) -> some View {
        Section("How to Play") {
            ForEach(Array(steps(keys).enumerated()), id: \.offset) { index, step in
                Label { Text(step).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "\(index + 1).circle") }
            }
        }
    }

    private func steps(_ keys: Bool) -> [String] {
        if keys {
            return [game.isInstalled ? "Click Play." : "Open the game, then click Use Now.",
                    "Steer, accelerate and brake. " + (game.isInstalled ? "Only this game receives the keys."
                        : "The keys go to whichever app is in front, so click Stop Using when you finish."),
                    "If the game uses other keys, change them in Buttons."]
        }
        switch game.route {
        case .plugin:
            return ["Connect the wheel before you open Steam.", "Choose your profile, then click OK when the game asks about SDK features. It asks every time.",
                    "Drive. Don't set up the wheel in the game's own options."]
        case .mac:
            return ["Connect the wheel before you open Steam.", "In the game's control options, choose the wheel and assign steering, accelerator and brake."]
                + (game.known?.wheelListed == true ? [] : ["If the game doesn't respond to the wheel, use it as a keyboard."])
        case .windows:
            return ["Install the game with CrossOver or Heroic, and set it up above.", "Click Use Now before you play.",
                    "In the game, choose the wheel, turn on force feedback, and set the rotation to \(model.state.feel(for: game).rotation)°."]
        case .keys: return []
        }
    }

    @ViewBuilder private var links: some View {
        let wiki = game.known?.wiki?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: "https://www.pcgamingwiki.com/wiki/\($0)#Input") }
        if game.steam != nil || wiki != nil || game.isAdded {
            Section {
                if let id = game.steam { Link("View on Steam", destination: URL(string: "https://store.steampowered.com/app/\(id)")!) }
                if let wiki { Link("Wheel support on PCGamingWiki", destination: wiki) }
                if game.isAdded { Button("Remove from Library", role: .destructive) { model.forget(game) } }
            }
        }
    }
}

/// CrossOver bottles and Heroic games.
private struct WindowsSection: View {
    @ObservedObject var model: Model

    var body: some View {
        let places = model.places.filter(\.isWindows)
        Section {
            if places.isEmpty {
                Text("No CrossOver bottles or Heroic games found.").foregroundStyle(.secondary)
                Link("Get Heroic", destination: URL(string: "https://heroicgameslauncher.com")!)
                Link("Get CrossOver", destination: URL(string: "https://www.codeweavers.com/crossover")!)
            }
            ForEach(places) { place in
                LabeledContent {
                    if place.installed { Button("Remove") { model.install("remove", place.kind, place.path, title: "Removing") } }
                    Button(place.installed ? "Repair" : "Set Up") { model.install("add", place.kind, place.path, title: "Setting Up") }
                } label: {
                    Text(place.name)
                    Text(place.installed ? "\(place.origin), set up" : place.origin)
                }
                .disabled(model.busy != nil)
            }
        } header: {
            Text("Force Feedback for Windows Games")
        } footer: {
            Text("Works with games that use DirectInput. Some online games don't run this way because of their anti-cheat.").foregroundStyle(.secondary)
        }
    }
}
