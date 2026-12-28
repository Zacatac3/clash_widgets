import SwiftUI

struct EquipmentView: View {
    @EnvironmentObject private var dataService: DataService
    @State private var rarityFilter: EquipmentRarityFilter = .all
    @State private var selectedHeroFilter: String = EquipmentView.allHeroesLabel
    @State private var showLocked = true
    @State private var showHiddenEquipment = false
    @State private var showHideEquipmentSheet = false
    @AppStorage("adsPreference") private var adsPreference: AdsPreference = .fullScreen

    private static let allHeroesLabel = "All Heroes"

    var body: some View {
        NavigationStack {
            List {
                if equipmentLocked {
                    equipmentLockedState
                } else if equipmentEntries.isEmpty {
                    emptyState
                } else {
                    summarySection
                    filtersSection
                    if adsPreference == .banner {
                        Section {
                            BannerAdPlaceholder()
                        }
                    }
                    equipmentSection
                }
            }
            .trackTabBarScrollDirection()
            .listStyle(.insetGrouped)
            .navigationTitle("Equipment")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ProfileSwitcherMenu()
                }
            }
            .sheet(isPresented: $showHideEquipmentSheet) {
                EquipmentVisibilitySheet(
                    entries: visibilityMenuEntries,
                    hiddenNames: dataService.hiddenEquipmentNames,
                    onSetHidden: { name, hidden in
                        dataService.setEquipmentHidden(named: name, hidden: hidden)
                    },
                    onReset: {
                        dataService.resetHiddenEquipment()
                    }
                )
                .adaptivePanelPresentation()
            }
        }
    }

    private var summarySection: some View {
        let totals = totalOreCost
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(summaryTitle)
                    .font(.headline)
                OreTotalsView(totals: totals, showStarry: totals.starry > 0)
            }
            .padding(.vertical, 4)
        }
    }

    private var summaryTitle: String {
        let isAllHeroes = selectedHeroFilter == Self.allHeroesLabel
        if isAllHeroes && showLocked {
            switch rarityFilter {
            case .all:
                return "Total to max all equipment"
            case .legendary:
                return "Total to max all legendary equipment"
            case .epic:
                return "Total to max all epic equipment"
            case .common:
                return "Total to max all common equipment"
            }
        }
        return "Total to max all displayed equipment"
    }

    private var filtersSection: some View {
        Section("Filters") {
            Picker("Rarity", selection: $rarityFilter) {
                ForEach(EquipmentRarityFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            Picker("Hero", selection: $selectedHeroFilter) {
                ForEach(heroOptions, id: \.self) { hero in
                    Text(hero).tag(hero)
                }
            }

            Toggle("Show locked equipment", isOn: $showLocked)

            Toggle("Show hidden equipment", isOn: $showHiddenEquipment)

            Button {
                showHideEquipmentSheet = true
            } label: {
                HStack {
                    Text("Hide Equipment")
                    Spacer()
                    if hiddenEquipmentCount > 0 {
                        Text("\(hiddenEquipmentCount) hidden")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("All visible")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var equipmentSection: some View {
        let groups = groupedEntries
        return ForEach(groupedHeroes(in: groups), id: \.self) { hero in
            Section {
                ForEach(groups[hero] ?? []) { entry in
                    let totals = OreCostTable.shared.remaining(for: entry.rarity, after: entry.level)
                    EquipmentRow(entry: entry, totals: totals)
                        .opacity(entry.isHidden ? 0.6 : 1.0)
                }
            } header: {
                HeroSectionHeader(heroName: hero)
            }
        }
    }

    private var emptyState: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.largeTitle)
                    .foregroundColor(.secondary)
                Text("No equipment data yet")
                    .font(.headline)
                Text("Sync your profile to load hero equipment levels.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    private var equipmentLockedState: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.largeTitle)
                    .foregroundColor(.secondary)
                Text("Equipment unlocks at Town Hall 8")
                    .font(.headline)
                Text("Reach Town Hall 8 to start managing hero equipment and ore costs.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    private var heroOptions: [String] {
        let heroes = equipmentEntries.map { $0.hero }.filter { !$0.isEmpty }
        let unique = Set(heroes)
        // Order by heroes_config.json unlock order, then alphabetical for unknowns
        let configOrder = HeroConfigStore.shared.configs.map { $0.displayName }
        let ordered = configOrder.filter { unique.contains($0) }
        let remaining = unique.subtracting(Set(configOrder)).sorted()
        return [Self.allHeroesLabel] + ordered + remaining
    }

    private var filteredEntries: [EquipmentEntry] {
        equipmentEntries
            .filter { entry in
                switch rarityFilter {
                case .all:
                    return true
                case .common:
                    return entry.rarity == .common
                case .epic:
                    return entry.rarity.displayRarity == .epic
                case .legendary:
                    return entry.rarity == .legendary
                }
            }
            .filter { entry in
                guard selectedHeroFilter != Self.allHeroesLabel else { return true }
                return entry.hero == selectedHeroFilter
            }
            .filter { entry in
                showLocked || entry.isUnlocked
            }
            .filter { entry in
                showHiddenEquipment || !entry.isHidden
            }
            .sorted { lhs, rhs in
                if lhs.hero != rhs.hero {
                    return lhs.hero < rhs.hero
                }
                if lhs.rarity.sortRank != rhs.rarity.sortRank {
                    return lhs.rarity.sortRank < rhs.rarity.sortRank
                }
                return lhs.name < rhs.name
            }
    }

    private var groupedEntries: [String: [EquipmentEntry]] {
        // filteredEntries is already ordered within each hero; grouping preserves that order.
        Dictionary(grouping: filteredEntries, by: { $0.hero })
    }

    private func groupedHeroes(in groups: [String: [EquipmentEntry]]) -> [String] {
        let available = Set(groups.keys.filter { !$0.isEmpty })
        let configOrder = HeroConfigStore.shared.configs.map { $0.displayName }
        let ordered = configOrder.filter { available.contains($0) }
        let remaining = available.subtracting(Set(configOrder)).sorted()
        return ordered + remaining
    }

    private var totalOreCost: OreTotals {
        filteredEntries.reduce(OreTotals()) { partial, entry in
            let totals = OreCostTable.shared.remaining(for: entry.rarity, after: entry.level)
            return partial + totals
        }
    }

    private var hiddenEquipmentCount: Int {
        equipmentEntries.filter { $0.isHidden }.count
    }

    private var visibilityMenuEntries: [EquipmentEntry] {
        equipmentEntries.sorted { lhs, rhs in
            if lhs.hero != rhs.hero {
                return lhs.hero < rhs.hero
            }
            if lhs.rarity.sortRank != rhs.rarity.sortRank {
                return lhs.rarity.sortRank < rhs.rarity.sortRank
            }
            return lhs.name < rhs.name
        }
    }

    private var equipmentEntries: [EquipmentEntry] {
        let profile = dataService.currentProfile?.cachedProfile ?? dataService.cachedProfile
        guard let profile else { return [] }
        let hasEquipmentUnlocked = profile.townHallLevel >= 8
        let levelsByName = EquipmentDataStore.apiLevels(in: profile.heroEquipment ?? [])

        return EquipmentDataStore.shared.entries.compactMap { metadata in
            let heroUnlockLevel = heroUnlockTownHall(metadata.hero)
            guard profile.townHallLevel >= heroUnlockLevel else {
                return nil
            }
            let lookupKey = metadata.name.lowercased()
            let apiLevel = levelsByName[lookupKey]
            let level = hasEquipmentUnlocked ? (apiLevel ?? 0) : 0
            let maxLevel = metadata.maxLevel
            let isUnlocked = hasEquipmentUnlocked && apiLevel != nil
            let isHidden = dataService.isEquipmentHidden(named: metadata.name)

            return EquipmentEntry(
                name: metadata.name,
                level: level,
                maxLevel: maxLevel,
                hero: metadata.hero,
                rarity: metadata.rarity,
                isUnlocked: isUnlocked,
                isHidden: isHidden
            )
        }
    }

    private func heroUnlockTownHall(_ heroName: String) -> Int {
        // Prefer config-driven values so new heroes work without code changes
        if let configValue = HeroConfigStore.shared.equipmentUnlockTownHall(for: heroName) {
            return configValue
        }
        // Hardcoded fallback
        switch heroName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "barbarian king":
            return 8
        case "archer queen":
            return 8
        case "minion prince":
            return 9
        case "grand warden":
            return 11
        case "royal champion":
            return 13
        case "dragon duke":
            return 15
        default:
            return 8
        }
    }

    private var equipmentLocked: Bool {
        let profile = dataService.currentProfile?.cachedProfile ?? dataService.cachedProfile
        guard let profile else { return false }
        return profile.townHallLevel > 0 && profile.townHallLevel < 8
    }
}

private struct EquipmentEntry: Identifiable {
    var id: String { name }
    let name: String
    let level: Int
    let maxLevel: Int
    let hero: String
    let rarity: EquipmentRarity
    let isUnlocked: Bool
    let isHidden: Bool

    var assetName: String {
        "equipment/\(name.slugifiedAssetName)"
    }

    var remainingLevels: Int {
        max(0, maxLevel - level)
    }
}

private struct EquipmentRow: View {
    let entry: EquipmentEntry
    let totals: OreTotals

    private var showStarry: Bool {
        // Show starry column only if this entry actually has a non-zero starry cost
        totals.starry > 0
    }

    private var levelCosts: [(level: Int, cost: OreTotals)] {
        guard entry.level < entry.maxLevel else { return [] }
        return (entry.level + 1...entry.maxLevel).compactMap { level in
            let cost = OreCostTable.shared.cost(for: entry.rarity, level: level)
            return (level: level, cost: cost)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                GameFiles.image(entry.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .saturation(entry.isUnlocked ? 1 : 0)
                    .opacity(entry.isUnlocked ? 1 : 0.4)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(entry.rarity.tint.opacity(0.25)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.name)
                        .font(.headline)
                    Text("\(entry.hero) · \(entry.rarity.label)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Lv \(entry.level)/\(entry.maxLevel)")
                        .font(.subheadline)
                    Text(entry.isHidden ? "Hidden" : (entry.isUnlocked ? "Unlocked" : "Locked"))
                        .font(.caption2)
                        .foregroundColor(entry.isHidden ? .orange : (entry.isUnlocked ? .green : .red))
                }
            }

            if entry.remainingLevels == 0 {
                Text("Max level")
                    .font(.caption)
                    .foregroundColor(.green)
            } else {
                Text("Remaining levels: \(entry.remainingLevels)")
                    .font(.caption)
                    .foregroundColor(.secondary)

                VStack(spacing: 6) {
                    ForEach(levelCosts, id: \.level) { item in
                        HStack {
                            Text("Lvl \(item.level):")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            OreTotalsView(totals: item.cost, showStarry: showStarry, compact: true)
                        }
                    }
                }

                Divider()

                HStack {
                    Text("Total")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    OreTotalsView(totals: totals, showStarry: showStarry, compact: true)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct HeroSectionHeader: View {
    let heroName: String

    var body: some View {
        HStack(spacing: 10) {
            GameFiles.image(heroAssetName)
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemBackground)))
            Text(heroName)
                .font(.headline)
        }
        .padding(.vertical, 4)
    }

    private var heroAssetName: String {
        // Prefer config-driven asset names so heroes_config.json is the single source of truth
        if let config = HeroConfigStore.shared.configs.first(where: {
            $0.displayName.lowercased() == heroName.lowercased()
        }), let assetName = config.assetName {
            return assetName
        }
        // Hardcoded fallback
        switch heroName {
        case "Barbarian King":
            return "heroes/Barbarian_King"
        case "Archer Queen":
            return "heroes/Archer_Queen"
        case "Grand Warden":
            return "heroes/Grand_Warden"
        case "Royal Champion":
            return "heroes/Royal_Champion"
        case "Minion Prince":
            return "heroes/minion_prince"
        default:
            return "heroes/Barbarian_King"
        }
    }
}

private struct OreTotalsView: View {
    let totals: OreTotals
    var showStarry: Bool = true
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 10 : 16) {
            OreBadge(imageName: "equipment/shiny_ore", value: totals.shiny, compact: compact)
            OreBadge(imageName: "equipment/glowy_ore", value: totals.glowy, compact: compact)
            if showStarry {
                OreBadge(imageName: "equipment/starry_ore", value: totals.starry, compact: compact)
            }
        }
    }
}

private struct OreBadge: View {
    let imageName: String
    let value: Int
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Image(imageName)
                .resizable()
                .scaledToFit()
                .frame(width: compact ? 16 : 18, height: compact ? 16 : 18)
            Text(NumberFormatter.ore.string(from: NSNumber(value: value)) ?? "0")
                .font(compact ? .caption : .subheadline)
                .foregroundColor(.primary)
        }
        .padding(.vertical, compact ? 2 : 4)
        .padding(.horizontal, compact ? 6 : 8)
        .background(RoundedRectangle(cornerRadius: compact ? 8 : 10).fill(Color(.tertiarySystemBackground)))
    }
}

struct HeroConfigStore {
    let configs: [HeroConfig]

    private static let cache = GameCache<HeroConfigStore>()
    static var shared: Self { cache.value { load() } }

    static func load() -> HeroConfigStore {
        // Try all candidate json folder locations
        for folder in DataService.candidateFolderURLs(named: "json") {
            let url = folder.appendingPathComponent("heroes_config.json")
            if let data = try? Data(contentsOf: url),
               let configs = try? JSONDecoder().decode([HeroConfig].self, from: data) {
                return HeroConfigStore(configs: configs)
            }
        }
        // Legacy direct bundle lookups
        if let url = Bundle.main.url(forResource: "heroes_config", withExtension: "json", subdirectory: "json")
            ?? Bundle.main.url(forResource: "heroes_config", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let configs = try? JSONDecoder().decode([HeroConfig].self, from: data) {
            return HeroConfigStore(configs: configs)
        }
        return HeroConfigStore(configs: [])
    }

    /// Returns the minimum TH level at which this hero's equipment should be shown.
    /// Uses max(unlockTownHall, 8) since the equipment system starts at TH8.
    func equipmentUnlockTownHall(for heroName: String) -> Int? {
        guard let config = configs.first(where: {
            $0.displayName.lowercased() == heroName.lowercased()
        }) else { return nil }
        return max(config.unlockTownHall, 8)
    }
}

struct EquipmentDataStore {
    let entries: [EquipmentMetadata]

    private static let cache = GameCache<EquipmentDataStore>()
    static var shared: Self { cache.value { load() } }

    // The API lists owned equipment only; keep missing catalog entries at level zero.
    static func apiLevels(in equipment: [HeroEquipment]) -> [String: Int] {
        Dictionary(equipment.map { ($0.name.lowercased(), $0.level) }, uniquingKeysWith: max)
    }

    static func load() -> EquipmentDataStore {
        EquipmentDataStore(entries: GameSections.current?.equipment ?? [])
    }
}

private extension NumberFormatter {
    static let ore: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()
}

extension Int {
    func formattedCompact() -> String {
        if self >= 1_000_000 {
            return String(format: "%.1fM", Double(self) / 1_000_000)
        } else if self >= 1_000 {
            return String(format: "%.0fK", Double(self) / 1_000)
        } else {
            return "\(self)"
        }
    }
}

private struct EquipmentVisibilitySheet: View {
    let entries: [EquipmentEntry]
    let hiddenNames: Set<String>
    let onSetHidden: (String, Bool) -> Void
    let onReset: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var hiddenCount: Int {
        entries.filter { isHidden($0) }.count
    }

    private var groupedEntriesByHero: [(hero: String, entries: [EquipmentEntry])] {
        let grouped = Dictionary(grouping: entries, by: { $0.hero })
        return grouped
            .map { hero, items in
                let sortedItems = items.sorted { lhs, rhs in
                    if lhs.rarity.sortRank != rhs.rarity.sortRank {
                        return lhs.rarity.sortRank < rhs.rarity.sortRank
                    }
                    return lhs.name < rhs.name
                }
                return (hero: hero, entries: sortedItems)
            }
            .sorted { $0.hero < $1.hero }
    }

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Section {
                        Text("No equipment available for this profile yet.")
                            .foregroundColor(.secondary)
                    }
                } else {
                    ForEach(groupedEntriesByHero, id: \.hero) { group in
                        Section(group.hero) {
                            ForEach(group.entries) { entry in
                                let hidden = isHidden(entry)
                                visibilityRow(for: entry, hidden: hidden)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Hide Equipment")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") {
                        onReset()
                    }
                    .tint(.red)
                    .disabled(hiddenCount == 0)
                }
            }
        }
    }

    @ViewBuilder
    private func visibilityRow(for entry: EquipmentEntry, hidden: Bool) -> some View {
        Button {
            onSetHidden(entry.name, !hidden)
        } label: {
            HStack(spacing: 10) {
                GameFiles.image(entry.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .foregroundColor(.primary)
                }

                Spacer()

                Image(systemName: hidden ? "eye.slash.fill" : "eye.fill")
                    .foregroundColor(hidden ? .orange : .green)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func isHidden(_ entry: EquipmentEntry) -> Bool {
        hiddenNames.contains(entry.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}

extension EquipmentRarity {
    var tint: Color {
        switch self {
        case .common: return Color(red: 0.47, green: 0.77, blue: 0.96)
        case .epic, .epic2: return Color(red: 0.96, green: 0.53, blue: 0.75)
        case .legendary: return Color(red: 1, green: 0.80, blue: 0.12)
        }
    }
}
