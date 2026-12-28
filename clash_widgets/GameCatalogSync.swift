import Foundation
import CryptoKit
import ImageIO
#if canImport(UIKit)
import UIKit
#endif

extension Notification.Name {
    static let gameCatalogChanged = Notification.Name("GameCatalogChanged")
}

/// The manifest is a full inventory. Resolve each hash from disk, the shipped JSON, or HTTPS, in that order.
nonisolated struct GameCatalogSync {
    let folder: URL
    let bundledJSON: URL
    let baseline: GameManifest

    static func due(now: Date, force: Bool, success: Date?, attempt: Date?,
                    sameBuild: Bool, calendar: Calendar = .current) -> Bool {
        if force { return true }
        if sameBuild, let success, calendar.isDate(now, inSameDayAs: success),
           (attempt ?? .distantPast) <= success { return false }
        if let attempt, calendar.isDate(now, inSameDayAs: attempt),
           (0..<900).contains(now.timeIntervalSince(attempt)) { return false }
        return true
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @concurrent func install(_ manifest: GameManifest, over current: GameFiles,
                 download: (String, String) async throws -> Data) async throws -> GameFiles {
        guard manifest.schemaVersion == 1, manifest.version > 0, manifest.files.count <= 1500 else {
            throw CatalogError.invalid("Unsupported manifest")
        }
        if manifest.version < current.version { return current }
        if manifest.version == current.version {
            guard current.manifest == manifest else { throw CatalogError.invalid("Version reused") }
            return current
        }
        let required = Set(baseline.files.keys.filter { $0.hasPrefix("json/") })
        guard Set(manifest.files.keys.filter { $0.hasPrefix("json/") }) == required else {
            throw CatalogError.invalid("Incomplete or incompatible JSON list")
        }
        for (path, hash) in manifest.files {
            guard required.contains(path) || path.wholeMatch(of: #/assets/[A-Za-z0-9_]+/[A-Za-z0-9_-]+\.png/#) != nil,
                  hash.wholeMatch(of: #/[a-f0-9]{64}/#) != nil else { throw CatalogError.invalid(path) }
        }

        let fm = FileManager.default
        let stage = folder.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        var total = 0
        for (path, hash) in manifest.files.sorted(by: { $0.key < $1.key }) {
            try Task.checkCancellation()
            let target = stage.appendingPathComponent(path)
            let asset = path.hasPrefix("assets/")
            if asset && baseline.files[path] == hash { continue } // Compiled into Assets.car.
            let existing = current.root?.appendingPathComponent(path)
            let shipped = asset ? nil : bundledJSON.appendingPathComponent(String(path.dropFirst(5)))
            let data: Data
            if let existing, current.manifest?.files[path] == hash,
               let bytes = try? Data(contentsOf: existing), Self.digest(bytes) == hash {
                data = bytes
            } else if let shipped, let bytes = try? Data(contentsOf: shipped), Self.digest(bytes) == hash {
                data = bytes
            } else {
                data = try await download(path, hash)
                guard Self.digest(data) == hash else { throw CatalogError.invalid("Hash mismatch: \(path)") }
            }
            total += data.count
            guard data.count <= 16_000_000, total <= 100_000_000 else { throw CatalogError.invalid("Oversized release") }
            if asset {
                guard data.starts(with: [137,80,78,71,13,10,26,10]),
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let w = props[kCGImagePropertyPixelWidth] as? Int, (1...4096).contains(w),
                      let h = props[kCGImagePropertyPixelHeight] as? Int, (1...4096).contains(h),
                      CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { throw CatalogError.invalid(path) }
            } else {
                let object = try JSONSerialization.jsonObject(with: data)
                guard let count = (object as? [Any])?.count ?? (object as? [String: Any])?.count, count > 0 else {
                    throw CatalogError.invalid(path)
                }
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        try validate(stage.appendingPathComponent("json"), manifest: manifest, previous: current.json ?? bundledJSON)
        try JSONEncoder().encode(manifest).write(to: stage.appendingPathComponent("game_manifest.json"))
        try Task.checkCancellation()
        let version = String(manifest.version)
        let destination = folder.appendingPathComponent(version)
        // A crash between rename and pointer publication can leave an unreferenced directory.
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: stage, to: destination)
        try Data(version.utf8).write(to: folder.appendingPathComponent("current"), options: .atomic)
        // Keep one previous generation for in-flight widget reads.
        for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if let old = Int(url.lastPathComponent), old < current.version { try? fm.removeItem(at: url) }
        }
        return GameFiles(root: destination, manifest: manifest)
    }

    private func validate(_ json: URL, manifest: GameManifest, previous: URL) throws {
        func data(_ name: String) throws -> Data { try Data(contentsOf: json.appendingPathComponent(name + ".json")) }
        func requireIcon(_ name: String) throws {
            if manifest.files["assets/\(name).png"] != nil { return }
            #if canImport(UIKit)
            guard UIImage(named: name) != nil else { throw CatalogError.invalid("Missing icon: \(name)") }
            #endif
        }
        let decoder = JSONDecoder()
        _ = try OreCostTable(data: data("ore_costs"))
        _ = try decoder.decode([ParsedBuilding].self, from: data("parsed_json_files/buildings"))
        _ = try decoder.decode([ParsedMiniLevel].self, from: data("parsed_json_files/mini_levels"))
        _ = try decoder.decode([HelperData].self, from: data("parsed_json_files/villager_apprentices"))
        let mapping = try decoder.decode([String: String].self, from: data("mapping"))
        _ = try decoder.decode([String: String].self, from: data("asset_map"))
        let heroes = try decoder.decode([HeroConfig].self, from: data("heroes_config"))
        let progress = try GameSections.decode(data("progress_sections"))
        let oldProgress = try GameSections.decode(Data(contentsOf: previous.appendingPathComponent("progress_sections.json")))
        let equipment = progress.equipment
        let names = Set(equipment.map { $0.name.lowercased() })
        guard names.count == equipment.count, oldProgress.equipment.allSatisfy({ names.contains($0.name.lowercased()) }) else {
            throw CatalogError.invalid("Duplicate or removed equipment")
        }
        for item in equipment {
            guard !item.name.isEmpty, heroes.contains(where: { $0.displayName == item.hero }) else {
                throw CatalogError.invalid(item.name)
            }
            try requireIcon(item.assetName)
        }

        guard let constants = try JSONSerialization.jsonObject(with: data("game_constants")) as? [String: Any],
              let maximum = constants["max_town_hall_level"] as? Int, (1...1000).contains(maximum),
              let walls = constants["wall_counts_by_th"] as? [String: [String: Int]],
              walls.values.allSatisfy({ (1...1000).contains($0["max_wall_level"] ?? 0) }),
              let caps = constants["highest_wall_level_unlock_caps"] as? [String: Int],
              caps.keys.allSatisfy({ Int($0).map(String.init) == $0 }),
              let halls = try JSONSerialization.jsonObject(with: data("parsed_json_files/townhall_levels")) as? [[String: Any]],
              halls.compactMap({ $0["townHallLevel"] as? Int }).max() == maximum,
              halls.allSatisfy({ $0["counts"] is [String: Int] })
        else { throw CatalogError.invalid("Town Hall data") }
        func craftedIDs(_ file: GameSections) -> Set<Int> {
            Set(file.sections.filter { $0.id == "crafted_defenses" }.flatMap(\.groups).flatMap(\.items).map(\.id))
        }
        guard Set(oldProgress.sections.map(\.id)).isSubset(of: Set(progress.sections.map(\.id))),
              craftedIDs(oldProgress).isSubset(of: craftedIDs(progress)) else {
            throw CatalogError.invalid("Missing Progress sections or defense history")
        }
        var sources: [String: [Int: [String: Any]]] = [:]
        for file in Set((progress.sections + progress.builderBase).map(\.levels)).union(["seasonal_defense_archetypes"]) {
            guard manifest.files["json/parsed_json_files/\(file).json"] != nil,
                  let records = try JSONSerialization.jsonObject(with: data("parsed_json_files/" + file)) as? [[String: Any]]
            else { throw CatalogError.invalid(file) }
            var ids: [Int: [String: Any]] = [:]
            for record in records {
                guard let id = record["id"] as? Int, ids[id] == nil else { throw CatalogError.invalid(file) }
                if file != "seasonal_defense_archetypes" {
                    guard let levels = record["levels"] as? [[String: Any]], !levels.isEmpty else {
                        throw CatalogError.invalid(file)
                    }
                    for level in levels {
                        guard let number = level["level"] as? Int, (1...10000).contains(number) else {
                            throw CatalogError.invalid(file)
                        }
                        if file == "guardians" { continue }
                        let cost = level["buildCost"] ?? level["BuildCost"] ?? level["UpgradeCost"]
                        let amount = cost as? Int ?? (cost as? String).flatMap { $0.isEmpty ? 0 : Int($0) }
                        guard let amount, (0...100_000_000_000).contains(amount),
                              let seconds = (level["buildTimeSeconds"] ?? level["upgradeTimeSeconds"]) as? Int,
                              (0...315_360_000).contains(seconds) else { throw CatalogError.invalid(file) }
                    }
                }
                ids[id] = record
            }
            sources[file] = ids
        }
        var seen = Set<Int>()
        let villageSections = progress.sections.map { ($0, true) } + progress.builderBase.map { ($0, false) }
        for (section, needsIcon) in villageSections {
            for group in section.groups {
                guard !group.items.isEmpty, !(group.category ?? group.id).isEmpty else {
                    throw CatalogError.invalid(group.id)
                }
                for item in group.items {
                    guard item.id > 0, seen.insert(item.id).inserted,
                          mapping[String(item.id)] == item.name, !item.name.isEmpty,
                          item.category?.isEmpty != true
                    else { throw CatalogError.invalid(item.name) }
                    if let icon = item.image ?? item.imagePattern?.replacingOccurrences(of: "{level}", with: "1") {
                        try requireIcon(group.assetFolder + "/" + icon)
                    } else if needsIcon {
                        throw CatalogError.invalid("Missing icon: \(item.name)")
                    }
                    if section.id == "crafted_defenses" {
                        guard let ids = item.moduleIds, !ids.isEmpty,
                              let modules = sources["seasonal_defense_archetypes"]?[item.id]?["modules"] as? [String],
                              ids.map({ sources[section.levels]?[$0]?["internalName"] as? String }) == modules.map(Optional.some)
                        else { throw CatalogError.invalid(item.name) }
                    } else if sources[section.levels]?[item.id] == nil { throw CatalogError.invalid(item.name) }
                }
            }
        }
    }
}
