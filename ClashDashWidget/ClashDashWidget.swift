//
//  ClashDashWidget.swift
//  ClashDashWidget
//
//  Created by Zachary Buschmann on 1/7/26.
//

import WidgetKit
import SwiftUI
import UIKit
import AppIntents
#if canImport(ControlCenter)
import ControlCenter
#endif

private enum WidgetImageCache {
    static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 80
        return cache
    }()
}

private func trimmedWidgetImage(named name: String) -> Image {
    let key = GameFiles.key(name) as NSString
    if let cached = WidgetImageCache.images.object(forKey: key) {
        return Image(uiImage: cached)
    }
    if let source = GameFiles.uiImage(named: name) {
        let trimmed = trimWidgetTransparentEdges(source)
        let cost = trimmed.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        WidgetImageCache.images.setObject(trimmed, forKey: key, cost: cost)
        return Image(uiImage: trimmed)
    }
    return Image(name)
}

private extension Image {
    @ViewBuilder
    func clashWidgetTintAwareRendering() -> some View {
        if #available(iOS 18.0, macOS 15.0, watchOS 11.0, visionOS 26.0, *) {
            self.widgetAccentedRenderingMode(.accentedDesaturated)
        } else {
            self
        }
    }
}

private func trimWidgetTransparentEdges(_ image: UIImage) -> UIImage {
    guard let cgImage = image.cgImage,
          let providerData = cgImage.dataProvider?.data,
          let pixels = CFDataGetBytePtr(providerData) else { return image }
    let bytesPerPixel = cgImage.bitsPerPixel / 8
    guard bytesPerPixel > 0 else { return image }
    let alphaOffset: Int
    switch cgImage.alphaInfo {
    case .premultipliedFirst, .first, .alphaOnly: alphaOffset = 0
    case .premultipliedLast, .last: alphaOffset = bytesPerPixel - 1
    default: return image
    }

    var minX = cgImage.width
    var maxX = -1
    var minY = cgImage.height
    var maxY = -1
    for y in 0..<cgImage.height {
        for x in 0..<cgImage.width {
            if pixels[y * cgImage.bytesPerRow + x * bytesPerPixel + alphaOffset] > 5 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
    }
    guard minX <= maxX, minY <= maxY,
          let cropped = cgImage.cropping(to: CGRect(x: minX, y: minY,
                                                   width: maxX - minX + 1, height: maxY - minY + 1)) else { return image }
    return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
}

// MARK: - Widget Configuration Intent
// MARK: - Profile Selection via AppEntity (supports dynamic display names)
struct ProfileEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Profile")
    static var defaultQuery = ProfileEntityQuery()

    var id: String   // UUID string, or "automatic"
    var displayName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(displayName)")
    }

    var isAutomatic: Bool { id == "automatic" }

    func profileID() -> UUID? {
        if isAutomatic { return nil }
        return UUID(uuidString: id)
    }

    /// Resolve a saved UserDefaults string to a profile UUID.
    /// Handles both new UUID format and legacy "profileN" format.
    static func resolveProfileID(from savedSelection: String) -> UUID? {
        if savedSelection == "automatic" { return nil }
        // New format: raw UUID string
        if let uuid = UUID(uuidString: savedSelection) { return uuid }
        // Legacy "profileN" format
        let legacyCases = ["profile1", "profile2", "profile3", "profile4", "profile5",
                           "profile6", "profile7", "profile8", "profile9", "profile10"]
        if let index = legacyCases.firstIndex(of: savedSelection),
           let state = PersistentStore.loadState(),
           index < state.profiles.count {
            return state.profiles[index].id
        }
        return nil
    }
}

struct ProfileEntityQuery: EntityQuery {
    func entities(for identifiers: [ProfileEntity.ID]) async throws -> [ProfileEntity] {
        let all = allEntities()
        return all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ProfileEntity] {
        return allEntities()
    }

    func defaultResult() async -> ProfileEntity? {
        return ProfileEntity(id: "automatic", displayName: "Last Opened Profile")
    }

    private func allEntities() -> [ProfileEntity] {
        var entities = [ProfileEntity(id: "automatic", displayName: "Last Opened Profile")]
        if let state = PersistentStore.loadState() {
            for profile in state.profiles {
                let name: String
                if !profile.displayName.isEmpty {
                    name = profile.displayName
                } else if !profile.tag.isEmpty {
                    name = "#\(profile.tag)"
                } else {
                    name = "Profile"
                }
                entities.append(ProfileEntity(id: profile.id.uuidString, displayName: name))
            }
        }
        return entities
    }
}

struct WidgetProfileIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Select Profile"
    static let description: IntentDescription = "Choose which profile this widget displays"
    
    @Parameter(title: "Profile", description: "Select a profile or leave empty for automatic")
    var selectedProfile: ProfileEntity?
    
    func perform() async throws -> some IntentResult {
        let appGroup = "group.Zachary-Buschmann.clash-widgets"
        if let defaults = UserDefaults(suiteName: appGroup) {
            if let profile = selectedProfile, !profile.isAutomatic {
                // Save the selected profile UUID
                defaults.set(profile.id, forKey: "widget_profile_selection")
            } else {
                // Clear profile selection (use automatic)
                defaults.removeObject(forKey: "widget_profile_selection")
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}

// MARK: - Closest Upgrade Widget Intent
enum UpgradeTypeSelection: String, AppEnum, CaseDisplayRepresentable {
    case builders = "builders"
    case lab = "lab"
    case pets = "pets"
    case builderBase = "builderBase"
    case starLab = "starLab"
    case homeOverall = "homeOverall"
    case builderBaseOverall = "builderBaseOverall"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Upgrade Type"
    static var caseDisplayRepresentations: [UpgradeTypeSelection: DisplayRepresentation] = [
        .builders: DisplayRepresentation(title: LocalizedStringResource("Builders")),
        .lab: DisplayRepresentation(title: LocalizedStringResource("Lab")),
        .pets: DisplayRepresentation(title: LocalizedStringResource("Pet House")),
        .builderBase: DisplayRepresentation(title: LocalizedStringResource("Builder Base Builders")),
        .starLab: DisplayRepresentation(title: LocalizedStringResource("Star Lab")),
        .homeOverall: DisplayRepresentation(title: LocalizedStringResource("Home Overall (Builder/Lab/Pets)")),
        .builderBaseOverall: DisplayRepresentation(title: LocalizedStringResource("Builder Base Overall (Builder/Star Lab)"))
    ]
}

struct ClosestUpgradeIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Closest Upgrade"
    static let description: IntentDescription = "Show the closest upgrade to finishing"

    @Parameter(title: "Type", description: "Select upgrade type")
    var upgradeType: UpgradeTypeSelection?

    @Parameter(title: "Profile", description: "Select a profile or leave empty for automatic")
    var selectedProfile: ProfileEntity?
}

// MARK: - Import Clipboard Intent (Lock Screen Action)
struct ImportClipboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Clipboard"
    static let description = IntentDescription("Import village data from clipboard")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        let appGroup = "group.Zachary-Buschmann.clash-widgets"
        if let defaults = UserDefaults(suiteName: appGroup) {
            defaults.set(true, forKey: "widget_import_requested")
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Widget Rendering Mode for Tinted/Clear Modes
// Use desaturated rendering mode to prevent images from becoming solid accent color blobs
struct SimpleEntry: TimelineEntry {
    let date: Date
    let upgrades: [BuildingUpgrade]
    let builderCount: Int
    let totalBuilderUpgradesCount: Int
    let goldPassBoost: Int
    let builderHallLevel: Int
    let debugText: String
    let profileName: String
    let townHallLevel: Int
    let activeBoosts: [ActiveBoost]  // Track active boosts for accurate timer calculations

    init(date: Date, upgrades: [BuildingUpgrade], builderCount: Int = 5, totalBuilderUpgradesCount: Int = 0, goldPassBoost: Int = 0, builderHallLevel: Int = 0, debugText: String, profileName: String = "", townHallLevel: Int = 0, activeBoosts: [ActiveBoost] = []) {
        self.date = date
        self.upgrades = upgrades
        self.builderCount = builderCount
        self.totalBuilderUpgradesCount = totalBuilderUpgradesCount
        self.goldPassBoost = goldPassBoost
        self.builderHallLevel = builderHallLevel
        self.debugText = debugText
        self.profileName = profileName
        self.townHallLevel = townHallLevel
        self.activeBoosts = activeBoosts
    }
}

struct Provider: AppIntentTimelineProvider {
    typealias Intent = WidgetProfileIntent
    typealias Entry = SimpleEntry
    
    let appGroup = "group.Zachary-Buschmann.clash-widgets"

    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), upgrades: [], builderCount: 5, totalBuilderUpgradesCount: 0, goldPassBoost: 0, debugText: "Placeholder")
    }

    func snapshot(for configuration: WidgetProfileIntent, in context: Context) async -> SimpleEntry {
        let (upgrades, builderCount, goldPassBoost, activeBoosts, totalBuilderUpgradesCount) = loadUpgrades(for: configuration)
        let text = loadDebugText(for: configuration)
        let (profileName, townHallLevel) = loadProfileInfo(for: configuration)
        return SimpleEntry(date: Date(), upgrades: upgrades, builderCount: builderCount, totalBuilderUpgradesCount: totalBuilderUpgradesCount, goldPassBoost: goldPassBoost, debugText: text, profileName: profileName, townHallLevel: townHallLevel, activeBoosts: activeBoosts)
    }

    func timeline(for configuration: WidgetProfileIntent, in context: Context) async -> Timeline<SimpleEntry> {
        GameFiles.select(GameFiles.readSelected())
        let (upgrades, builderCount, goldPassBoost, activeBoosts, totalBuilderUpgradesCount) = loadUpgrades(for: configuration)
        let text = loadDebugText(for: configuration)
        let (profileName, townHallLevel) = loadProfileInfo(for: configuration)
        let entry = SimpleEntry(date: Date(), upgrades: upgrades, builderCount: builderCount, totalBuilderUpgradesCount: totalBuilderUpgradesCount, goldPassBoost: goldPassBoost, debugText: text, profileName: profileName, townHallLevel: townHallLevel, activeBoosts: activeBoosts)

        // Dynamic refresh policy based on active boosts and urgency
        let nextUpdate: Date
        let now = Date()
        
        // Check if any boosts are active that affect these upgrades
        let hasActiveBoosts = activeBoosts.contains { $0.endTime > now }
        
        // Find the closest upgrade completion time (accounting for boosts)
        var minRemaining: TimeInterval = .infinity
        for upgrade in upgrades {
            let remaining = effectiveRemainingSeconds(for: upgrade, activeBoosts: activeBoosts, referenceDate: now)
            if remaining > 0 && remaining < minRemaining {
                minRemaining = remaining
            }
        }
        
        if hasActiveBoosts {
            // When boosts are active, refresh more frequently to keep timers accurate
            if minRemaining <= 60 {
                // Very close to completion: refresh every 30 seconds
                nextUpdate = now.addingTimeInterval(30)
            } else if minRemaining <= 300 {
                // Within 5 minutes: refresh every minute
                nextUpdate = Calendar.current.date(byAdding: .minute, value: 1, to: now)!
            } else {
                // Active boost but not urgent: refresh every 5 minutes
                nextUpdate = Calendar.current.date(byAdding: .minute, value: 5, to: now)!
            }
        } else {
            // No boosts active, check urgency based on raw time
            if minRemaining <= 300 {
                // Within 5 minutes of completion: refresh every minute
                nextUpdate = Calendar.current.date(byAdding: .minute, value: 1, to: now)!
            } else {
                // Standard refresh: every 15 minutes
                nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: now)!
            }
        }
        
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }
    
    private func loadUpgrades(for configuration: WidgetProfileIntent) -> ([BuildingUpgrade], Int, Int, [ActiveBoost], Int) {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            let baseCount = max(profileToUse?.builderCount ?? 5, 0)
            let activeUpgrades = profileToUse?.activeUpgrades ?? []
            let activeBoosts = profileToUse?.activeBoosts ?? []
            let goblinActive = activeUpgrades.contains { $0.category == .builderVillage && $0.usesGoblin }
            let count = baseCount + (goblinActive ? 1 : 0)
            let boost = max(profileToUse?.goldPassBoost ?? 0, 0)
            let totalBuilderUpgradesCount = activeUpgrades.filter { $0.category == .builderVillage }.count
            return (prioritized(upgrades: activeUpgrades, builderCount: count), count, boost, activeBoosts, totalBuilderUpgradesCount)
        }

        let appGroup = "group.Zachary-Buschmann.clash-widgets"
        let sharedDefaults = UserDefaults(suiteName: appGroup)
        guard let data = sharedDefaults?.data(forKey: "saved_upgrades"),
                    let decoded = try? JSONDecoder().decode([BuildingUpgrade].self, from: data) else {
                return ([], 5, 0, [], 0)
        }
        let goblinActive = decoded.contains { $0.category == .builderVillage && $0.usesGoblin }
        let count = 5 + (goblinActive ? 1 : 0)
        let totalBuilderUpgradesCount = decoded.filter { $0.category == .builderVillage }.count
        return (prioritized(upgrades: decoded, builderCount: count), count, 0, [], totalBuilderUpgradesCount)
    }
    
    private func loadDebugText(for configuration: WidgetProfileIntent) -> String {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            if let name = profileToUse?.displayName, !name.isEmpty {
                return name
            }
            if let tag = profileToUse?.tag, !tag.isEmpty {
                return "#\(tag)"
            }
            return "Clashboard"
        }
        let appGroup = "group.Zachary-Buschmann.clash-widgets"
        let sharedDefaults = UserDefaults(suiteName: appGroup)
        return sharedDefaults?.string(forKey: "widget_simple_text") ?? "No dash data"
    }

    private func loadProfileInfo(for configuration: WidgetProfileIntent) -> (profileName: String, townHallLevel: Int) {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            let profileName = profileToUse?.displayName ?? (profileToUse?.tag ?? "Profile")
            let townHall = profileToUse?.cachedProfile?.townHallLevel ?? 0
            return (profileName, townHall)
        }
        return ("Profile", 0)
    }

    private func prioritized(upgrades: [BuildingUpgrade], builderCount: Int) -> [BuildingUpgrade] {
        // Hard limit to 6 builders displayed in widget to prevent layout overflow
        let displayLimit = min(builderCount, 6)
        return Array(
            upgrades
                .filter { $0.category == .builderVillage }
                .sorted(by: { $0.endTime < $1.endTime })
                .prefix(max(displayLimit, 0))
        )
    }
}

