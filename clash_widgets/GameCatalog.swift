import Foundation

nonisolated struct OreTotals: Equatable {
    var shiny = 0
    var glowy = 0
    var starry = 0

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(shiny: lhs.shiny + rhs.shiny, glowy: lhs.glowy + rhs.glowy, starry: lhs.starry + rhs.starry)
    }
}

nonisolated struct OreCostTable {
    private struct Row: Decodable {
        let level, shiny, glowy, starry: Int
    }
    private var curves: [EquipmentRarity: [OreTotals]] = [:]
    private static let cache = GameCache<OreCostTable>()
    static var shared: Self {
        cache.value {
            guard let url = GameFiles.current.json?.appendingPathComponent("ore_costs.json"),
                  let table = try? Self(data: Data(contentsOf: url)) else { return Self() }
            return table
        }
    }

    private init() {}

    init(data: Data) throws {
        let raw = try JSONDecoder().decode([String: [Row]].self, from: data)
        for rarity in EquipmentRarity.allCases {
            guard let rows = raw[rarity.rawValue], (1...200).contains(rows.count) else {
                throw CatalogError.invalid("Missing ore curve: \(rarity.rawValue)")
            }
            curves[rarity] = try rows.enumerated().map { index, row in
                let values = [row.shiny, row.glowy, row.starry]
                guard row.level == index + 1, values.allSatisfy({ (0...1_000_000).contains($0) }),
                      index > 0 || values.allSatisfy({ $0 == 0 }), rarity != .common || row.starry == 0
                else { throw CatalogError.invalid("Invalid ore row: \(rarity.rawValue) level \(index + 1)") }
                return OreTotals(shiny: row.shiny, glowy: row.glowy, starry: row.starry)
            }
        }
    }

    func maximum(_ rarity: EquipmentRarity) -> Int { curves[rarity]?.count ?? 0 }

    func cost(for rarity: EquipmentRarity, level: Int) -> OreTotals {
        guard let curve = curves[rarity], level > 0, level <= curve.count else { return OreTotals() }
        return curve[level - 1]
    }

    func remaining(for rarity: EquipmentRarity, after level: Int) -> OreTotals {
        (curves[rarity] ?? []).dropFirst(max(0, level)).reduce(OreTotals(), +)
    }
}

nonisolated struct EquipmentMetadata: Decodable, Hashable {
    let name: String
    let hero: String
    let rarity: EquipmentRarity
    var assetName: String { "equipment/\(name.slugifiedAssetName)" }
    var maxLevel: Int { OreCostTable.shared.maximum(rarity) }
}

nonisolated enum CatalogError: Error {
    case invalid(String)
}

nonisolated struct GameSections: Decodable {
    let schemaVersion: Int
    let sections: [Definition]
    let builderBase: [Definition]
    let builderBaseExtras: [String: String]
    let equipment: [EquipmentMetadata]

    struct Definition: Decodable {
        let id, title, export, levels, domain: String
        let groups: [Group]
    }

    struct Group: Decodable {
        let id, title, assetFolder: String
        let items: [Item]
        let startsAt: Date?
        let category: String?
    }

    struct Item: Decodable {
        let id: Int
        let name: String
        let image: String?
        let imagePattern: String?
        let moduleIds: [Int]?
        let category: String?
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(Self.self, from: data)
        let seasons = file.sections.first { $0.id == "crafted_defenses" }?.groups ?? []
        guard file.schemaVersion == 4, seasons.filter({ $0.startsAt == nil }).count == 1,
              Set(seasons.map(\.startsAt)).count == seasons.count,
              Set(file.sections.map(\.id)).count == file.sections.count,
              Set(file.builderBase.map(\.id)).count == file.builderBase.count,
              Set(file.sections.map(\.domain)) == ["buildings", "lab", "pets", "walls"],
              Set(file.builderBase.map(\.domain)) == ["buildings", "star_lab", "walls"],
              file.builderBaseExtras.allSatisfy({ !$0.key.isEmpty && !$0.value.isEmpty && Int($0.key) == nil })
        else {
            throw CatalogError.invalid("Invalid upgrade catalog or season dates")
        }
        return file
    }

    func homeIDs(in domain: String, category: String? = nil) -> Set<Int> {
        var ids = Set<Int>()
        for section in sections where section.domain == domain {
            for group in section.groups {
                for item in group.items where category == nil || category == (item.category ?? group.category ?? group.id) {
                    ids.insert(item.id)
                }
            }
        }
        return ids
    }

    private static let cache = GameCache<GameSections?>()
    static var current: Self? {
        cache.value {
            guard let url = GameFiles.current.json?.appendingPathComponent("progress_sections.json") else { return nil }
            return try? decode(Data(contentsOf: url))
        }
    }

    static func activeSeason(_ starts: [Date?], at now: Date) -> Int? {
        starts.indices.filter { (starts[$0] ?? .distantPast) <= now }
            .max { (starts[$0] ?? .distantPast) < (starts[$1] ?? .distantPast) }
    }

    static var seasons: [Group] {
        current?.sections.first { $0.id == "crafted_defenses" }?.groups ?? []
    }

    static func nextSeason(after now: Date) -> Date? {
        seasons.compactMap(\.startsAt).filter { $0 > now }.min()
    }

    static func retiredDefenseIDs(at now: Date) -> Set<Int> {
        let groups = seasons
        guard let index = activeSeason(groups.map(\.startsAt), at: now),
              let start = groups[index].startsAt else { return [] }
        return Set(groups.filter { ($0.startsAt ?? .distantPast) < start }.flatMap(\.items).map(\.id))
    }
}

extension GameSections {
    // A new export is authoritative for every defense it still lists, including completed modules.
    @MainActor static func carryOver(_ existing: [BuildingUpgrade], boosts: [ActiveBoost],
                                    for tag: String, into export: CoCExport, at now: Date) -> [BuildingUpgrade] {
        guard let incoming = export.tag?.replacingOccurrences(of: "#", with: "").uppercased(),
              !incoming.isEmpty, incoming == tag.replacingOccurrences(of: "#", with: "").uppercased()
        else { return [] }
        let reported = Set((export.buildings ?? []).flatMap { $0.types ?? [] }.map(\.data))
        let absent = retiredDefenseIDs(at: now).subtracting(reported)
        return existing.filter {
            $0.isSeasonalDefense == true && absent.contains($0.dataId ?? -1)
                && $0.remainingSeconds(activeBoosts: boosts, referenceDate: now) > 0
        }
    }
}

extension String {
    nonisolated var slugifiedAssetName: String {
        let lowered = lowercased()
        let allowed = lowered.map { char -> Character in
            if char.isLetter || char.isNumber {
                return char
            }
            return "_"
        }
        let collapsed = String(allowed)
            .replacingOccurrences(of: "__+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return collapsed
    }
}

