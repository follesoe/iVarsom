import Foundation
import SwiftUI

/// A part of a region with its own bulletin. Sweden splits a region on days when
/// conditions differ within it.
struct ForecastPart: Codable, Sendable, Hashable, Identifiable {
    /// The app's ID, which also identifies the part's border in `RegionGeoData`.
    let id: Int
    /// The provider's name in the bulletin's language, such as "West" or "Västra delområdet".
    let name: String
    /// Places in the part, such as "Åre, Storulvån, Sylarna".
    let places: String?
    /// The provider's page for the part's bulletin.
    let url: URL?

    /// For lists and widgets: "Västra" rather than "Västra delområdet".
    var shortName: String { name.replacingOccurrences(of: " delområdet", with: "") }
}

struct AvalancheWarningSimple: Codable, Sendable, Hashable, AvalancheWarningProtocol {
    var RegId: Int
    var RegionId: Int
    var RegionName: String
    var RegionTypeName: String
    var ValidFrom: Date
    var ValidTo: Date
    var NextWarningTime: Date
    var PublishTime: Date
    var DangerLevel: DangerLevel
    var MainText: String
    var LangKey: Int
    var EmergencyWarning: String?
    /// Actual interval start when the provider's display day differs (Sweden).
    var BulletinValidFrom: Date?
    /// When the danger rises or falls during the day. The provider's lists leave
    /// these out, so they are only known from a region's full forecast.
    var DangerIncreaseTime: Date?
    var DangerDecreaseTime: Date?
    /// Set when this is the forecast for one part of a split region.
    var Part: ForecastPart?
    /// The parts' own forecasts on a day the region is split. `DangerLevel` is the
    /// highest of them, unless `Part` says that this is the forecast for one part.
    var Parts: [AvalancheWarningSimple]?

    /// The forecast for a person in the part: the part's own on a day the region
    /// is split, otherwise the region's. The other parts stay listed in `Parts`.
    func forecast(inPart partID: Int?) -> AvalancheWarningSimple {
        // Without a published level for the part, the region's highest is safer.
        guard let partID, var own = Parts?.first(where: { $0.Part?.id == partID }), own.DangerLevel != .unknown
        else { return self }
        own.Parts = Parts
        return own
    }

    /// This forecast followed by its parts' forecasts, for looking one up by ID.
    var withParts: [AvalancheWarningSimple] {
        [self] + (Parts ?? []).compactMap { $0.Part.map { forecast(inPart: $0.id) } }
    }

    /// Every part's level in a split region, such as "West 2 · East 1". A location
    /// symbol marks the part when this is the forecast for where the person is.
    var partsText: Text? {
        guard let Parts, !Parts.isEmpty else { return nil }
        let labels = Parts.map { warning in
            let label = "\(warning.Part?.shortName ?? "") \(warning.DangerLevel.description)"
            return warning.Part?.id == Part?.id ? Text("\(Image(systemName: "location.fill")) \(label)") : Text(verbatim: label)
        }
        return labels.dropFirst().reduce(labels[0]) { Text("\($0) · \($1)") }
    }

    /// The same for VoiceOver: "West Moderate, East Low".
    var partsAccessibilityLabel: String? {
        Parts?.map { "\($0.Part?.shortName ?? "") \($0.DangerLevel.localizedName)" }.joined(separator: ", ")
    }

    var hasActiveEmergencyWarning: Bool {
        guard let warning = EmergencyWarning, !warning.isEmpty else { return false }
        return warning != "Not given" && warning != "Ikke gitt"
    }

    /// Widgets expose a single accessibility element, so its label must retain
    /// the provider's guidance and emergency text as well as the danger level.
    func accessibilitySummary(downloadedAt: Date?, isCached: Bool) -> String {
        var text = "\(displayName). \(DangerLevel.description), \(DangerLevel.localizedName). \(formattedForecastDate(.init(date: .abbreviated, time: .omitted)))."
        for change in dangerChanges { text += " \(change.localizedDescription)." }
        if hasActiveEmergencyWarning, let EmergencyWarning { text += " \(EmergencyWarning)" }
        // The text for a whole split region already starts with every part's level.
        if Part != nil, let partsAccessibilityLabel { text += " \(partsAccessibilityLabel)." }
        if !MainText.isEmpty { text += " \(MainText)" }
        if isCached { text += " \(String(localized: "Saved forecast"))" }
        if let downloadedAt { text += " \(String(localized: "Downloaded")) \(downloadedAt.formatted(date: .abbreviated, time: .shortened))." }
        return text
    }
}