// MARK: - Views
struct ClashDashWidgetEntryView : View {
    var entry: Provider.Entry
    
    private var columnCount: Int { entry.builderCount == 4 ? 2 : 3 }
    private var slotCount: Int { max(min(entry.builderCount, 6), 0) }
    private var rowCount: Int { max(1, (slotCount + columnCount - 1) / columnCount) }
    private var allBusy: Bool { entry.totalBuilderUpgradesCount >= entry.builderCount }

    private var statusText: String {
        let free = max(entry.builderCount - entry.totalBuilderUpgradesCount, 0)
        let status = allBusy ? "All Builders Busy" : "\(free) \(free == 1 ? "builder" : "builders") free"
        return entry.profileName.isEmpty ? status : status + " • " + entry.profileName
    }

    var body: some View {
        GeometryReader { geometry in
            // WidgetKit supplies the safe content margins. Divide the remaining
            // height explicitly so wrapped text cannot push rows past those margins.
            let columnWidth = max(0, (geometry.size.width - CGFloat(columnCount - 1) * 8) / CGFloat(columnCount))
            let iconSize = min(28, max(20, columnWidth * 0.28))
            VStack(spacing: 4) {
                VStack(spacing: 6) {
                    ForEach(0..<rowCount, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(0..<columnCount, id: \.self) { column in
                                let index = row * columnCount + column
                                if index < slotCount {
                                    builderCell(for: index, iconSize: iconSize)
                                        .frame(width: columnWidth)
                                        .frame(maxHeight: .infinity)
                                } else {
                                    Color.clear.frame(width: columnWidth)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)

                Text(statusText)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(allBusy ? .green : .orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .widgetURL(URL(string: "clashdash://refresh"))
    }

    @ViewBuilder
    private func builderCell(for index: Int, iconSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if index < entry.upgrades.count {
                let upgrade = entry.upgrades[index]

                HStack(spacing: 2) {
                    Text(UpgradePresentationCatalog.shared.displayName(for: upgrade))
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if upgrade.showsSuperchargeIcon {
                        Image("extras/supercharge")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 8, height: 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    trimmedWidgetImage(named: iconName(for: upgrade))
                        .interpolation(.none)
                        .resizable()
                        .clashWidgetTintAwareRendering()
                        .scaledToFit()
                        .frame(width: iconSize, height: iconSize)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(upgrade.levelDisplayText)
                            .font(.system(size: 8))
                            .foregroundColor(.secondary)
                        Text(formatBoostedTimeRemaining(for: upgrade, activeBoosts: entry.activeBoosts))
                            .font(.system(size: 9))
                            .monospacedDigit()
                            .foregroundColor(.orange)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                ProgressView(value: progressFraction(for: upgrade))
                    .progressViewStyle(LinearProgressViewStyle(tint: .green))
                    .frame(height: 4)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: iconSize * 0.75))
                        .foregroundColor(.green.opacity(0.7))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Builder \(index + 1)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                        Text("Available")
                            .font(.system(size: 8))
                            .foregroundColor(.green.opacity(0.7))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func progressFraction(for upgrade: BuildingUpgrade) -> Double {
        boostedProgressFraction(for: upgrade, activeBoosts: entry.activeBoosts, goldPassBoost: entry.goldPassBoost)
    }

    private func iconName(for upgrade: BuildingUpgrade) -> String {
        UpgradePresentationCatalog.shared.iconName(for: upgrade)
    }
}

struct ClashDashWidget: Widget {
    let kind: String = "ClashDashWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: Provider()) { entry in
            if #available(iOS 17.0, *) {
                ClashDashWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                ClashDashWidgetEntryView(entry: entry)
                    .padding()
                    .background()
            }
        }
        .configurationDisplayName("Clash Builders")
        .description("Track Building Upgrades with the widget.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Lock Screen Closest Upgrade Widget
struct ClosestUpgradeEntry: TimelineEntry {
    let date: Date
    let upgrade: BuildingUpgrade?
    let typeLabel: String
    let activeBoosts: [ActiveBoost]  // Track active boosts for accurate timer calculations
}

struct ClosestUpgradeProvider: AppIntentTimelineProvider {
    typealias Intent = ClosestUpgradeIntent
    typealias Entry = ClosestUpgradeEntry

    func placeholder(in context: Context) -> ClosestUpgradeEntry {
        ClosestUpgradeEntry(date: Date(), upgrade: nil, typeLabel: "Builders", activeBoosts: [])
    }

    func snapshot(for configuration: ClosestUpgradeIntent, in context: Context) async -> ClosestUpgradeEntry {
        let upgrade = loadClosestUpgrade(for: configuration)
        let activeBoosts = loadActiveBoosts(for: configuration)
        return ClosestUpgradeEntry(date: Date(), upgrade: upgrade, typeLabel: label(for: configuration.upgradeType ?? .builders), activeBoosts: activeBoosts)
    }

    func timeline(for configuration: ClosestUpgradeIntent, in context: Context) async -> Timeline<ClosestUpgradeEntry> {
        GameFiles.select(GameFiles.readSelected())
        let upgrade = loadClosestUpgrade(for: configuration)
        let activeBoosts = loadActiveBoosts(for: configuration)
        let entry = ClosestUpgradeEntry(date: Date(), upgrade: upgrade, typeLabel: label(for: configuration.upgradeType ?? .builders), activeBoosts: activeBoosts)
        
        // Adjust refresh rate based on boost activity
        let hasActiveBoosts = !activeBoosts.isEmpty
        let minutes = hasActiveBoosts ? 1 : 15  // Refresh every 1 min with boosts, 15 min otherwise
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: minutes, to: Date())!
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func loadClosestUpgrade(for configuration: ClosestUpgradeIntent) -> BuildingUpgrade? {
        guard let state = PersistentStore.loadState() else { return nil }

        let profileToUse: PlayerAccount?
        var selectedProfileID: UUID? = nil
        if let selectedProfile = configuration.selectedProfile,
           !selectedProfile.isAutomatic,
           let profileID = selectedProfile.profileID() {
            selectedProfileID = profileID
        } else {
            let appGroup = "group.Zachary-Buschmann.clash-widgets"
            if let defaults = UserDefaults(suiteName: appGroup),
               let savedSelection = defaults.string(forKey: "widget_profile_selection"),
               let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                selectedProfileID = profileID
            }
        }

        if let selectedID = selectedProfileID {
            profileToUse = state.profiles.first(where: { $0.id == selectedID })
        } else {
            profileToUse = state.currentProfile
        }

        let upgrades = profileToUse?.activeUpgrades ?? []
        let type = configuration.upgradeType ?? .builders
        let filtered = upgrades.filter { matchesType($0, type: type) }
        return filtered.sorted(by: { $0.endTime < $1.endTime }).first
    }
    
    private func loadActiveBoosts(for configuration: ClosestUpgradeIntent) -> [ActiveBoost] {
        guard let state = PersistentStore.loadState() else { return [] }

        let profileToUse: PlayerAccount?
        var selectedProfileID: UUID? = nil
        if let selectedProfile = configuration.selectedProfile,
           !selectedProfile.isAutomatic,
           let profileID = selectedProfile.profileID() {
            selectedProfileID = profileID
        } else {
            let appGroup = "group.Zachary-Buschmann.clash-widgets"
            if let defaults = UserDefaults(suiteName: appGroup),
               let savedSelection = defaults.string(forKey: "widget_profile_selection"),
               let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                selectedProfileID = profileID
            }
        }

        if let selectedID = selectedProfileID {
            profileToUse = state.profiles.first(where: { $0.id == selectedID })
        } else {
            profileToUse = state.currentProfile
        }

        return profileToUse?.activeBoosts ?? []
    }

    private func matchesType(_ upgrade: BuildingUpgrade, type: UpgradeTypeSelection) -> Bool {
        switch type {
        case .builders:
            return upgrade.category == .builderVillage
        case .lab:
            return upgrade.category == .lab
        case .pets:
            return upgrade.category == .pets
        case .builderBase:
            return upgrade.category == .builderBase
        case .starLab:
            return upgrade.category == .starLab
        case .homeOverall:
            return upgrade.category == .builderVillage || upgrade.category == .lab || upgrade.category == .pets
        case .builderBaseOverall:
            return upgrade.category == .builderBase || upgrade.category == .starLab
        }
    }

    private func label(for type: UpgradeTypeSelection) -> String {
        switch type {
        case .builders: return "Builders"
        case .lab: return "Lab"
        case .pets: return "Pet House"
        case .builderBase: return "Builder Base"
        case .starLab: return "Star Lab"
        case .homeOverall: return "Home Overall"
        case .builderBaseOverall: return "Builder Base Overall"
        }
    }
}

struct ClosestUpgradeWidgetEntryView: View {
    var entry: ClosestUpgradeEntry

    var body: some View {
        if let upgrade = entry.upgrade {
            HStack(spacing: 8) {
                trimmedWidgetImage(named: iconName(for: upgrade))
                    .resizable()
                    .clashWidgetTintAwareRendering()
                    .scaledToFit()
                    .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.typeLabel)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(UpgradePresentationCatalog.shared.displayName(for: upgrade))
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(formatBoostedTimeRemaining(for: upgrade, activeBoosts: entry.activeBoosts))
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                    ProgressView(value: progressFraction(for: upgrade))
                        .progressViewStyle(.linear)
                }
                Spacer()
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.typeLabel)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text("No active upgrades")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
    }

    private func iconName(for upgrade: BuildingUpgrade) -> String {
        UpgradePresentationCatalog.shared.iconName(for: upgrade)
    }

    private func progressFraction(for upgrade: BuildingUpgrade) -> Double {
        boostedProgressFraction(for: upgrade, activeBoosts: entry.activeBoosts, goldPassBoost: 0)
    }
}

struct ClosestUpgradeWidget: Widget {
    let kind: String = "ClosestUpgradeWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ClosestUpgradeIntent.self, provider: ClosestUpgradeProvider()) { entry in
            if #available(iOS 17.0, *) {
                ClosestUpgradeWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                ClosestUpgradeWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Closest Upgrade")
        .description("Shows the closest upgrade to finishing for a selected type and profile.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - Lock Screen Import Toggle Widget
// Import action is exposed as a Control (not a widget)

// MARK: - Clan War Lock Screen Widget
struct WarStatusEntry: TimelineEntry {
    let date: Date
    let war: WarDetails?
}

struct WarStatusProvider: AppIntentTimelineProvider {
    typealias Intent = WidgetProfileIntent
    
    func placeholder(in context: Context) -> WarStatusEntry {
        WarStatusEntry(date: Date(), war: nil)
    }

    func snapshot(for configuration: WidgetProfileIntent, in context: Context) -> WarStatusEntry {
        WarStatusEntry(date: Date(), war: loadWar(for: configuration))
    }

    func timeline(for configuration: WidgetProfileIntent, in context: Context) async -> Timeline<WarStatusEntry> {
        let entry = WarStatusEntry(date: Date(), war: loadWar(for: configuration))
        let next = Calendar.current.date(byAdding: .minute, value: 5, to: Date())!
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func loadWar(for configuration: WidgetProfileIntent) -> WarDetails? {
        let defaults = UserDefaults(suiteName: "group.Zachary-Buschmann.clash-widgets")
        
        // Get the profile ID to load war data for
        let profileID: UUID? = {
            if let selected = configuration.selectedProfile, !selected.isAutomatic {
                return selected.profileID()
            }
            return nil
        }()
        
        // If specific profile is selected, load its war data
        if let profileID = profileID,
           let state = PersistentStore.loadState(),
           let profile = state.profiles.first(where: { $0.id == profileID }),
           let warData = defaults?.data(forKey: "war_json_\(profile.tag)") {
            return try? JSONDecoder().decode(WarDetails.self, from: warData)
        }
        
        // Otherwise, fall back to current war data
        guard let data = defaults?.data(forKey: "current_war_json") else { return nil }
        return try? JSONDecoder().decode(WarDetails.self, from: data)
    }
}

struct WarStatusWidgetEntryView: View {
    var entry: WarStatusEntry

    var body: some View {
        if let war = entry.war,
           let clan = war.clan,
           let opponent = war.opponent {
            let phase = warPhase(for: war)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(clan.name)
                        .font(.caption)
                        .bold()
                    Spacer()
                    Text("\(clan.stars ?? 0)-\(opponent.stars ?? 0)")
                        .font(.caption)
                        .bold()
                }
                ProgressView(value: phase.progress)
                    .progressViewStyle(.linear)
                
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    if let timer = warTimerLabel(for: war, referenceDate: context.date) {
                        Text(timer)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    } else {
                        Text(phase.label)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        } else {
            Text("No war data")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private struct WarPhaseInfo {
        let label: String
        let progress: Double
    }

    private func warPhase(for war: WarDetails) -> WarPhaseInfo {
        let now = Date()
        let prepStart = parseWarDate(war.preparationStartTime)
        let start = parseWarDate(war.startTime)
        let end = parseWarDate(war.endTime)

        if let prepStart, let start, now < start {
            let total = max(start.timeIntervalSince(prepStart), 1)
            let progress = min(max(now.timeIntervalSince(prepStart) / total, 0), 1)
            return WarPhaseInfo(label: "Preparation", progress: progress)
        }
        if let start, let end, now >= start, now < end {
            let total = max(end.timeIntervalSince(start), 1)
            let progress = min(max(now.timeIntervalSince(start) / total, 0), 1)
            return WarPhaseInfo(label: "Battle", progress: progress)
        }
        if let end, now >= end {
            return WarPhaseInfo(label: "Ended", progress: 1)
        }
        return WarPhaseInfo(label: "Status", progress: 0)
    }

    private func warTimerLabel(for war: WarDetails, referenceDate: Date) -> String? {
        let now = referenceDate
        let start = parseWarDate(war.startTime)
        let end = parseWarDate(war.endTime)

        if let _ = parseWarDate(war.preparationStartTime), let start, now < start {
            let remaining = start.timeIntervalSince(now)
            return formatTimeRemaining(remaining, label: "Prep")
        }
        if let start, let end, now >= start, now < end {
            let remaining = end.timeIntervalSince(now)
            return formatTimeRemaining(remaining, label: "Battle")
        }
        if let end, now >= end {
            return "War Ended"
        }
        return nil
    }

    private func formatTimeRemaining(_ seconds: TimeInterval, label: String) -> String {
        let days = Int(seconds) / 86400
        let hours = (Int(seconds) % 86400) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        
        if days > 0 {
            return "\(label) - \(days)d \(hours)h"
        } else if hours > 0 {
            return "\(label) - \(hours)h \(minutes)m"
        } else {
            return "\(label) - \(minutes)m"
        }
    }

    private func parseWarDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss.SSS'Z'"
        return formatter.date(from: value)
    }
}

struct WarStatusWidget: Widget {
    let kind: String = "WarStatusWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: WarStatusProvider()) { entry in
            if #available(iOS 17.0, *) {
                WarStatusWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                WarStatusWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Clan War Status")
        .description("Shows the current clan war status and progress.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - Lock Screen War Widget (2x2 variant)
struct WarStatusSmallWidgetEntryView: View {
    var entry: WarStatusEntry

    var body: some View {
        if let war = entry.war,
           let clan = war.clan,
           let opponent = war.opponent {
            let phase = warPhase(for: war)
            VStack(alignment: .center, spacing: 3) {
                HStack(spacing: 2) {
                    Text(String(clan.name.prefix(1)))
                        .font(.caption2)
                        .bold()
                    Spacer()
                    Text("\(clan.stars ?? 0)-\(opponent.stars ?? 0)")
                        .font(.caption2)
                        .bold()
                    Spacer()
                    Text(String(opponent.name.prefix(1)))
                        .font(.caption2)
                        .bold()
                }
                ProgressView(value: phase.progress)
                    .progressViewStyle(.linear)
                    .frame(height: 4)
                
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    if let timer = warTimerLabel(for: war, referenceDate: context.date) {
                        Text(timer)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    } else {
                        Text(phase.label)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(6)
        } else {
            Text("No war")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private struct WarPhaseInfo {
        let label: String
        let progress: Double
    }

    private func warPhase(for war: WarDetails) -> WarPhaseInfo {
        let now = Date()
        let prepStart = parseWarDate(war.preparationStartTime)
        let start = parseWarDate(war.startTime)
        let end = parseWarDate(war.endTime)

        if let prepStart, let start, now < start {
            let total = max(start.timeIntervalSince(prepStart), 1)
            let progress = min(max(now.timeIntervalSince(prepStart) / total, 0), 1)
            return WarPhaseInfo(label: "Prep", progress: progress)
        }
        if let start, let end, now >= start, now < end {
            let total = max(end.timeIntervalSince(start), 1)
            let progress = min(max(now.timeIntervalSince(start) / total, 0), 1)
            return WarPhaseInfo(label: "Battle", progress: progress)
        }
        if let end, now >= end {
            return WarPhaseInfo(label: "Ended", progress: 1)
        }
        return WarPhaseInfo(label: "Status", progress: 0)
    }

    private func warTimerLabel(for war: WarDetails, referenceDate: Date) -> String? {
        let now = referenceDate
        let start = parseWarDate(war.startTime)
        let end = parseWarDate(war.endTime)

        if let _ = parseWarDate(war.preparationStartTime), let start, now < start {
            let remaining = start.timeIntervalSince(now)
            return formatTimeRemaining(remaining)
        }
        if let start, let end, now >= start, now < end {
            let remaining = end.timeIntervalSince(now)
            return formatTimeRemaining(remaining)
        }
        return nil
    }

    private func formatTimeRemaining(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    private func parseWarDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss.SSS'Z'"
        return formatter.date(from: value)
    }
}

struct WarStatusSmallWidget: Widget {
    let kind: String = "WarStatusSmallWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: WarStatusProvider()) { entry in
            if #available(iOS 17.0, *) {
                WarStatusSmallWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                WarStatusSmallWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Clan War (Compact)")
        .description("Shows clan war in a compact 2x2 lock screen format.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Control Center Import Control (iOS 18+)
#if canImport(ControlCenter)
@available(iOS 18.0, *)
struct ImportClipboardControlProvider: AppIntentControlValueProvider {
    typealias Intent = ImportClipboardIntent
    typealias Value = Bool

    func value(for configuration: ImportClipboardIntent) async throws -> Bool {
        false
    }
}

@available(iOS 18.0, *)
struct ImportClipboardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: "ImportClipboardControl",
            provider: ImportClipboardControlProvider()
        ) { _ in
            ControlWidgetButton(intent: ImportClipboardIntent()) {
                ZStack {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 22, weight: .semibold))
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 12))
                        .offset(x: 10, y: 10)
                }
            }
        }
        .displayName("Import Clipboard")
        .description("Paste & import your village data.")
    }
}
#endif

// MARK: - Boost-Aware Time Calculations

/// Calculate effective remaining time accounting for active boosts (potions, clock tower, helpers)
/// This ensures widget timers match the boosted times shown in the app
private func effectiveRemainingSeconds(for upgrade: BuildingUpgrade, activeBoosts: [ActiveBoost], referenceDate: Date) -> TimeInterval {
    upgrade.remainingSeconds(activeBoosts: activeBoosts, referenceDate: referenceDate)
}

private func effectiveCompletionDate(for upgrade: BuildingUpgrade, activeBoosts: [ActiveBoost], referenceDate: Date = Date()) -> Date {
    upgrade.projectedCompletionDate(activeBoosts: activeBoosts, referenceDate: referenceDate)
}

/// Format time remaining with boost calculations applied
private func formatBoostedTimeRemaining(for upgrade: BuildingUpgrade, activeBoosts: [ActiveBoost], referenceDate: Date = Date()) -> String {
    let remaining = effectiveRemainingSeconds(for: upgrade, activeBoosts: activeBoosts, referenceDate: referenceDate)
    if remaining <= 0 { return "Complete" }
    
    let days = Int(remaining) / 86400
    let hours = (Int(remaining) % 86400) / 3600
    let minutes = (Int(remaining) % 3600) / 60
    
    if days > 0 {
        return "\(days)d \(hours)h"
    } else if hours > 0 {
        return "\(hours)h \(minutes)m"
    } else if minutes > 0 {
        let seconds = (Int(remaining) % 60)
        return String(format: "%dm %02ds", minutes, seconds)
    } else {
        let seconds = max(Int(remaining.rounded()), 0)
        return "\(seconds)s"
    }
}

/// Calculate boost-aware progress fraction for progress bars
/// Uses the boosted remaining time to show accurate progress when potions/helpers are active
private func boostedProgressFraction(for upgrade: BuildingUpgrade, activeBoosts: [ActiveBoost], goldPassBoost: Int = 0, referenceDate: Date = Date()) -> Double {
    // Get the boost-adjusted remaining time
    let boostedRemaining = effectiveRemainingSeconds(for: upgrade, activeBoosts: activeBoosts, referenceDate: referenceDate)
    
    // Calculate the effective total duration (with gold pass applied)
    let effectiveTotal = upgrade.effectiveTotalDuration(goldPassBoost: goldPassBoost)
    
    // Calculate elapsed time based on boosted remaining
    let elapsed = max(effectiveTotal - boostedRemaining, 0)
    
    return min(max(elapsed / effectiveTotal, 0.0), 1.0)
}

private func goldPassProgressFraction(for upgrade: BuildingUpgrade, boost: Int, referenceDate: Date = Date()) -> Double {
    let total = goldPassBoostedTotalDuration(for: upgrade, boost: boost)
    let remaining = goldPassEffectiveRemaining(for: upgrade, referenceDate: referenceDate, totalDuration: total)
    let elapsed = max(total - remaining, 0)
    return min(max(elapsed / total, 0.0), 1.0)
}

private func goldPassBoostedTotalDuration(for upgrade: BuildingUpgrade, boost: Int) -> TimeInterval {
    upgrade.effectiveTotalDuration(goldPassBoost: boost)
}

private func goldPassEffectiveRemaining(for upgrade: BuildingUpgrade, referenceDate: Date, totalDuration: TimeInterval) -> TimeInterval {
    let actualRemaining = max(0, upgrade.endTime.timeIntervalSince(referenceDate))
    return min(actualRemaining, totalDuration)
}

#Preview(as: .systemMedium) {
    ClashDashWidget()
} timeline: {
    SimpleEntry(date: Date(), upgrades: [], builderCount: 5, debugText: "Preview")
}


// MARK: - Small Widgets

struct LabPetProvider: AppIntentTimelineProvider {
    typealias Intent = WidgetProfileIntent
    typealias Entry = SimpleEntry
    
    let appGroup = "group.Zachary-Buschmann.clash-widgets"

    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), upgrades: [], builderCount: 5, debugText: "LabPet")
    }

    func snapshot(for configuration: WidgetProfileIntent, in context: Context) async -> SimpleEntry {
        let (upgrades, activeBoosts) = loadUpgradesAndBoosts(for: configuration)
        let (profileName, _) = loadProfileInfo(for: configuration)
        return SimpleEntry(date: Date(), upgrades: upgrades, builderCount: 5, debugText: "LabPet", profileName: profileName, townHallLevel: 0, activeBoosts: activeBoosts)
    }

    func timeline(for configuration: WidgetProfileIntent, in context: Context) async -> Timeline<SimpleEntry> {
        GameFiles.select(GameFiles.readSelected())
        let (upgrades, activeBoosts) = loadUpgradesAndBoosts(for: configuration)
        let (profileName, _) = loadProfileInfo(for: configuration)
        let entry = SimpleEntry(date: Date(), upgrades: upgrades, builderCount: 5, debugText: "LabPet", profileName: profileName, townHallLevel: 0, activeBoosts: activeBoosts)
        
        // Adjust refresh rate based on boost activity
        let hasActiveBoosts = !activeBoosts.isEmpty
        let minutes = hasActiveBoosts ? 1 : 15  // Refresh every 1 min with boosts, 15 min otherwise
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: minutes, to: Date())!
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func loadUpgradesAndBoosts(for configuration: WidgetProfileIntent) -> ([BuildingUpgrade], [ActiveBoost]) {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            let upgrades = profileToUse?.activeUpgrades ?? []
            let activeBoosts = profileToUse?.activeBoosts ?? []
            return (filtered(upgrades: upgrades), activeBoosts)
        }

        let sharedDefaults = UserDefaults(suiteName: appGroup)
        guard let data = sharedDefaults?.data(forKey: "saved_upgrades"),
              let decoded = try? JSONDecoder().decode([BuildingUpgrade].self, from: data) else {
            return ([], [])
        }
        return (filtered(upgrades: decoded), [])
    }

    private func loadUpgrades(for configuration: WidgetProfileIntent) -> [BuildingUpgrade] {
        return loadUpgradesAndBoosts(for: configuration).0
    }

    private func filtered(upgrades: [BuildingUpgrade]) -> [BuildingUpgrade] {
        let filtered = upgrades.filter { $0.category == .lab || $0.category == .pets }
            .sorted(by: { $0.endTime < $1.endTime })
        return Array(filtered.prefix(2))
    }

    private func loadProfileInfo(for configuration: WidgetProfileIntent) -> (profileName: String, townHallLevel: Int) {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            let profileName = profileToUse?.displayName ?? (profileToUse?.tag ?? "Profile")
            let townHall = profileToUse?.cachedProfile?.townHallLevel ?? 0
            return (profileName, townHall)
        }
        return ("Profile", 0)
    }
}

// Helper cooldown small widget
struct HelperCooldownStatus: Identifiable {
    let id: Int
    let name: String
    let iconName: String
    let level: Int
    let cooldownSeconds: Int
    let expiresAt: Date?

    func remainingSeconds(referenceDate: Date = Date()) -> Int {
        if let expiresAt = expiresAt {
            return max(0, Int(expiresAt.timeIntervalSince(referenceDate)))
        }
        return max(0, cooldownSeconds)
    }

    func cooldownText(referenceDate: Date = Date()) -> String {
        let remaining = remainingSeconds(referenceDate: referenceDate)
        if remaining <= 0 { return "Helper ready to work" }
        let hours = remaining / 3600
        let minutes = (remaining % 3600) / 60
        let seconds = remaining % 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(seconds)s" }
        return "\(seconds)s"
    }
}

struct HelperCooldownWidgetEntry: TimelineEntry {
    let date: Date
    let helpers: [HelperCooldownStatus]
    let profileName: String
}

struct HelperCooldownProvider: AppIntentTimelineProvider {
    typealias Intent = WidgetProfileIntent
    typealias Entry = HelperCooldownWidgetEntry
    
    let appGroup = "group.Zachary-Buschmann.clash-widgets"

    func placeholder(in context: Context) -> HelperCooldownWidgetEntry {
        HelperCooldownWidgetEntry(date: Date(), helpers: placeholderHelpers(), profileName: "")
    }

    func snapshot(for configuration: WidgetProfileIntent, in context: Context) async -> HelperCooldownWidgetEntry {
        let profileName = loadProfileName(for: configuration)
        return HelperCooldownWidgetEntry(date: Date(), helpers: loadHelpers(for: configuration), profileName: profileName)
    }

    func timeline(for configuration: WidgetProfileIntent, in context: Context) async -> Timeline<HelperCooldownWidgetEntry> {
        let profileName = loadProfileName(for: configuration)
        let entry = HelperCooldownWidgetEntry(date: Date(), helpers: loadHelpers(for: configuration), profileName: profileName)

        // Schedule next update based on active helper cooldowns so the widget stays responsive.
        let remainingValues = entry.helpers.map { $0.remainingSeconds() }
        let minRemaining = remainingValues.min() ?? -1
        let nextUpdate: Date
        if minRemaining < 0 {
            // No active helpers: refresh every 15 minutes
            nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date())!
        } else if minRemaining <= 30 {
            // Near expiry (within 30 seconds): refresh every 30 seconds to respect widget budget
            nextUpdate = Date().addingTimeInterval(30)
        } else {
            // Active but not urgent: refresh every 5 minutes to respect widget refresh budget
            nextUpdate = Calendar.current.date(byAdding: .minute, value: 5, to: Date())!
        }

        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func loadHelpers(for configuration: WidgetProfileIntent) -> [HelperCooldownStatus] {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            if let rawJSON = profileToUse?.rawJSON, !rawJSON.isEmpty,
               let helpers = parseHelpers(rawJSON: rawJSON) {
                return helpers
            }
        }
        let sharedDefaults = UserDefaults(suiteName: appGroup)
        if let rawJSON = sharedDefaults?.string(forKey: "saved_raw_json"), !rawJSON.isEmpty,
           let helpers = parseHelpers(rawJSON: rawJSON) {
            return helpers
        }
        return []
    }

    private func parseHelpers(rawJSON: String) -> [HelperCooldownStatus]? {
        guard let data = rawJSON.data(using: .utf8),
              let export = try? JSONDecoder().decode(CoCExport.self, from: data) else {
            return nil
        }
        let helpers = export.helpers ?? []

        // Derive an export timestamp if available so helper expiry can be calculated
        let exportDate: Date
        if let ts = export.timestamp {
            exportDate = Date(timeIntervalSince1970: TimeInterval(ts))
        } else {
            exportDate = Date()
        }

        let mapped = helpers.compactMap { helper -> HelperCooldownStatus? in
            let rawSeconds = max(helper.helperCooldown ?? 0, 0)
            let expiresAt = exportDate.addingTimeInterval(TimeInterval(rawSeconds))
            let remaining = max(0, Int(expiresAt.timeIntervalSinceNow))

            switch helper.data {
            case 93000000:
                return HelperCooldownStatus(id: helper.data, name: "Builder's Apprentice", iconName: "profile/apprentice_builder", level: helper.lvl, cooldownSeconds: remaining, expiresAt: expiresAt)
            case 93000001:
                return HelperCooldownStatus(id: helper.data, name: "Lab Assistant", iconName: "profile/lab_assistant", level: helper.lvl, cooldownSeconds: remaining, expiresAt: expiresAt)
            case 93000002:
                return HelperCooldownStatus(id: helper.data, name: "Alchemist", iconName: "profile/alchemist", level: helper.lvl, cooldownSeconds: remaining, expiresAt: expiresAt)
            default:
                return nil
            }
        }
        return mapped.sorted { $0.id < $1.id }
    }

    private func placeholderHelpers() -> [HelperCooldownStatus] {
        [
            HelperCooldownStatus(id: 93000000, name: "Builder's Apprentice", iconName: "profile/apprentice_builder", level: 1, cooldownSeconds: 0, expiresAt: nil),
            HelperCooldownStatus(id: 93000001, name: "Lab Assistant", iconName: "profile/lab_assistant", level: 1, cooldownSeconds: 0, expiresAt: nil),
            HelperCooldownStatus(id: 93000002, name: "Alchemist", iconName: "profile/alchemist", level: 1, cooldownSeconds: 0, expiresAt: nil)
        ]
    }

    private func loadProfileName(for configuration: WidgetProfileIntent) -> String {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            return profileToUse?.displayName ?? (profileToUse?.tag ?? "Profile")
        }
        return ""
    }
}

struct HelperCooldownWidgetEntryView: View {
    var entry: HelperCooldownWidgetEntry

    var body: some View {
        let cooldownSeconds = entry.helpers.map { $0.cooldownSeconds }.max() ?? 0
        let totalSeconds = 23 * 60 * 60
        let remaining = max(min(cooldownSeconds, totalSeconds), 0)
        let progress = max(0, min(1, 1 - (Double(remaining) / Double(totalSeconds))))

        return VStack(spacing: 6) {
            HStack {
                Spacer()
                Image("buildings_home/helper_hut")
                    .resizable()
                    .clashWidgetTintAwareRendering()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                Spacer()
            }

            Text("Helper's Hut")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)

            if remaining > 0 && remaining <= 3600 {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    let remainingNow = entry.helpers.map { helper in
                        helper.remainingSeconds(referenceDate: context.date)
                    }.max() ?? 0
                    let clamped = max(min(remainingNow, totalSeconds), 0)
                    let progressNow = max(0, min(1, 1 - (Double(clamped) / Double(totalSeconds))))

                    VStack(spacing: 3) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.gray.opacity(0.2))
                                    .frame(height: 6)

                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.green)
                                    .frame(width: geo.size.width * CGFloat(progressNow), height: 6)
                            }
                        }
                        .frame(height: 6)

