import AppKit
import ImageIO
import CoreImage

/// Cover art. Steam keeps it on this Mac for every game in the user's library; for the rest it comes from Steam's server.
enum Artwork {
    enum Kind: String { case cover = "library_600x900.jpg", hero = "library_hero.jpg" }

    static let steam = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Steam")
    private static let saved = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/TMX Control Panel")
    private static let memory: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 48 << 20 // bytes
        return cache
    }()

    static func address(_ id: Int, _ kind: Kind) -> URL {
        URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/\(kind.rawValue)")!
    }

    /// What can be shown without waiting for the network.
    static func local(_ id: Int, _ kind: Kind) -> NSImage? {
        remembered("\(id)/\(kind.rawValue)") { small(id, kind, kind == .cover ? 720 : 1920) }
    }

    private static func remembered(_ key: String, _ make: () -> CGImage?) -> NSImage? {
        if let image = memory.object(forKey: key as NSString) { return image }
        guard let picture = make() else { return nil }
        let image = NSImage(cgImage: picture, size: CGSize(width: picture.width, height: picture.height))
        memory.setObject(image, forKey: key as NSString, cost: picture.bytesPerRow * picture.height)
        return image
    }

    /// Reads a picture no larger than it is shown, which takes a fraction of the memory.
    private static func small(_ id: Int, _ kind: Kind, _ longest: Int) -> CGImage? {
        let folder = steam.appendingPathComponent("appcache/librarycache/\(id)")
        var files = [folder.appendingPathComponent(kind.rawValue), file(id, kind)]
        // Newer versions of Steam put each picture into a folder of its own.
        files += ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.appendingPathComponent(kind.rawValue) }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: longest] as CFDictionary
        return files.lazy.compactMap { CGImageSourceCreateWithURL($0 as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) } }.first
    }

    /// The same picture far out of focus. Done once and small, which is cheaper than blurring on every frame.
    static func blurred(_ id: Int) -> NSImage? {
        remembered("\(id)/blurred") {
            guard let full = small(id, .hero, 320).map({ CIImage(cgImage: $0) }) else { return nil }
            let wide = full.transformed(by: CGAffineTransform(scaleX: 320 / full.extent.width, y: 320 / full.extent.width))
            let soft = wide.clampedToExtent().applyingGaussianBlur(sigma: 16).cropped(to: wide.extent)
            return CIContext(options: [.cacheIntermediates: false]).createCGImage(soft, from: wide.extent)
        }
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
