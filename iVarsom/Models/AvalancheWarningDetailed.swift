import Foundation
import SwiftUI

/// A time during the day when the danger rises or falls. The provider gives the
/// time but not the levels before and after it, so the app doesn't guess them.
struct DangerChange: Hashable, Sendable {
    let isIncrease: Bool
    let time: Date
    let regionID: Int

    var symbolName: String { isIncrease ? "arrow.up.right" : "arrow.down.right" }

    /// The time is the region's own, even when the reader is abroad.
    var localizedDescription: String {
        let time = ForecastSelection.dateText(time, regionID: regionID, style: .init(date: .omitted, time: .shortened))
        return isIncrease
            ? String(localized: "Danger increasing from \(time)") : String(localized: "Danger decreasing from \(time)")
    }

    /// For the page's header, where the danger level is right beside it.
    var shortDescription: String {
        let time = ForecastSelection.dateText(time, regionID: regionID, style: .init(date: .omitted, time: .shortened))
        return isIncrease ? String(localized: "Rising from \(time)") : String(localized: "Falling from \(time)")
    }
}

struct AvalancheWarningDetailed: Sendable, Codable, AvalancheWarningProtocol {
    var PreviousWarningRegId: Int?
    var DangerLevelName: String?
    var UtmZone: Int
    var UtmEast: Int
    var UtmNorth: Int
    var Author: String?
    var AvalancheDanger: String?
    var EmergencyWarning: String?
    var SnowSurface: String?
    var CurrentWeaklayers: String?
    var LatestAvalancheActivity: String?
    var LatestObservations: String?
    var ExposedHeightFill: Int
    var ExposedHeight1: Int
    var AvalancheProblems: [AvalancheProblem]?
    var AvalancheAdvices: [AvalancheAdvice]?
    var MountainWeather: MountainWeather?
    var RegId: Int
    var RegionId: Int
    var RegionName: String
    var RegionTypeId: Int
    var RegionTypeName: String
    var DangerLevel: DangerLevel
    var ValidFrom: Date
    var ValidTo: Date
    var NextWarningTime: Date
    var PublishTime: Date
    var DangerIncreaseTime: Date?
    var DangerDecreaseTime: Date?
    var MainText: String
    var LangKey: Int
    var BulletinValidFrom: Date?
    var DownloadedAt: Date?
    /// Set on the bulletin for one part of a split region.
    var Part: ForecastPart?
    /// The parts' own bulletins on a day the provider has split the region. The
    /// region's `DangerLevel` is then the highest of them, and texts and problems
    /// belong to the parts.
    var Parts: [AvalancheWarningDetailed]?

    /// The bulletins to show for the day: one for each part of a split region,
    /// otherwise the region's own.
    var forecasts: [AvalancheWarningDetailed] { Parts ?? [self] }

    /// The same, starting with the part a person is in or chose on the map.
    func forecasts(startingWith partID: Int?) -> [AvalancheWarningDetailed] {
        guard let first = forecasts.first(where: { $0.Part != nil && $0.Part?.id == partID }) else { return forecasts }
        return [first] + forecasts.filter { $0.Part?.id != partID }
    }

    /// What the provider advises for travel in avalanche terrain. Norway only.
    var travelAdvice: [AvalancheAdvice] {
        (AvalancheAdvices ?? []).filter { !$0.text.isEmpty }
    }

    /// The language of the forecaster's detailed texts: the assessment, snowpack,
    /// observations and weather comment. In Norway they are Norwegian also when the
    /// summary and problems were requested in English.
    var detailsLanguageCode: String {
        Country.from(regionId: RegionId) == .norway ? "nb" : textLanguageCode
    }

    var hasActiveEmergencyWarning: Bool {
        guard let warning = EmergencyWarning, !warning.isEmpty else { return false }
        return warning != "Not given" && warning != "Ikke gitt"
    }

    /// The forecaster's notes on the snowpack and what has been seen in it. The
    /// first needs no heading of its own below "Snowpack".
    var snowpackNotes: [SnowpackNote] {
        [
            SnowpackNote(heading: nil, text: SnowSurface),
            SnowpackNote(heading: String(localized: "Weak layers"), text: CurrentWeaklayers),
            SnowpackNote(heading: String(localized: "Recent avalanches"), text: LatestAvalancheActivity),
            SnowpackNote(heading: String(localized: "Observations"), text: LatestObservations),
        ].compactMap(\.self)
    }
}

struct SnowpackNote: Equatable, Sendable {
    let heading: String?
    let text: String

    init?(heading: String?, text: String?) {
        guard let text = text?.trimmedText else { return nil }
        self.heading = heading
        self.text = text
    }
}

extension AvalancheWarningDetailed {
    var summary: AvalancheWarningSimple {
        AvalancheWarningSimple(RegId: RegId, RegionId: RegionId, RegionName: RegionName,
            RegionTypeName: RegionTypeName, ValidFrom: ValidFrom, ValidTo: ValidTo,
            NextWarningTime: NextWarningTime, PublishTime: PublishTime, DangerLevel: DangerLevel,
            MainText: MainText, LangKey: LangKey, EmergencyWarning: EmergencyWarning,
            BulletinValidFrom: BulletinValidFrom,
            DangerIncreaseTime: DangerIncreaseTime, DangerDecreaseTime: DangerDecreaseTime,
            Part: Part, Parts: Parts?.map(\.summary))
    }
}

extension AvalancheWarningDetailed {
    /// What the region list already knows about a day, to show until the full
    /// forecast arrives.
    init(overview: AvalancheWarningSimple) {
        self.init(
            UtmZone: 0, UtmEast: 0, UtmNorth: 0, EmergencyWarning: overview.EmergencyWarning,
            ExposedHeightFill: 0, ExposedHeight1: 0, RegId: overview.RegId, RegionId: overview.RegionId,
            RegionName: overview.RegionName, RegionTypeId: 0, RegionTypeName: overview.RegionTypeName,
            DangerLevel: overview.DangerLevel, ValidFrom: overview.ValidFrom, ValidTo: overview.ValidTo,
            NextWarningTime: overview.NextWarningTime, PublishTime: overview.PublishTime,
            MainText: overview.MainText, LangKey: overview.LangKey, BulletinValidFrom: overview.BulletinValidFrom,
            Part: overview.Part, Parts: overview.Parts?.map(Self.init(overview:)))
    }

    /// Sweden's region list doesn't say when a forecast was published, so the time
    /// is only known once the full forecast has arrived.
    func hasPublishTime(isOverview: Bool) -> Bool {
        !isOverview || Country.from(regionId: RegionId) != .sweden
    }
}