                        // Status on separate line
                        Text(entry.helpers.first?.cooldownText(referenceDate: context.date) ?? (clamped <= 0 ? "Ready to Work" : "0s"))
                            .font(.system(size: 10))
                            .foregroundColor(clamped > 0 ? .orange : .green)
                    }
                }
            } else {
                VStack(spacing: 3) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.gray.opacity(0.2))
                                .frame(height: 6)

                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.green)
                                .frame(width: geo.size.width * CGFloat(progress), height: 6)
                        }
                    }
                    .frame(height: 6)

                    // Status on separate line
                    Text(formatHelperCooldown(remaining))
                        .font(.system(size: 10))
                        .foregroundColor(remaining > 0 ? .orange : .green)
                }
            }

            if entry.helpers.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                    Text("No helper data")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }
            }
            
            // Profile name at bottom
            if !entry.profileName.isEmpty {
                Text(entry.profileName)
                    .font(.system(size: 8))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .widgetURL(URL(string: "clashdash://refresh"))
    }

    private func formatHelperCooldown(_ seconds: Int) -> String {
        if seconds <= 0 { return "Ready to Work" }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(secs)s" }
        return "\(secs)s"
    }
}

struct HelperCooldownWidget: Widget {
    let kind: String = "HelperCooldownWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: HelperCooldownProvider()) { entry in
            if #available(iOS 17.0, *) {
                HelperCooldownWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                HelperCooldownWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Helper Cooldowns")
        .description("Track helper cooldown timers,hoose profile or set to last opened profile.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Clan War Home Screen Widget (2x2)
struct ClanWarWidgetEntry: TimelineEntry {
    let date: Date
    let war: WarDetails?
    let isInCWL: Bool
    let profileName: String
}

struct ClanWarWidgetProvider: AppIntentTimelineProvider {
    typealias Intent = WidgetProfileIntent
    typealias Entry = ClanWarWidgetEntry
    
    func placeholder(in context: Context) -> ClanWarWidgetEntry {
        ClanWarWidgetEntry(date: Date(), war: nil, isInCWL: false, profileName: "")
    }

    func snapshot(for configuration: WidgetProfileIntent, in context: Context) -> ClanWarWidgetEntry {
        let (war, isInCWL) = loadWarData(for: configuration)
        let profileName = loadProfileName(for: configuration)
        return ClanWarWidgetEntry(date: Date(), war: war, isInCWL: isInCWL, profileName: profileName)
    }

    func timeline(for configuration: WidgetProfileIntent, in context: Context) async -> Timeline<ClanWarWidgetEntry> {
        let (war, isInCWL) = loadWarData(for: configuration)
        let profileName = loadProfileName(for: configuration)
        let entry = ClanWarWidgetEntry(date: Date(), war: war, isInCWL: isInCWL, profileName: profileName)
        let next = Calendar.current.date(byAdding: .minute, value: 5, to: Date())!
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func loadWarData(for configuration: WidgetProfileIntent) -> (war: WarDetails?, isInCWL: Bool) {
        let defaults = UserDefaults(suiteName: "group.Zachary-Buschmann.clash-widgets")
        guard let state = PersistentStore.loadState() else { return (nil, false) }
        
        // Determine which profile to use
        var profileToUse: PlayerAccount? = nil
        
        // First check if a profile is selected in the configuration
        if let selectedProfile = configuration.selectedProfile,
           !selectedProfile.isAutomatic,
           let profileID = selectedProfile.profileID() {
            profileToUse = state.profiles.first(where: { $0.id == profileID })
        } else {
            // If no profile selected, try to read from UserDefaults (saved preference)
            if let savedSelection = defaults?.string(forKey: "widget_profile_selection"),
               let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                profileToUse = state.profiles.first(where: { $0.id == profileID })
            }
        }
        
        // Fall back to current profile if needed
        if profileToUse == nil {
            profileToUse = state.currentProfile
        }
        
        var war: WarDetails? = nil
        var isInCWL = false
        
        // Load war data using the profile's tag as cache key
        if let profile = profileToUse, !profile.tag.isEmpty {
            // Try profile-specific war data first
            let cacheKey = "war_json_\(profile.tag)"
            if let data = defaults?.data(forKey: cacheKey) {
                war = try? JSONDecoder().decode(WarDetails.self, from: data)
            }
            
            // Check CWL status for this profile
            let cwlKey = "is_in_cwl_\(profile.tag)"
            isInCWL = defaults?.bool(forKey: cwlKey) ?? false
        } else {
            // Fallback to generic current war data
            if let data = defaults?.data(forKey: "current_war_json") {
                war = try? JSONDecoder().decode(WarDetails.self, from: data)
            }
            isInCWL = defaults?.bool(forKey: "is_in_cwl") ?? false
        }
        
        return (war, isInCWL)
    }

    private func loadProfileName(for configuration: WidgetProfileIntent) -> String {
        guard let state = PersistentStore.loadState() else { return "" }
        
        // Determine which profile to use
        var profileToUse: PlayerAccount? = nil
        
        // First check if a profile is selected in the configuration
        if let selectedProfile = configuration.selectedProfile,
           !selectedProfile.isAutomatic,
           let profileID = selectedProfile.profileID() {
            profileToUse = state.profiles.first(where: { $0.id == profileID })
        } else {
            // If no profile selected, try to read from UserDefaults (saved preference)
            let defaults = UserDefaults(suiteName: "group.Zachary-Buschmann.clash-widgets")
            if let savedSelection = defaults?.string(forKey: "widget_profile_selection"),
               let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                profileToUse = state.profiles.first(where: { $0.id == profileID })
            }
        }
        
        // Fall back to current profile if needed
        if profileToUse == nil {
            profileToUse = state.currentProfile
        }
        
        return profileToUse?.displayName ?? (profileToUse?.tag ?? "Profile")
    }
}

struct ClanWarWidgetEntryView: View {
    var entry: ClanWarWidgetEntry

