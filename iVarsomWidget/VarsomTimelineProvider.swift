import AppIntents
import Foundation
import WidgetKit

struct Provider: AppIntentTimelineProvider {
    typealias Entry = WarningEntry

    typealias Intent = SelectRegion

    func placeholder(in context: Context) -> WarningEntry {
        .placeholder(now: .current)
    }

    func errorEntry(errorMessage: String, configuration: SelectRegion = SelectRegion(), date: Date = Date.current) -> WarningEntry {
        let regionID = configuration.regionID
        let errorWarning = AvalancheWarningSimple(
            RegId: 1,
            RegionId: regionID,
            RegionName: RegionOption.allOptions.first { $0.id == regionID }?.name ?? RegionOption.defaultOption.name,
            RegionTypeName: "A",
            ValidFrom: date,
            ValidTo: date,
            NextWarningTime: date,
            PublishTime: date,
            DangerLevel: .unknown,
            MainText: errorMessage,
            LangKey: 2)

        return WarningEntry(
            date: date,
            currentWarning: errorWarning,
            warnings: [AvalancheWarningSimple](),
            configuration: configuration,
            relevance: TimelineEntryRelevance(score: 0.0),
            hasError: true,
            errorMessage: errorMessage)
    }

    func snapshot(for configuration: SelectRegion, in context: Context) async -> WarningEntry {
        if context.isPreview { return await galleryEntry(for: configuration) }
        return await loadTimeline(for: configuration).entries[0]
    }

    /// The widget gallery can't wait for a download or a position, so it shows the
    /// region's downloaded forecast or else an example.
    private func galleryEntry(for configuration: SelectRegion) async -> WarningEntry {
        let now = Date.current
        let regionID = RegionOption.regions.first { String($0.id) == configuration.region?.id }?.id
            ?? RegionOption.widgetDefault().id
        let language = SharedForecastStore.languageKey(regionID: regionID, language: VarsomApiClient.currentLang())
        guard let snapshot = await SharedForecastStore().load(regionID: regionID, language: language, now: now),
              let entry = createTimeline(
                loaded: LoadedForecast(snapshot: snapshot, isCached: false), configuration: configuration, now: now
              ).entries.first, !entry.hasError
        else { return .example(now: now) }
        return entry
    }

    func timeline(for configuration: SelectRegion, in context: Context) async -> Timeline<WarningEntry> {
        await loadTimeline(for: configuration)
    }

    private func loadTimeline(for configuration: SelectRegion) async -> Timeline<WarningEntry> {
        let now = Date.current
        do {
            let location = try await ForecastRegionResolver.resolve(configuration.regionID)
            let loaded = try await ForecastService().load(regionID: location.regionID)
                .forecast(inPart: location.partID)
            return createTimeline(loaded: loaded, configuration: configuration, now: now)
        } catch {
            let entry = errorEntry(errorMessage: error.localizedDescription, configuration: configuration, date: now)
            return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(15 * 60)))
        }
    }

    func recommendations() -> [AppIntentRecommendation<SelectRegion>] {
        #if os(watchOS)
        // watchOS 26 presents region/day configuration when no fixed presets
        // are supplied. Smart Stack suggestions still come from relevance().
        return []
        #else
        let favorites = FavoritesService.savedFavorites()
        let regions: [RegionOption]
        if favorites.isEmpty {
            regions = [RegionOption.currentPositionOption]
        } else {
            let options = RegionOption.options(in: CountryPreferences.savedCountries())
            let favoriteRegions = favorites.compactMap { id in options.first { $0.id == id } }
            regions = favoriteRegions.isEmpty ? [RegionOption.currentPositionOption] : favoriteRegions
        }
        return regions.map { region in
            let regionOption = RegionConfigOptionAppEntity(
                id: "\(region.id)",
                displayString: region.name)
            regionOption.regionId = region.id
            let intent = SelectRegion()
            intent.region = regionOption
            return AppIntentRecommendation(intent: intent, description: region.name)
        }
        #endif
    }

    func createTimeline(loaded: LoadedForecast, configuration: SelectRegion, now: Date) -> Timeline<Entry> {
        let snapshot = loaded.snapshot
        let plan = ForecastTimeline(loaded: loaded, day: configuration.day, now: now)
        let entries = plan.entries.map { moment in
            let date = moment.date
            let warning = moment.warning
            let unavailable = AvalancheWarningSimple(
                RegId: 0, RegionId: snapshot.regionID,
                RegionName: RegionOption.getName(id: snapshot.regionID, def: ""), RegionTypeName: "A",
                ValidFrom: date, ValidTo: date, NextWarningTime: date, PublishTime: date,
                DangerLevel: .unknown, MainText: String(localized: "No forecast available for this day"), LangKey: 2)
            return WarningEntry(date: date, currentWarning: warning ?? unavailable,
                warnings: moment.warnings, configuration: configuration,
                relevance: warning.map { TimelineEntryRelevance(score: $0.DangerLevelNumeric,
                    duration: max(0, $0.validityEnd.timeIntervalSince(date))) },
                hasError: warning == nil,
                errorMessage: warning == nil ? String(localized: "No forecast available for this day") : nil,
                downloadedAt: snapshot.downloadedAt, isCached: moment.isCached)
        }
        #if DEBUG
            // WidgetKit uses the system clock, even when the forecast clock is
            // historical. Keep the selected moment instead of advancing through
            // every past entry to an expired forecast during screenshot capture.
            if Date.previewDate != nil {
                return Timeline(entries: Array(entries.prefix(1)), policy: .never)
            }
        #endif
        return Timeline(entries: entries, policy: .after(plan.refreshAfter))
    }
}
