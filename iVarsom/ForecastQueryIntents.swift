import AppIntents
import SwiftUI
import WidgetKit

/// Recent days people can say in a Siri phrase. App Shortcut phrases can't
/// contain dates, so spoken days are an enum; Shortcuts can pass any date.
/// Raw values are saved in shortcuts: add cases, but never rename or reorder.
enum PastForecastDay: String, AppEnum {
    case yesterday, lastMonday, lastTuesday, lastWednesday, lastThursday, lastFriday, lastSaturday, lastSunday

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Earlier day"
    static let caseDisplayRepresentations: [PastForecastDay: DisplayRepresentation] = [
        .yesterday: "yesterday",
        .lastMonday: "last Monday",
        .lastTuesday: "last Tuesday",
        .lastWednesday: "last Wednesday",
        .lastThursday: "last Thursday",
        .lastFriday: "last Friday",
        .lastSaturday: "last Saturday",
        .lastSunday: "last Sunday",
    ]

    /// Gregorian weekday, where Sunday is 1.
    private var weekday: Int? {
        switch self {
        case .yesterday: nil
        case .lastSunday: 1
        case .lastMonday: 2
        case .lastTuesday: 3
        case .lastWednesday: 4
        case .lastThursday: 5
        case .lastFriday: 6
        case .lastSaturday: 7
        }
    }

    /// Noon on the day in `calendar`. "Last Saturday" is the most recent
    /// Saturday before today.
    func date(before now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        var daysBack = 1
        if let weekday {
            daysBack = (calendar.component(.weekday, from: today) - weekday + 7) % 7
            if daysBack == 0 { daysBack = 7 }
        }
        let day = calendar.date(byAdding: .day, value: -daysBack, to: today)!
        return calendar.date(byAdding: .hour, value: 12, to: day)!
    }
}

/// The forecast for a region on a chosen day, including past seasons.
struct GetAvalancheWarningForDateIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Avalanche Forecast for Date"
    static let description = IntentDescription(
        "Get the avalanche forecast published for a day in Norway or Sweden, including past seasons.")
    static let supportedModes: IntentModes = .background

    @Parameter(
        title: "Region",
        description: "The official forecast area requested, such as Lyngen, or the current position if explicitly requested.",
        requestValueDialog: IntentDialog("Which region do you want the avalanche warning for?"))
    var region: RegionConfigOptionAppEntity

    @Parameter(
        title: "Date", description: "The requested calendar day in the forecast region, including past seasons.",
        kind: .date)
    var date: Date?

    /// Filled by Siri phrases; Shortcuts shows the date instead.
    @Parameter(
        title: "Earlier day",
        description: "An earlier weekday relative to the region. Leave empty when an explicit date is available.")
    var pastDay: PastForecastDay?

    static var parameterSummary: some ParameterSummary {
        Summary("Get avalanche forecast for \(\.$region) on \(\.$date)")
    }

    init() {}

    init(pastDay: PastForecastDay) {
        self.pastDay = pastDay
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AvalancheForecastEntity> & ProvidesDialog & ShowsSnippetView {
        let language = answerLanguage
        do {
            guard let id = Int(region.id) else { throw ForecastError.invalidRegion }
            let location = try await ForecastRegionResolver.resolveForIntent(id)
            let regionID = location.regionID
            let day: Date
            if let date {
                day = ForecastLookup.regionDay(for: date, regionID: regionID)
            } else if let pastDay {
                day = pastDay.date(before: Date.current, calendar: ForecastSelection.calendar(regionID: regionID))
            } else {
                let requested = try await $date.requestValue(IntentDialog("Which day?"))
                day = ForecastLookup.regionDay(for: requested, regionID: regionID)
            }
            let result = try await ForecastLookup.live(language: language.forecastLanguage)
                .forecast(at: location, on: day)
            return result.intentResult(isVoiceOnly: isVoiceOnly, language: language)
        } catch let error as ForecastError {
            throw error.worded(in: language)
        }
    }
}