    var body: some View {
        if entry.isInCWL {
            // Show CWL message
            VStack(alignment: .center, spacing: 8) {
                Text("Clan War League")
                    .font(.headline)
                    .bold()
                Spacer()
                Text("Currently in Clan War League")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else if let war = entry.war,
                  let clan = war.clan,
                  let opponent = war.opponent {
            // Show current war details
            VStack(alignment: .leading, spacing: 10) {
                // Teams comparison with badges
                HStack(alignment: .top, spacing: 8) {
                    // Our Clan
                    VStack(alignment: .center, spacing: 6) {
                        // Badge image or colored circle fallback
                        if !clan.badgeUrls.small.isEmpty {
                            AsyncImage(url: URL(string: clan.badgeUrls.small)) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 44, height: 44)
                                case .failure, .empty:
                                    Circle()
                                        .fill(Color.blue.opacity(0.3))
                                        .frame(width: 44, height: 44)
                                        .overlay(
                                            Text(String(clan.name.prefix(2)))
                                                .font(.caption)
                                                .bold()
                                        )
                                @unknown default:
                                    Circle()
                                        .fill(Color.blue.opacity(0.3))
                                        .frame(width: 44, height: 44)
                                }
                            }
                        } else {
                            Circle()
                                .fill(Color.blue.opacity(0.3))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Text(String(clan.name.prefix(2)))
                                        .font(.caption)
                                        .bold()
                                )
                        }
                        Text(clan.name)
                            .font(.caption)
                            .lineLimit(1)
                        Text("★ \(clan.stars ?? 0)")
                            .font(.caption2)
                            .bold()
                    }
                    
                    // VS
                    VStack(spacing: 4) {
                        Text("VS")
                            .font(.caption2)
                            .bold()
                        Text("\(war.teamSize)v\(war.teamSize)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    
                    // Opponent
                    VStack(alignment: .center, spacing: 6) {
                        // Badge image or colored circle fallback
                        if !opponent.badgeUrls.small.isEmpty {
                            AsyncImage(url: URL(string: opponent.badgeUrls.small)) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 44, height: 44)
                                case .failure, .empty:
                                    Circle()
                                        .fill(Color.red.opacity(0.3))
                                        .frame(width: 44, height: 44)
                                        .overlay(
                                            Text(String(opponent.name.prefix(2)))
                                                .font(.caption)
                                                .bold()
                                        )
                                @unknown default:
                                    Circle()
                                        .fill(Color.red.opacity(0.3))
                                        .frame(width: 44, height: 44)
                                }
                            }
                        } else {
                            Circle()
                                .fill(Color.red.opacity(0.3))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Text(String(opponent.name.prefix(2)))
                                        .font(.caption)
                                        .bold()
                                )
                        }
                        Text(opponent.name)
                            .font(.caption)
                            .lineLimit(1)
                        Text("★ \(opponent.stars ?? 0)")
                            .font(.caption2)
                            .bold()
                    }
                }
                
