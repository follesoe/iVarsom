import AppIntents
import Foundation

struct AvalancheForecastEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Avalanche forecast"
    static let defaultQuery = Query()
    let id: String
    private let regionID: Int

    @Property(title: "Region",
              description: "The official name of the region covered by the avalanche forecast.")
    var region: String

    @Property(title: "Forecast date",
              description: "The local calendar day the bulletin describes in the forecast region.")
    var forecastDate: Date

    @Property(title: "Danger level",
              description: "Avalanche danger from 1 (low) to 5 (very high). A missing rating means the danger is unknown.")
    var dangerLevel: Int?

    @Property(title: "Summary",
              description: "The forecast provider’s summary of avalanche conditions and advice for this region.")
    var summary: String

    @Property(title: "Valid until",
              description: "The date and time the provider gives for the end of the bulletin’s validity.")
    var validUntil: Date

    @Property(title: "Downloaded",
              description: "When the app retrieved this forecast. The provider may have published it earlier.")
    var downloadedAt: Date

    @Property(title: "Saved forecast",
              description: "True when the app reports a saved copy. Include the download time when reading it aloud.")
    var isCached: Bool

    @Property(title: "Emergency warning",
              description: "The provider’s emergency message, if issued. Its absence does not mean there is no avalanche danger.")
    var emergencyWarning: String?

    @Property(title: "Forecast source",
              description: "Link to the official regional forecast. In Iceland this opens the latest bulletin.")
    var source: URL

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(region)", subtitle: "\(ForecastSelection.dateText(forecastDate, regionID: regionID, style: .init(date: .abbreviated, time: .omitted)))")
    }

    /// - Parameter archiveDay: The day of a bulletin from the provider's archive.
    ///   Its ID adds the day, so the query can fetch it again; current
    ///   forecasts keep the `region|language|bulletin` format.
    init(warning: AvalancheWarningSimple, snapshot: ForecastSnapshot, isCached: Bool, archiveDay: Date? = nil) {
        regionID = warning.RegionId
        id = "\(warning.RegionId)|\(snapshot.language)|\(warning.RegId)"
            + (archiveDay.map { "|" + Self.dayFormat(regionID: warning.RegionId).format($0) } ?? "")
        region = warning.displayName
        forecastDate = warning.ValidFrom
        dangerLevel = Int(warning.DangerLevel.rawValue).flatMap { (1...5).contains($0) ? $0 : nil }
        summary = warning.MainText
        validUntil = warning.ValidTo
        downloadedAt = snapshot.downloadedAt
        self.isCached = isCached
        emergencyWarning = warning.hasActiveEmergencyWarning ? warning.EmergencyWarning : nil
        source = warning.VarsomUrl
    }

    static func dayFormat(regionID: Int) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: ForecastSelection.calendar(regionID: regionID).timeZone).year().month().day()
    }

    struct Query: EntityQuery {
        private let store: SharedForecastStore
        private let now: @Sendable () -> Date
        /// The repository for archive bulletins in a provider language.
        private let archive: @Sendable (VarsomApiClient.Language) -> any WarningRepositoryProviding

        init() {
            self.init(store: SharedForecastStore()) { language in WarningRepository(cache: nil, language: { language }) }
        }

        init(
            store: SharedForecastStore, now: @escaping @Sendable () -> Date = { Date.current },
            archive: @escaping @Sendable (VarsomApiClient.Language) -> any WarningRepositoryProviding
        ) {
            self.store = store
            self.now = now
            self.archive = archive
        }

        func entities(for identifiers: [String]) async throws -> [AvalancheForecastEntity] {
            let now = now()
            var entities: [AvalancheForecastEntity] = []
            for id in identifiers {
                let parts = id.split(separator: "|")
                if parts.count == 4, let entity = await archived(parts) {
                    entities.append(entity)
                    continue
                }
                guard parts.count == 3, let regionID = Int(parts[0]), let warningID = Int(parts[2]),
                      let snapshot = await store.load(regionID: regionID, language: String(parts[1]), now: now),
                      let warning = snapshot.warnings.flatMap(\.withParts).first(where: {
                          $0.RegId == warningID && $0.validityEnd > now && $0.PublishTime <= now
                      }) else { continue }
                entities.append(AvalancheForecastEntity(warning: warning, snapshot: snapshot, isCached: true))
            }
            return entities
        }

        /// Fetches an archive bulletin again; nothing is stored for earlier days.
        private func archived(_ parts: [Substring]) async -> AvalancheForecastEntity? {
            guard let regionID = Int(parts[0]), let warningID = Int(parts[2]),
                let midnight = try? AvalancheForecastEntity.dayFormat(regionID: regionID).parse(String(parts[3]))
            else { return nil }
            let key = String(parts[1])
            // The Icelandic feed uses language codes. Norway and Sweden use 1 for native text.
            let language: VarsomApiClient.Language = switch key {
            case "iceland-is": .icelandic
            case "norway-1", "sweden-1": .norwegian
            default: .english
            }
            let day = midnight.addingTimeInterval(12 * 3600)
            let now = now()
            guard let warnings = try? await archive(language).loadWarnings(on: day, regionID: regionID),
                let warning = warnings.flatMap(\.withParts).first(where: { $0.RegId == warningID })
            else { return nil }
            let snapshot = ForecastSnapshot(
                regionID: regionID, language: key, requestStartedAt: now, downloadedAt: now, warnings: warnings)
            return AvalancheForecastEntity(warning: warning, snapshot: snapshot, isCached: false, archiveDay: day)
        }
    }
}
