#if DEBUG
import Foundation

/// Deliberately verbose fixtures shared by WidgetKit previews and render tests.
/// No network, preferences, or current-date dependencies.
enum WidgetPreviewFixtures {
    static let date = Date(timeIntervalSince1970: 1_796_135_760) // 1 Dec 2026, 14:36 UTC

    static func entry(regionID: Int = 3007, cached: Bool = false,
                      emergency: Bool = false, unavailable: Bool = false, levels: [DangerLevel]? = nil,
                      fallsAfter: TimeInterval? = nil,
                      parts: [(part: ForecastPart, level: DangerLevel)]? = nil, localPartID: Int? = nil) -> WarningEntry {
        let region = RegionOption.regions.first { $0.id == regionID }!
        let configuration = SelectRegion()
        configuration.region = RegionConfigOptionAppEntity(RegionOption.currentPositionOption)
        let warnings = (0..<5).map { index in
            let day = date.addingTimeInterval(Double(index - 2) * 86_400)
            let text = "Be cautious in areas with fresh windslabs at high elevations. The snowpack is generally stable at lower elevations after previous periods of mild weather. Avoid steep slopes where wind has deposited fresh snow, and reassess conditions throughout the day."
            var warning = AvalancheWarningSimple(
                RegId: index, RegionId: regionID, RegionName: region.name,
                RegionTypeName: "A", ValidFrom: day, ValidTo: day.addingTimeInterval(86_400),
                NextWarningTime: day, PublishTime: day,
                DangerLevel: emergency ? .level4 : parts?.map(\.level).max() ?? levels?[index] ?? .level1,
                MainText: (parts ?? []).map { "\($0.part.shortName): \($0.level.description). " }.joined() + text,
                LangKey: 2,
                EmergencyWarning: emergency ? "Large natural avalanches are expected. Avoid avalanche terrain and runout zones throughout the forecast period." : nil)
            warning.DangerDecreaseTime = fallsAfter.map(day.addingTimeInterval)
            warning.Parts = parts?.enumerated().map { offset, part in
                var own = warning
                own.RegId = (offset + 1) * 100 + index
                own.DangerLevel = part.level
                own.MainText = text
                own.Part = part.part
                return own
            }
            return warning.forecast(inPart: localPartID)
        }
        return WarningEntry(
            date: date.addingTimeInterval(emergency ? 0 : unavailable ? 120 : 60),
            currentWarning: warnings[2], warnings: warnings,
            configuration: configuration, hasError: unavailable,
            errorMessage: unavailable ? String(localized: "No warning available") : nil,
            downloadedAt: date, isCached: cached)
    }

    /// Different levels through the week, falling during the day.
    static var changing: WarningEntry {
        entry(regionID: 3017, levels: [.level2, .level4, .level3, .level5, .unknown], fallsAfter: 2 * 3600)
    }
    static var longText: WarningEntry { entry(regionID: 100002, cached: true, emergency: true) }
    static var iceland: WarningEntry { entry(regionID: 200001, cached: true) }
    /// A Swedish region split into parts, with the provider's longest names.
    static var split: WarningEntry { entry(regionID: 100007, cached: true, parts: splitParts) }
    /// The same for a person in the part with the lower level.
    static var localPart: WarningEntry {
        entry(regionID: 100007, cached: true, parts: splitParts, localPartID: 100023)
    }
    private static var splitParts: [(part: ForecastPart, level: DangerLevel)] {
        [
            (ForecastPart(id: 100022, name: "Nordvästra delområdet", places: nil, url: nil), .level2),
            (ForecastPart(id: 100023, name: "Sydöstra delområdet", places: nil, url: nil), .level1),
        ]
    }
    static var unavailable: WarningEntry { entry(regionID: 100002, unavailable: true) }
}
#endif
