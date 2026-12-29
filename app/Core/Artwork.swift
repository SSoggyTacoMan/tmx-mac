import AppKit
import CoreImage

/// Cover art. Steam keeps it on this Mac for every game in the user's library; for the rest it comes from Steam's server.
enum Artwork {
    enum Kind: String { case cover = "library_600x900.jpg", hero = "library_hero.jpg" }

    static let steam = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Steam")
    private static let saved = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/TMX Control Panel")
    private static let memory = NSCache<NSString, NSImage>()

    static func address(_ id: Int, _ kind: Kind) -> URL {
        URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/\(kind.rawValue)")!
    }

    /// What can be shown without waiting for the network.
    static func local(_ id: Int, _ kind: Kind) -> NSImage? {
        let key = "\(id)/\(kind.rawValue)" as NSString
        if let image = memory.object(forKey: key) { return image }
        let folder = steam.appendingPathComponent("appcache/librarycache/\(id)")
        var files = [folder.appendingPathComponent(kind.rawValue), file(id, kind)]
        // Newer versions of Steam put each picture into a folder of its own.
        files += ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.appendingPathComponent(kind.rawValue) }
        guard let image = files.lazy.compactMap({ NSImage(contentsOf: $0) }).first else { return nil }
        memory.setObject(image, forKey: key)
        return image
    }

    /// The same picture far out of focus. Done once and small, which is cheaper than blurring on every frame.
    static func blurred(_ id: Int) -> NSImage? {
        let key = "\(id)/blurred" as NSString
        if let image = memory.object(forKey: key) { return image }
        guard let data = local(id, .hero)?.tiffRepresentation, let full = CIImage(data: data) else { return nil }
        let small = full.transformed(by: CGAffineTransform(scaleX: 320 / full.extent.width, y: 320 / full.extent.width))
        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: 16).cropped(to: small.extent)
        guard let result = CIContext().createCGImage(soft, from: small.extent) else { return nil }
        let image = NSImage(cgImage: result, size: small.extent.size)
        memory.setObject(image, forKey: key)
        return image
    }

    private static func file(_ id: Int, _ kind: Kind) -> URL { saved.appendingPathComponent("\(id)-\(kind.rawValue)") }

    /// Downloads a picture and keeps it. nil if there is none, or no connection.
    static func download(_ id: Int, _ kind: Kind) async -> NSImage? {
        guard let (data, response) = try? await URLSession.shared.data(from: address(id, kind)),
              (response as? HTTPURLResponse)?.statusCode == 200, NSImage(data: data) != nil else { return nil }
        keep(data, id, kind)
        return local(id, kind)
    }

    static func keep(_ data: Data, _ id: Int, _ kind: Kind) {
        try? FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        try? data.write(to: file(id, kind), options: .atomic)
    }
}
