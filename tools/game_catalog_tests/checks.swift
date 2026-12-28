
@main struct Checks {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let temp = URL(fileURLWithPath: CommandLine.arguments[2])
        let source = root.appendingPathComponent("clash_widgets/json")
        let baseline = GameManifest.read(source.appendingPathComponent("game_manifest.json"))!
        let original = GameFiles(root: nil, manifest: baseline)
        let installer = GameCatalogSync(folder: temp.appendingPathComponent("live"), bundledJSON: source, baseline: baseline)
        let costs = try OreCostTable(data: Data(contentsOf: source.appendingPathComponent("ore_costs.json")))
        precondition(costs.maximum(.legendary) == 33 && costs.maximum(.epic2) == 27)
        precondition(costs.remaining(for: .legendary, after: 1) == OreTotals(shiny: 79760, glowy: 5100, starry: 705))
        precondition(costs.remaining(for: .epic2, after: 0) == OreTotals(shiny: 56060, glowy: 3550, starry: 430))
        precondition(costs.remaining(for: .epic, after: 0) == OreTotals(shiny: 56060, glowy: 3720, starry: 480))
        precondition(costs.remaining(for: .common, after: 0) == OreTotals(shiny: 27260, glowy: 1920, starry: 0))
        precondition(costs.remaining(for: .legendary, after: 32) == OreTotals(shiny: 4200, glowy: 790, starry: 140))
        precondition(costs.remaining(for: .legendary, after: 33) == OreTotals())
        for n in 1...27 { precondition(costs.cost(for: .legendary, level: n) == costs.cost(for: .epic2, level: n)) }
        let time = ISO8601DateFormatter().date(from: "2026-12-31T08:00:00Z")!
        precondition(!GameCatalogSync.due(now: time, force: false, success: time, attempt: nil, sameBuild: true))
        precondition(GameCatalogSync.due(now: time, force: false, success: time, attempt: nil, sameBuild: false))
        precondition(GameCatalogSync.due(now: time.addingTimeInterval(86400), force: false, success: time, attempt: time, sameBuild: true))
        precondition(!GameCatalogSync.due(now: time, force: false, success: nil, attempt: time, sameBuild: true))

