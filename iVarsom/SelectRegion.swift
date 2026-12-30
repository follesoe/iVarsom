import Foundation
import AppIntents

struct SelectRegion: AppIntent, WidgetConfigurationIntent, CustomIntentMigratedAppIntent {
    static let intentClassName = "SelectRegionIntent"

    static let title: LocalizedStringResource = "Select Region"
    static let description = IntentDescription(
        LocalizedStringResource("Select which region you wish to view avalanche warnings from"))

    @Parameter(title: "Region", query: RegionConfigOptionAppEntity.WidgetQuery())
    var region: RegionConfigOptionAppEntity?

    @Parameter(title: "Forecast day", default: .today)
    var day: ForecastDay

    static var parameterSummary: some ParameterSummary {
        Summary { \.$region; \.$day }
    }

    /// The region the widget shows. A new widget has its default stored with it. One
    /// from before 6.1 may have no region, and then gets the default passed in on every
    /// update. It stays on the region it has always shown: following the favorites would
    /// change it unseen, and the round widget doesn't name its region.
    var regionID: Int {
        guard let region, !region.isAssumed else { return RegionOption.defaultOption.id }
        return Int(region.id) ?? region.regionId ?? RegionOption.defaultOption.id
    }

    func perform() async throws -> some IntentResult {
        return .result()
    }
}

