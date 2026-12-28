import Foundation
#if canImport(UIKit)
import UIKit
import SwiftUI
#endif

nonisolated struct GameManifest: Codable, Equatable {
    let schemaVersion: Int
    let version: Int
    let files: [String: String]

    static func read(_ url: URL) -> Self? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

/// A release directory never changes. Readers switch only after the whole release has passed validation.
nonisolated struct GameFiles: Sendable {
    static let group = "group.Zachary-Buschmann.clash-widgets"
    static let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
        .appendingPathComponent("GameCatalog-v1")
    static let bundleJSON = Bundle.main.url(forResource: "json", withExtension: nil)
    static let bundled = GameManifest.read((bundleJSON ?? Bundle.main.bundleURL).appendingPathComponent("game_manifest.json"))
    let root: URL?
    let manifest: GameManifest?
    var revision: String { root?.path ?? "bundle" }
    var version: Int { manifest?.version ?? 0 }
    var json: URL? { root?.appendingPathComponent("json") ?? Self.bundleJSON }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var selected = readSelected()
    static var current: Self { lock.withLock { selected } }

    static func readSelected() -> Self {
        let isWidget = Bundle.main.bundleURL.pathExtension == "appex"
        let defaults = isWidget ? UserDefaults(suiteName: group) : UserDefaults.standard
        return read(environment: defaults?.string(forKey: "remoteContent.environment") ?? "live")
    }

    static func read(environment: String, container: URL? = container, bundled: GameManifest? = bundled) -> Self {
        let fallback = Self(root: nil, manifest: bundled)
        guard let folder = container?.appendingPathComponent(environment == "development" ? "development" : "live"),
              let version = try? String(contentsOf: folder.appendingPathComponent("current"), encoding: .utf8),
              let number = Int(version), number > fallback.version else { return fallback }
        let root = folder.appendingPathComponent(String(number))
        guard let manifest = GameManifest.read(root.appendingPathComponent("game_manifest.json")),
              manifest.schemaVersion == 1, manifest.version == number,
              manifest.files.keys.allSatisfy({ path in
                  if path.hasPrefix("assets/"), bundled?.files[path] == manifest.files[path] { return true }
                  return FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
              })
        else { return fallback }
        return Self(root: root, manifest: manifest)
    }

    static func select(_ snapshot: Self) {
        lock.withLock { selected = snapshot }
    }

    static func key(_ name: String) -> String { current.revision + "/" + name }

    #if canImport(UIKit)
    private static let icons: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    static func uiImage(named name: String) -> UIImage? {
        let files = current
        let path = "assets/\(name).png"
        guard let root = files.root, files.manifest?.files[path] != bundled?.files[path] else { return UIImage(named: name) }
        let url = root.appendingPathComponent(path)
        if let image = icons.object(forKey: url.path as NSString) { return image }
        guard let image = UIImage(contentsOfFile: url.path) else { return UIImage(named: name) }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        icons.setObject(image, forKey: url.path as NSString, cost: cost)
        return image
    }

    @MainActor static func image(_ name: String) -> Image {
        uiImage(named: name).map { Image(uiImage: $0) } ?? Image(name)
    }
    #endif
}

/// Keep expensive tables warm until their backing snapshot changes.
nonisolated final class GameCache<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: (String, Value)?
    func value(_ load: () -> Value) -> Value {
        lock.withLock {
            let key = GameFiles.current.revision
            if let cached, cached.0 == key { return cached.1 }
            let result = load()
            cached = (key, result)
            return result
        }
    }
}
