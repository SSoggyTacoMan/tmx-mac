import Foundation

/// How the wheel reaches a game.
enum Route: String, Codable {
    case plugin  // our ETS2 and ATS plugin: everything works by itself
    case mac     // a Mac game that reads the wheel as a USB joystick
    case windows // a Windows game in CrossOver or Heroic
    case keys    // a game that knows no wheels: the wheel presses keys
}

/// A game we know something about, from games.json.
struct KnownGame: Codable, Equatable {
    let name: String
    let kind: Route
    let style: String
    let rotation: Int
    var steam: Int?
    var app: String?          // file name of a game that is not on Steam
    var wiki: String?         // its page on PCGamingWiki, where the next two come from
    var wheelListed: Bool?    // racing wheels are listed as supported
    var directInput: Bool?    // DirectInput is listed, which is how our force feedback gets in

    static func load(from file: URL) -> [KnownGame] {
        (try? JSONDecoder().decode([KnownGame].self, from: Data(contentsOf: file))) ?? []
    }
}

/// A game or program the user added.
struct AddedApp: Codable, Equatable {
    var name: String
    var path: String
}

/// One tile in the library.
struct GameEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let route: Route
    var known: KnownGame?
    var steam: Int?
    var path: String?         // where it is on this Mac, nil if it is not installed
    var isAdded = false

    var isInstalled: Bool { path != nil }
    var suggestedRotation: Int { known?.rotation ?? 270 }

    /// Whether this Mac shows the running program at this path as this game.
    func contains(program: String) -> Bool {
        guard let path else { return false }
        return program == path || program.hasPrefix(path + "/")
    }
}

/// Finds the games of Steam on this Mac by reading its own lists.
enum SteamLibrary {
    /// The values of a key in Valve's text format: "key"  "value".
    static func values(of key: String, in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false).map(String.init)
            return parts.count >= 5 && parts[1] == key ? parts[3] : nil
        }
    }

    static func folders(steam: URL) -> [URL] {
        let list = (try? String(contentsOf: steam.appendingPathComponent("steamapps/libraryfolders.vdf"), encoding: .utf8)) ?? ""
        var seen = Set<String>()
        return ([steam] + values(of: "path", in: list).map { URL(fileURLWithPath: $0) }).filter { seen.insert($0.path).inserted }
    }

    static func installed(steam: URL) -> [(id: Int, name: String, path: String)] {
        folders(steam: steam).flatMap { folder -> [(id: Int, name: String, path: String)] in
            let apps = folder.appendingPathComponent("steamapps")
            let files = (try? FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.lastPathComponent.hasPrefix("appmanifest_") }.compactMap { file in
                guard let text = try? String(contentsOf: file, encoding: .utf8),
                      let id = values(of: "appid", in: text).first.flatMap(Int.init),
                      let name = values(of: "name", in: text).first, let dir = values(of: "installdir", in: text).first,
                      id != 228980 else { return nil } // Steamworks Common Redistributables is no game
                return (id, name, apps.appendingPathComponent("common/\(dir)").path)
            }
        }
    }
}

enum Library {
    /// Everything we know, plus everything that is installed, installed games first.
    static func entries(known: [KnownGame], installed: [(id: Int, name: String, path: String)], added: [AddedApp],
                        findApp: (String) -> String?) -> [GameEntry] {
        var entries = known.map { game -> GameEntry in
            let steam = installed.first { $0.id == game.steam }
            return GameEntry(id: game.steam.map { "steam-\($0)" } ?? "app-\(game.name)", name: game.name, route: game.kind, known: game,
                             steam: game.steam, path: steam?.path ?? game.app.flatMap(findApp))
        }
        entries += installed.filter { game in !known.contains { $0.steam == game.id } }.map {
            GameEntry(id: "steam-\($0.id)", name: $0.name, route: .keys, steam: $0.id, path: $0.path)
        }
        entries += added.filter { app in !entries.contains { $0.path == app.path } }.map {
            GameEntry(id: "added-\($0.path)", name: $0.name, route: .keys, path: $0.path, isAdded: true)
        }
        // Wheel games first within each group, in the order of the catalogue.
        return entries.enumerated().sorted { a, b in
            let (x, y) = (rank(a.element), rank(b.element))
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }

    private static func rank(_ e: GameEntry) -> Int { (e.isInstalled ? 0 : 10) + (e.route == .keys ? 1 : 0) }

    static func findApp(_ file: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/Applications/", home + "/Applications/"].map { $0 + file }.first { FileManager.default.fileExists(atPath: $0) }
    }
}
