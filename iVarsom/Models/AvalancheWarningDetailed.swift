import Foundation
import SwiftUI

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

    var hasActiveEmergencyWarning: Bool {
        guard let warning = EmergencyWarning, !warning.isEmpty else { return false }
        return warning != "Not given" && warning != "Ikke gitt"
    }
}

extension AvalancheWarningDetailed {
    var summary: AvalancheWarningSimple {
        AvalancheWarningSimple(RegId: RegId, RegionId: RegionId, RegionName: RegionName,
            RegionTypeName: RegionTypeName, ValidFrom: ValidFrom, ValidTo: ValidTo,
            NextWarningTime: NextWarningTime, PublishTime: PublishTime, DangerLevel: DangerLevel,
            MainText: MainText, LangKey: LangKey, EmergencyWarning: EmergencyWarning,
            BulletinValidFrom: BulletinValidFrom,
            Part: Part, Parts: Parts?.map(\.summary))
    }
}