/// Forecasts for every favorite region, for a quick check before a trip.
struct GetFavoriteForecastsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Favorite Avalanche Forecasts"
    static let description = IntentDescription("Get published avalanche forecasts for your favorite regions.")
    static let supportedModes: IntentModes = .background

    @Parameter(
        title: "Forecast day",
        description: "Use current for the active bulletin, or tomorrow for the next calendar day in the region.",
        default: .today)
    var day: ForecastDay

    static var parameterSummary: some ParameterSummary {
        Summary("Get avalanche forecasts for my favorites") { \.$day }
    }

    init() {}

    init(day: ForecastDay) {
        self.day = day
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[AvalancheForecastEntity]> & ProvidesDialog & ShowsSnippetView {
        let language = answerLanguage
        let favorites = FavoritesService.savedFavorites()
        guard !favorites.isEmpty else { throw ForecastError.noFavorites.worded(in: language) }
        // One widget reload after all regions are saved, not one per favorite.
        let lookup = ForecastLookup.live(language: language.forecastLanguage, reloadWidgets: false)
        let day = day
        typealias Outcome = (index: Int, regionID: Int, result: Swift.Result<ForecastLookup.Result, any Error>)
        let outcomes = await withTaskGroup(of: Outcome.self) { group in
            for (index, id) in favorites.enumerated() {
                group.addTask {
                    var regionID = id
                    do {
                        let location = try await Self.location(for: id)
                        regionID = location.regionID
                        return (index, regionID, .success(try await lookup.forecast(at: location, day: day)))
                    } catch { return (index, regionID, .failure(error)) }
                }
            }
            var outcomes: [Outcome] = []
            for await outcome in group { outcomes.append(outcome) }
            return outcomes.sorted { $0.index < $1.index }
        }
        try Task.checkCancellation()
        // The current position can resolve to a region that is also a favorite.
        var seen = Set<Int>()
        let results = outcomes.compactMap { try? $0.result.get() }.filter { seen.insert($0.snapshot.regionID).inserted }
        let failures = outcomes.compactMap { outcome -> (regionID: Int, error: any Error)? in
            guard case .failure(let error) = outcome.result, seen.insert(outcome.regionID).inserted else { return nil }
            return (outcome.regionID, error)
        }
        guard !results.isEmpty else { throw ForecastError.combining(failures.map(\.error)).worded(in: language) }
        WidgetCenter.shared.reloadTimelines(ofKind: "iVarsomWidget")
        let entities = results.map {
            AvalancheForecastEntity(warning: $0.warning, snapshot: $0.snapshot, isCached: $0.isCached)
        }
        func names(_ failures: [(regionID: Int, error: any Error)]) -> [String] {
            failures.compactMap { failure in
                if failure.regionID == RegionOption.currentPositionOption.id { return language.string("Current position") }
                return RegionOption.allOptions.first { $0.id == failure.regionID }?.name
                    .replacingOccurrences(of: "\u{200B}", with: "")
            }
        }
        let withoutForecast = failures.filter { ($0.error as? ForecastError) == .noForecast }
        let failed = failures.filter { ($0.error as? ForecastError) != .noForecast }
        let dialog = ForecastAnswer.summary(
            for: results, failed: names(failed), withoutForecast: names(withoutForecast),
            isVoiceOnly: isVoiceOnly, language: language)
        return .result(value: entities, dialog: IntentDialog(stringLiteral: dialog)) {
            FavoriteForecastsSnippetView(results: results)
        }
    }

    /// Bound the wait for a fix and report failures alongside named favorites.
    private static func location(for favorite: Int) async throws -> ForecastLocation {
        guard favorite == RegionOption.currentPositionOption.id else {
            return try await ForecastRegionResolver.resolveForIntent(favorite)
        }
        return try await withThrowingTaskGroup(of: ForecastLocation.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await ForecastRegionResolver.resolveForIntent(favorite) }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw ForecastError.locationUnavailable
            }
            guard let first = try await group.next() else { throw ForecastError.locationUnavailable }
            return first
        }
    }
}

/// One row per favorite: danger icon, region, danger level, forecast day and,
/// for a saved forecast, when it was downloaded.
///
/// `speechLocale` makes VoiceOver pronounce region names in their own language,
/// as in the app's region list, and also sets the environment locale. The
/// app-language labels are therefore resolved here as strings, so they don't
/// switch to Norwegian or Swedish.
struct FavoriteForecastsSnippetView: View {
    let results: [ForecastLookup.Result]
    var now = Date.current

    private static let downloadFormat = Date.FormatStyle.dateTime.day().month(.abbreviated).hour().minute()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(results, id: \.warning.RegionId) { result in
                let warning = result.warning
                HStack(spacing: 12) {
                    DangerIcon(dangerLevel: warning.DangerLevel)
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(warning.displayName)
                            .font(.headline)
                        Text(verbatim: "\(warning.DangerLevel.localizedName) · \(day(of: warning))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let parts = warning.partsText {
                            parts
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if result.isCached {
                            HStack(spacing: 4) {
                                Image(systemName: "clock.arrow.circlepath")
                                Text(verbatim: String(localized: "Saved forecast"))
                                Text(verbatim: result.snapshot.downloadedAt.formatted(Self.downloadFormat))
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if warning.hasActiveEmergencyWarning {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rowLabel(for: result))
                .speechLocale(for: warning.RegionId)
            }
        }
        .padding()
    }

    /// "Today" or "Tomorrow" in the region's calendar and the app's language.
    private func day(of warning: AvalancheWarningSimple, midSentence: Bool = false) -> String {
        ForecastSelection.dayLabel(warning.ValidFrom, regionID: warning.RegionId, now: now, midSentence: midSentence)
    }

    private func rowLabel(for result: ForecastLookup.Result) -> String {
        let warning = result.warning
        var label = "\(warning.displayName), \(day(of: warning, midSentence: true)), "
            + String(localized: "Danger level \(warning.DangerLevel.description), \(warning.DangerLevel.localizedName)")
        if let parts = warning.partsAccessibilityLabel { label += ", \(parts)" }
        if warning.hasActiveEmergencyWarning { label += ", " + String(localized: "Emergency warning") }
        if result.isCached {
            let downloaded = result.snapshot.downloadedAt.formatted(Self.downloadFormat)
            label += ". " + String(localized: "Saved forecast from \(downloaded).")
        }
        return label
    }
}