                // War phase progress bar
                let phase = warPhase(for: war)
                VStack(alignment: .leading, spacing: 4) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.gray.opacity(0.2))
                                .frame(height: 8)

                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.green)
                                .frame(width: geo.size.width * CGFloat(phase.progress), height: 8)
                        }
                    }
                    .frame(height: 8)
                    
                    // Timer and phase label
                    TimelineView(.periodic(from: Date(), by: 1)) { context in
                        HStack {
                            if let timer = warTimerLabel(for: war, referenceDate: context.date) {
                                Text(timer)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            } else {
                                Text(phase.label)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if let percentage = warDestructionPercentage(for: war) {
                                Text("\(percentage)% destroyed")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                
                // Profile name at bottom
                if !entry.profileName.isEmpty {
                    HStack {
                        Text(entry.profileName)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
            }
            .padding(12)
        } else {
            VStack(alignment: .center, spacing: 8) {
                Text("Clan War")
                    .font(.headline)
                    .bold()
                Spacer()
                Text("No active war")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if !entry.profileName.isEmpty {
                    Text(entry.profileName)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private func warDestructionPercentage(for war: WarDetails) -> Int? {
        guard let clan = war.clan, let opponent = war.opponent else { return nil }
        let clanDest = Int(clan.destructionPercentage ?? 0)
        let oppDest = Int(opponent.destructionPercentage ?? 0)
        return max(clanDest, oppDest)
    }

    private struct WarPhaseInfo {
        let label: String
        let progress: Double
    }

    private func warPhase(for war: WarDetails) -> WarPhaseInfo {
        let now = Date()
        let prepStart = parseWarDate(war.preparationStartTime)
        let start = parseWarDate(war.startTime)
        let end = parseWarDate(war.endTime)

        if let prepStart, let start, now < start {
            let total = max(start.timeIntervalSince(prepStart), 1)
            let progress = min(max(now.timeIntervalSince(prepStart) / total, 0), 1)
            return WarPhaseInfo(label: "Preparation", progress: progress)
        }
        if let start, let end, now >= start, now < end {
            let total = max(end.timeIntervalSince(start), 1)
            let progress = min(max(now.timeIntervalSince(start) / total, 0), 1)
            return WarPhaseInfo(label: "Battle", progress: progress)
        }
        if let end, now >= end {
            return WarPhaseInfo(label: "Ended", progress: 1)
        }
        return WarPhaseInfo(label: "Status", progress: 0)
    }

    private func warTimerLabel(for war: WarDetails, referenceDate: Date) -> String? {
        let now = referenceDate
        let start = parseWarDate(war.startTime)
        let end = parseWarDate(war.endTime)

        if let _ = parseWarDate(war.preparationStartTime), let start, now < start {
            let remaining = start.timeIntervalSince(now)
            return formatTimeRemaining(remaining)
        }
        if let start, let end, now >= start, now < end {
            let remaining = end.timeIntervalSince(now)
            return formatTimeRemaining(remaining)
        }
        return nil
    }

    private func formatTimeRemaining(_ seconds: TimeInterval) -> String {
        let days = Int(seconds) / 86400
        let hours = (Int(seconds) % 86400) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    private func parseWarDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss.SSS'Z'"
        return formatter.date(from: value)
    }
}

struct ClanWarWidget: Widget {
    let kind: String = "ClanWarWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: ClanWarWidgetProvider()) { entry in
            if #available(iOS 17.0, *) {
                ClanWarWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                ClanWarWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Clan War")
        .description("Shows current clan war status, opponent, and war timer.")
        .supportedFamilies([.systemMedium])
    }
}

struct LabPetWidgetEntryView: View {
    var entry: LabPetProvider.Entry
    let maxSlots = 2
    var tracksHomeBuilders = false

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<maxSlots, id: \.self) { index in
                cell(for: index)
            }

            HStack {
                Spacer()
                if (tracksHomeBuilders ? entry.totalBuilderUpgradesCount >= entry.builderCount : entry.upgrades.count >= maxSlots) {
                    Text("All Busy")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color.green)
                } else {
                    let free = tracksHomeBuilders
                        ? max(0, entry.builderCount - entry.totalBuilderUpgradesCount)
                        : maxSlots - entry.upgrades.count
                    Text("\(free) free")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color.orange)
                }
                Spacer()
            }
            .padding(.top, 2)
            
            // Profile name at bottom
            if !entry.profileName.isEmpty {
                Text(entry.profileName)
                    .font(.system(size: 8))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .widgetURL(URL(string: "clashdash://refresh"))
    }

    @ViewBuilder
    private func cell(for index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if index < entry.upgrades.count {
                let upgrade = entry.upgrades[index]
                HStack(spacing: 6) {
                    trimmedWidgetImage(named: iconName(for: upgrade))
                        .interpolation(.none)
                        .resizable()
                        .clashWidgetTintAwareRendering()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 3) {
                            Text(UpgradePresentationCatalog.shared.displayName(for: upgrade))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            if upgrade.showsSuperchargeIcon {
                                Image("extras/supercharge")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 8, height: 8)
                            }
                        }
                        Text(upgrade.levelDisplayText)
                            .font(.system(size: 8))
                            .foregroundColor(.secondary)
                    }
                }

                // Time remaining on separate line
                Text(formatBoostedTimeRemaining(for: upgrade, activeBoosts: entry.activeBoosts))
                    .font(.system(size: 10))
                    .foregroundColor(.orange)

                ProgressView(value: progressFraction(for: upgrade))
                    .progressViewStyle(LinearProgressViewStyle(tint: .green))
                    .frame(height: 3)
            } else {
                HStack {
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.gray.opacity(0.5))
                    Text("Available")
                        .font(.system(size: 11))
                        .foregroundColor(.green.opacity(0.7))
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func progressFraction(for upgrade: BuildingUpgrade) -> Double {
        boostedProgressFraction(for: upgrade, activeBoosts: entry.activeBoosts, goldPassBoost: entry.goldPassBoost)
    }

    private func iconName(for upgrade: BuildingUpgrade) -> String {
        UpgradePresentationCatalog.shared.iconName(for: upgrade)
    }
}

// Home Village builders use the same settings, timeline and two-row layout as the other widgets.
struct HomeBuilderWidget: Widget {
    let kind = "HomeBuilderWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: Provider()) { entry in
            LabPetWidgetEntryView(entry: entry, tracksHomeBuilders: true)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Home Builders")
        .description("Track your two closest Home Village builder upgrades, choose a profile or use the last opened profile.")
        .supportedFamilies([.systemSmall])
    }
}