        let icon = try Data(contentsOf: root.appendingPathComponent("remote/game/assets/equipment/blizzard_axe.png"))
        var changes = ["assets/equipment/test_item.png": icon]
        for name in baseline.files.keys where name.hasPrefix("json/") {
            let data = try Data(contentsOf: temp.appendingPathComponent("clash_widgets/" + name))
            if GameCatalogSync.digest(data) != baseline.files[name] { changes[name] = data }
        }
        for slug in ["rocket_artillery", "minion_hive", "goblin_thrower"] {
            changes["assets/crafted_defenses/" + slug + ".png"] = icon
        }
        let hashes = baseline.files.merging(changes.mapValues(GameCatalogSync.digest)) { _, new in new }
        let next = GameManifest(schemaVersion: 1, version: baseline.version + 1, files: hashes)
        var requested = Set<String>()
        let installed = try await installer.install(next, over: original) { path, _ in
            precondition(requested.insert(path).inserted)
            return changes[path]!
        }
        precondition(requested == Set(changes.keys))
        GameFiles.select(installed)
        let home = GameSections.current!
        precondition(home.homeIDs(in: "lab").contains(4000000) && !home.homeIDs(in: "lab").contains(4999999))
        precondition(home.homeIDs(in: "buildings", category: "army").contains(1000070))
        let visibleIDs = Set(ProgressCatalog.sections.flatMap(\.groups).flatMap(\.items).map(\.id))
        precondition(visibleIDs.contains(4000000) && !visibleIDs.contains(4999999))
        precondition(home.equipment.first?.rarity.displayRarity == .epic && home.equipment.first?.maxLevel == 27)
        precondition(home.builderBase.flatMap(\.groups).flatMap(\.items).contains { $0.name == "Builder Hall" })
        let battleMachine = BuildingUpgrade(dataId: 28000003, name: "Legacy name", targetLevel: 2,
            endTime: time, category: .builderBase)
        precondition(UpgradePresentationCatalog.shared.iconCandidates(for: battleMachine).first == "builder_base/battle_machine")
        precondition(GameSections.nextSeason(after: time.addingTimeInterval(-1)) == time)
        func defenses(at date: Date) -> [ProgressCatalog.Item] {
            ProgressCatalog.sections(at: date).first { $0.id == "crafted_defenses" }!.groups.flatMap(\.items)
        }
        precondition(defenses(at: time.addingTimeInterval(-1)).map(\.id) == [103000011,103000012,103000013])
        precondition(defenses(at: time).map(\.id) == [103000014,103000015,103000016])
        precondition(defenses(at: time)[0].moduleIds == [102000042,102000043,102000044])
        let running = BuildingUpgrade(dataId: 103000011, name: "old", targetLevel: 8,
            endTime: time.addingTimeInterval(180), category: .builderVillage, startTime: time.addingTimeInterval(-5),
            totalDuration: 185, isSeasonalDefense: true)
        precondition(UpgradePresentationCatalog.shared.displayName(for: running) == "Hot Candle")
        let empty = try JSONDecoder().decode(CoCExport.self, from: Data(##"{"tag":"#ABC","buildings":[]}"##.utf8))
        let updated = try JSONDecoder().decode(CoCExport.self, from: Data(##"{"tag":"#ABC","buildings":[{"data":1000097,"types":[{"data":103000011}]}]}"##.utf8))
        func carry(_ export: CoCExport, _ seconds: Double, _ tag: String = "ABC") -> [BuildingUpgrade] {
            GameSections.carryOver([running], boosts: [], for: tag, into: export, at: time.addingTimeInterval(seconds))
        }
        precondition(carry(empty, -1).isEmpty && carry(empty, 0).first?.id == running.id)
        precondition(carry(empty, 180).isEmpty && carry(updated, 0).isEmpty && carry(empty, 0, "OTHER").isEmpty)
        let restart = GameFiles.read(environment: "live", container: temp, bundled: baseline)
        precondition(restart.version == next.version)
        precondition(GameFiles.read(environment: "development", container: temp, bundled: baseline).version == baseline.version)
        precondition(GameFiles.read(environment: "live", container: temp, bundled: next).root == nil)
        for manifest in [baseline, next] {
            _ = try await installer.install(manifest, over: restart) { _, _ in fatalError("Redundant fetch") }
        }
        // An existing item can be repriced without re-fetching the icons or any unrelated table.
        let revised = try String(contentsOf: source.appendingPathComponent("ore_costs.json"), encoding: .utf8)
            .replacingOccurrences(of: "\"shiny\": 4200", with: "\"shiny\": 4201")
        var revisedHashes = hashes
        revisedHashes["json/ore_costs.json"] = GameCatalogSync.digest(Data(revised.utf8))
        let repriced = GameManifest(schemaVersion: 1, version: next.version + 1, files: revisedHashes)
        let refreshed = try await installer.install(repriced, over: restart) { path, _ in
            precondition(path == "json/ore_costs.json")
            return Data(revised.utf8)
        }
        GameFiles.select(refreshed)
        precondition(OreCostTable.shared.cost(for: .legendary, level: 33).shiny == 4201)
        let bad = Data("{}".utf8)
        let catalogBytes = changes["json/progress_sections.json"]!
        let inconsistent = Data(String(decoding: catalogBytes, as: UTF8.self)
            .replacingOccurrences(of: "Builder Hall", with: "Mismatched name").utf8)
        for (path, invalid) in [("json/ore_costs.json", bad), ("assets/../escape.png", bad),
                                ("json/progress_sections.json", inconsistent)] {
            var files = revisedHashes
            files[path] = GameCatalogSync.digest(invalid)
            let broken = GameManifest(schemaVersion: 1, version: refreshed.version + 1, files: files)
            do {
                _ = try await installer.install(broken, over: refreshed) { _, _ in invalid }
                fatalError("Invalid update published")
            } catch { }
            precondition(GameFiles.read(environment: "live", container: temp, bundled: baseline).version == refreshed.version)
        }
        print("PASS: curated categories, excluded raw IDs, ore curves, per-file updates, offline season rollover, retained timers, restart, build precedence, isolated feeds and rejected releases")
    }
}