struct LabPetWidget: Widget {
    let kind: String = "LabPetWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: LabPetProvider()) { entry in
            if #available(iOS 17.0, *) {
                LabPetWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                LabPetWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Lab & Pets")
        .description("Track your laboratory and pet house upgrades, choose profile or set to last opened profile.")
        .supportedFamilies([.systemSmall])
    }
}

#Preview(as: .systemSmall) {
    LabPetWidget()
} timeline: {
    SimpleEntry(date: Date(), upgrades: [], builderCount: 5, debugText: "Preview")
}

// Builder Base small widget (up to 3 slots)
struct BuilderBaseProvider: AppIntentTimelineProvider {
    typealias Intent = WidgetProfileIntent
    typealias Entry = SimpleEntry
    
    let appGroup = "group.Zachary-Buschmann.clash-widgets"

    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), upgrades: [], builderCount: 5, debugText: "BuilderBase")
    }

    func snapshot(for configuration: WidgetProfileIntent, in context: Context) async -> SimpleEntry {
        let (upgrades, builderHallLevel, activeBoosts) = loadUpgradesAndBoosts(for: configuration)
        let (profileName, _) = loadProfileInfo(for: configuration)
        return SimpleEntry(date: Date(), upgrades: upgrades, builderCount: 5, builderHallLevel: builderHallLevel, debugText: "BuilderBase", profileName: profileName, townHallLevel: 0, activeBoosts: activeBoosts)
    }

    func timeline(for configuration: WidgetProfileIntent, in context: Context) async -> Timeline<SimpleEntry> {
        GameFiles.select(GameFiles.readSelected())
        let (upgrades, builderHallLevel, activeBoosts) = loadUpgradesAndBoosts(for: configuration)
        let (profileName, _) = loadProfileInfo(for: configuration)
        let entry = SimpleEntry(date: Date(), upgrades: upgrades, builderCount: 5, builderHallLevel: builderHallLevel, debugText: "BuilderBase", profileName: profileName, townHallLevel: 0, activeBoosts: activeBoosts)
        
        // Adjust refresh rate based on boost activity
        let hasActiveBoosts = !activeBoosts.isEmpty
        let minutes = hasActiveBoosts ? 1 : 15  // Refresh every 1 min with boosts, 15 min otherwise
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: minutes, to: Date())!
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func loadUpgradesAndBoosts(for configuration: WidgetProfileIntent) -> ([BuildingUpgrade], Int, [ActiveBoost]) {
        let (decoded, builderHallLevel, activeBoosts) = loadUpgradesBuilderHallAndBoosts(for: configuration)
        let builderSlots = builderHallLevel >= 6 ? 2 : 1
        let labSlots = builderHallLevel >= 6 ? 1 : 0

        let builderUpgrades = decoded
            .filter { $0.category == .builderBase }
            .sorted(by: { $0.endTime < $1.endTime })
        let labUpgrades = decoded
            .filter { $0.category == .starLab }
            .sorted(by: { $0.endTime < $1.endTime })

        let selectedBuilders = Array(builderUpgrades.prefix(builderSlots))
        let selectedLab = Array(labUpgrades.prefix(labSlots))
        return (selectedBuilders + selectedLab, builderHallLevel, activeBoosts)
    }

    private func loadUpgrades(for configuration: WidgetProfileIntent) -> ([BuildingUpgrade], Int) {
        let (upgrades, builderHallLevel, _) = loadUpgradesAndBoosts(for: configuration)
        return (upgrades, builderHallLevel)
    }

    private func loadUpgradesBuilderHallAndBoosts(for configuration: WidgetProfileIntent) -> ([BuildingUpgrade], Int, [ActiveBoost]) {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            let builderHall = profileToUse?.cachedProfile?.builderHallLevel ?? 0
            let activeBoosts = profileToUse?.activeBoosts ?? []
            return (profileToUse?.activeUpgrades ?? [], builderHall, activeBoosts)
        }

        let sharedDefaults = UserDefaults(suiteName: appGroup)
        guard let data = sharedDefaults?.data(forKey: "saved_upgrades"),
              let decoded = try? JSONDecoder().decode([BuildingUpgrade].self, from: data) else {
            return ([], 0, [])
        }
        return (decoded, 0, [])
    }

    private func loadUpgradesAndBuilderHall(for configuration: WidgetProfileIntent) -> ([BuildingUpgrade], Int) {
        let (upgrades, builderHallLevel, _) = loadUpgradesBuilderHallAndBoosts(for: configuration)
        return (upgrades, builderHallLevel)
    }

    private func loadProfileInfo(for configuration: WidgetProfileIntent) -> (profileName: String, townHallLevel: Int) {
        if let state = PersistentStore.loadState() {
            // Determine which profile to use
            let profileToUse: PlayerAccount?
            
            // First check if a profile is selected in the configuration
            var selectedProfileID: UUID? = nil
            if let selectedProfile = configuration.selectedProfile,
               !selectedProfile.isAutomatic,
               let profileID = selectedProfile.profileID() {
                selectedProfileID = profileID
            } else {
                // If no profile selected, try to read from UserDefaults (saved preference)
                let appGroup = "group.Zachary-Buschmann.clash-widgets"
                if let defaults = UserDefaults(suiteName: appGroup),
                   let savedSelection = defaults.string(forKey: "widget_profile_selection"),
                   let profileID = ProfileEntity.resolveProfileID(from: savedSelection) {
                    selectedProfileID = profileID
                }
            }
            
            // Load the selected profile or use current
            if let selectedID = selectedProfileID {
                profileToUse = state.profiles.first(where: { $0.id == selectedID })
            } else {
                profileToUse = state.currentProfile
            }
            
            let profileName = profileToUse?.displayName ?? (profileToUse?.tag ?? "Profile")
            let townHall = profileToUse?.cachedProfile?.townHallLevel ?? 0
            return (profileName, townHall)
        }
        return ("Profile", 0)
    }
}

struct BuilderBaseWidgetEntryView: View {
    var entry: BuilderBaseProvider.Entry
    var maxSlots: Int { entry.builderHallLevel >= 6 ? 3 : 1 }

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<maxSlots, id: \.self) { index in
                cell(for: index)
            }

            HStack {
                Spacer()
                if entry.upgrades.count >= maxSlots {
                    Text("All Busy")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color.green)
                } else {
                    let free = maxSlots - entry.upgrades.count
                    Text("\(free) free")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color.orange)
                }
                Spacer()
            }
            .padding(.top, 2)
            
            // Profile name at bottom
            if !entry.profileName.isEmpty {
                Text(entry.profileName)
                    .font(.system(size: 8))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .widgetURL(URL(string: "clashdash://refresh"))
    }

    @ViewBuilder
    private func cell(for index: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if index < entry.upgrades.count {
                let upgrade = entry.upgrades[index]
                HStack(spacing: 6) {
                    trimmedWidgetImage(named: iconName(for: upgrade))
                        .interpolation(.none)
                        .resizable()
                        .clashWidgetTintAwareRendering()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 3) {
                            Text(UpgradePresentationCatalog.shared.displayName(for: upgrade))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            if upgrade.showsSuperchargeIcon {
                                Image("extras/supercharge")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 8, height: 8)
                            }
                        }
                        Text(upgrade.levelDisplayText)
                            .font(.system(size: 8))
                            .foregroundColor(.secondary)
                    }
                }

                // Time remaining on separate line
                Text(formatBoostedTimeRemaining(for: upgrade, activeBoosts: entry.activeBoosts))
                    .font(.system(size: 9))
                    .foregroundColor(.orange)
                    .bold()

                ProgressView(value: progressFraction(for: upgrade))
                    .progressViewStyle(LinearProgressViewStyle(tint: .green))
                    .frame(height: 2)
            } else {
                HStack {
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.gray.opacity(0.4))
                    Text("Available")
                        .font(.system(size: 10))
                        .foregroundColor(.green.opacity(0.6))
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func progressFraction(for upgrade: BuildingUpgrade) -> Double {
        boostedProgressFraction(for: upgrade, activeBoosts: entry.activeBoosts, goldPassBoost: entry.goldPassBoost)
    }

    private func iconName(for upgrade: BuildingUpgrade) -> String {
        UpgradePresentationCatalog.shared.iconName(for: upgrade)
    }
}

struct BuilderBaseWidget: Widget {
    let kind: String = "BuilderBaseWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WidgetProfileIntent.self, provider: BuilderBaseProvider()) { entry in
            if #available(iOS 17.0, *) {
                BuilderBaseWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                BuilderBaseWidgetEntryView(entry: entry)
            }
        }
        .configurationDisplayName("Builder Base")
        .description("Track your Builder Base builders and Star Laboratory upgrades, choose profile or set to last opened profile.")
        .supportedFamilies([.systemSmall])
    }
}

#Preview(as: .systemSmall) {
    BuilderBaseWidget()
} timeline: {
    SimpleEntry(date: Date(), upgrades: [], builderCount: 5, debugText: "Preview")
}


// MARK: - Multi-account widgets

enum MultiAccountUpgradeType: String, AppEnum {
    case builders, lab, pets

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Upgrade Type"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .builders: "Builders", .lab: "Laboratory", .pets: "Pet House"
    ]

    var category: UpgradeCategory {
        switch self {
        case .builders: return .builderVillage
        case .lab: return .lab
        case .pets: return .pets
        }
    }
}

struct MultiAccountProfileQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ProfileEntity] {
        allProfiles().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ProfileEntity] { allProfiles() }

    private func allProfiles() -> [ProfileEntity] {
        (PersistentStore.loadState()?.profiles ?? []).map {
            ProfileEntity(id: $0.id.uuidString, displayName: MultiAccountUpgrades.displayName(for: $0))
        }
    }
}

struct MultiAccountWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Multi-Account Upgrades"
    static let description: IntentDescription = "Show the six closest upgrades across your accounts. Starred priority accounts always have a slot."

    @Parameter(title: "Upgrade Types", default: [.builders])
    var upgradeTypes: [MultiAccountUpgradeType]

    @Parameter(title: "One Upgrade per Account", default: false)
    var onePerAccount: Bool

    @Parameter(title: "Accounts", description: "Leave empty to use all accounts. Priority accounts are always included.",
               size: .init(min: 0, max: 6), query: MultiAccountProfileQuery())
    var selectedProfiles: [ProfileEntity]?
}

struct MultiAccountWidgetEntry: TimelineEntry {
    let date: Date
    let items: [MultiAccountUpgrades.Item]
    let availability: MultiAccountUpgrades.BuilderAvailability?
    let hasProfiles: Bool
    let hasSelectedTypes: Bool
    let hasPriorityProfiles: Bool
}

struct MultiAccountWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MultiAccountWidgetEntry {
        let now = Date()
        let profiles = (1...6).map { index in
            PlayerAccount(displayName: "Account \(index)", activeUpgrades: [
                BuildingUpgrade(name: "Archer Tower", targetLevel: 20,
                                endTime: now.addingTimeInterval(Double(index) * 3600),
                                category: .builderVillage, startTime: now.addingTimeInterval(-3600), totalDuration: 86400)
            ])
        }
        return entry(profiles: profiles, configuration: MultiAccountWidgetIntent(), date: now)
    }

    func snapshot(for configuration: MultiAccountWidgetIntent, in context: Context) async -> MultiAccountWidgetEntry {
        let profiles = PersistentStore.loadState()?.profiles ?? []
        if context.isPreview && profiles.isEmpty { return placeholder(in: context) }
        return entry(profiles: profiles, configuration: configuration, date: Date())
    }

    func timeline(for configuration: MultiAccountWidgetIntent, in context: Context) async -> Timeline<MultiAccountWidgetEntry> {
        GameFiles.select(GameFiles.readSelected())
        let profiles = PersistentStore.loadState()?.profiles ?? []
        let now = Date()
        let horizon = now.addingTimeInterval(15 * 60)
        // Pre-render minute updates and exact completions so a finished upgrade
        // leaves the list and frees its builder without waiting for a reload.
        var dates = Set((0...15).map { now.addingTimeInterval(Double($0) * 60) })
        for profile in profiles {
            for upgrade in profile.activeUpgrades {
                let completion = upgrade.projectedCompletionDate(activeBoosts: profile.activeBoosts, referenceDate: now)
                if completion > now && completion < horizon { dates.insert(completion.addingTimeInterval(1)) }
            }
            for boost in profile.activeBoosts where boost.endTime > now && boost.endTime < horizon {
                dates.insert(boost.endTime)
            }
        }
        let entries = dates.sorted().map { entry(profiles: profiles, configuration: configuration, date: $0) }
        return Timeline(entries: entries, policy: .after(horizon))
    }

    private func entry(profiles: [PlayerAccount], configuration: MultiAccountWidgetIntent, date: Date) -> MultiAccountWidgetEntry {
        let selectedIDs = Set((configuration.selectedProfiles ?? []).compactMap { $0.profileID() })
        let categories = Set(configuration.upgradeTypes.map(\.category))
        return MultiAccountWidgetEntry(
            date: date,
            items: MultiAccountUpgrades.items(profiles: profiles, selectedProfileIDs: selectedIDs,
                                             categories: categories, onePerAccount: configuration.onePerAccount,
                                             referenceDate: date),
            availability: MultiAccountUpgrades.builderAvailability(profiles: profiles, referenceDate: date),
            hasProfiles: !profiles.isEmpty, hasSelectedTypes: !categories.isEmpty,
            hasPriorityProfiles: profiles.contains(where: \.isWidgetPriority))
    }
}

struct MultiAccountWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MultiAccountWidgetEntry

    private var isLarge: Bool { family == .systemLarge }
    private var columns: Int { isLarge ? 2 : 3 }
    private var rows: Int { isLarge ? 3 : 2 }

    private var statusText: String {
        if let availability = entry.availability {
            return "\(availability.freeBuilders) \(availability.freeBuilders == 1 ? "builder" : "builders") free • \(availability.profileName)"
        }
        if entry.hasPriorityProfiles { return "All priority builders busy" }
        return "\(entry.items.count) upcoming \(entry.items.count == 1 ? "upgrade" : "upgrades")"
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: isLarge ? 8 : 4) {
                if entry.items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "person.2.fill")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(!entry.hasProfiles ? "Add accounts in Clashboard" :
                             !entry.hasSelectedTypes ? "Select upgrade types in Edit Widget" : "No upcoming upgrades")
                            .font(.caption)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let width = max(0, (geometry.size.width - CGFloat(columns - 1) * 8) / CGFloat(columns))
                    VStack(spacing: isLarge ? 10 : 6) {
                        ForEach(0..<rows, id: \.self) { row in
                            HStack(spacing: 8) {
                                ForEach(0..<columns, id: \.self) { column in
                                    let index = row * columns + column
                                    if index < entry.items.count {
                                        accountCell(entry.items[index])
                                            .frame(width: width)
                                            .frame(maxHeight: .infinity)
                                    } else {
                                        Color.clear.frame(width: width)
                                    }
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                Text(statusText)
                    .font(.system(size: isLarge ? 11 : 10, weight: .bold))
                    .foregroundStyle(entry.availability == nil ? .green : .orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .widgetURL(URL(string: "clashdash://refresh"))
    }

    private func accountCell(_ item: MultiAccountUpgrades.Item) -> some View {
        VStack(alignment: .leading, spacing: isLarge ? 4 : 3) {
            if isLarge, let upgrade = item.upgrade {
                Text(UpgradePresentationCatalog.shared.displayName(for: upgrade))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 2) {
                if item.isPriority {
                    Image(systemName: "star.fill")
                        .font(.system(size: isLarge ? 8 : 7))
                        .foregroundStyle(.yellow)
                }
                Text(item.profileName)
                    .font(.system(size: 10, weight: isLarge ? .regular : .semibold))
                    .foregroundStyle(isLarge ? .secondary : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 4) {
                if let upgrade = item.upgrade {
                    trimmedWidgetImage(named: multiAccountIconName(for: upgrade))
                        .resizable()
                        .clashWidgetTintAwareRendering()
                        .scaledToFit()
                        .frame(width: isLarge ? 32 : 25, height: isLarge ? 32 : 25)
                    VStack(alignment: .leading, spacing: 2) {
                        if isLarge {
                            Text(upgrade.levelDisplayText)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Text(formatBoostedTimeRemaining(for: upgrade, activeBoosts: item.activeBoosts, referenceDate: entry.date))
                            .font(.system(size: isLarge ? 11 : 9))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                } else {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.green)
                    Text("No upgrades")
                        .font(.system(size: isLarge ? 11 : 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            if let upgrade = item.upgrade {
                ProgressView(value: boostedProgressFraction(for: upgrade, activeBoosts: item.activeBoosts,
                                                            goldPassBoost: item.goldPassBoost, referenceDate: entry.date))
                    .progressViewStyle(.linear)
                    .tint(.blue)
                    .frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func multiAccountIconName(for upgrade: BuildingUpgrade) -> String {
        UpgradePresentationCatalog.shared.iconName(for: upgrade)
    }
}

struct MultiAccountWidget: Widget {
    let kind = "MultiAccountWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MultiAccountWidgetIntent.self, provider: MultiAccountWidgetProvider()) { entry in
            MultiAccountWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Multi-Account Upgrades")
        .description("The six closest upgrades across your accounts, with priority-account builder alerts.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
