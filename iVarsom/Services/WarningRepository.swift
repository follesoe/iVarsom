import Foundation

enum WarningSource: Sendable { case network, cache }

/// One country's regions with their overview forecasts.
struct CountryRegions: Sendable {
    var regions: [RegionSummary]
    /// `.cache` when any of the forecasts were saved from an earlier download.
    var source = WarningSource.network
    /// When the oldest of the forecasts was downloaded.
    var downloadedAt: Date
    /// False when some regions could not be downloaded this time.
    var isFresh = true

    /// Saved lists start with the day they were downloaded. Without days that have
    /// passed, an old level never stands where the current one belongs.
    func withoutExpiredDays(at date: Date) -> CountryRegions {
        var result = self
        for index in regions.indices {
            result.regions[index].AvalancheWarningList.removeAll { $0.validityEnd <= date }
        }
        return result
    }
}

/// The regions of every country that has answered or was saved earlier.
struct RegionCatalog: Sendable {
    var countries: [Country: CountryRegions] = [:]

    var norway: [RegionSummary] { countries[.norway]?.regions ?? [] }
    var sweden: [RegionSummary] { countries[.sweden]?.regions ?? [] }
    var iceland: [RegionSummary] { countries[.iceland]?.regions ?? [] }
    var allRegions: [RegionSummary] { norway + sweden + iceland }
    var isEntirelyFresh: Bool { Country.allCases.allSatisfy { countries[$0]?.isFresh == true } }

    /// When a country's forecasts were downloaded, if they are saved ones.
    func savedAt(_ country: Country) -> Date? {
        countries[country].flatMap { $0.source == .cache ? $0.downloadedAt : nil }
    }

    func withoutExpiredDays(at date: Date) -> RegionCatalog {
        RegionCatalog(countries: countries.mapValues { $0.withoutExpiredDays(at: date) })
    }
}

struct LoadedWarnings: Sendable {
    let warnings: [AvalancheWarningDetailed]
    let source: WarningSource
    let downloadedAt: Date
}

enum WarningCachePolicy: Sendable { case networkOnly, fallback }

struct WarningRequest: Sendable {
    let regionID: Int
    let from: Date
    let to: Date
    let historyDays: Int

    init(regionID: Int, from: Date, to: Date, relativeTo date: Date) {
        self.regionID = regionID
        self.from = from
        self.to = to
        let calendar = ForecastSelection.calendar(regionID: regionID)
        historyDays = max(
            0,
            calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: date)
            ).day ?? 0)
    }

    init(regionID: Int, date: Date, daysBefore: Int, daysAfter: Int) {
        let calendar = ForecastSelection.calendar(regionID: regionID)
        self.init(
            regionID: regionID,
            from: calendar.date(byAdding: .day, value: -max(0, daysBefore), to: date)!,
            to: calendar.date(byAdding: .day, value: daysAfter, to: date)!, relativeTo: date)
    }
}

/// The app, widgets and intents share provider routing while choosing their own
/// cache policy. Presentation models never need to know which country owns an ID.
protocol WarningRepositoryProviding: Sendable {
    /// The regions saved from earlier downloads, to show while new ones load. Leaves
    /// out those in another language than the current one.
    func savedRegions() async -> RegionCatalog
    /// One country's regions: downloaded, or the saved ones if that fails.
    func loadRegions(country: Country) async throws -> CountryRegions
    /// A region's saved forecasts, to show while new ones load, unless they are in
    /// another language than the current one.
    func savedWarnings(regionID: Int) async -> LoadedWarnings?
    func loadWarnings(_ request: WarningRequest, cachePolicy: WarningCachePolicy) async throws -> LoadedWarnings
    func loadSummaries(_ request: WarningRequest) async throws -> [AvalancheWarningSimple]
    /// Bulletins for one forecast day, past or upcoming, for Siri and Shortcuts.
    func loadWarnings(on date: Date, regionID: Int) async throws -> [AvalancheWarningSimple]
}

extension WarningRepositoryProviding {
    /// Downloads every country at the same time and reports each as it arrives, so
    /// that the slowest provider doesn't hold back the others. A country that is
    /// still loading, or fails with nothing saved, keeps its regions in `previous`.
    @MainActor
    func loadRegions(
        replacing previous: RegionCatalog = RegionCatalog(),
        onArrival: @MainActor (RegionCatalog) -> Void = { _ in }
    ) async throws -> RegionCatalog {
        try Task.checkCancellation()
        var catalog = previous
        await withTaskGroup(of: (Country, CountryRegions?).self) { group in
            for country in Country.allCases {
                group.addTask { (country, try? await loadRegions(country: country)) }
            }
            for await (country, loaded) in group {
                guard !Task.isCancelled else { continue }
                if let loaded {
                    catalog.countries[country] = loaded
                } else {
                    catalog.countries[country]?.source = .cache
                    catalog.countries[country]?.isFresh = false
                }
                onArrival(catalog)
            }
        }
        try Task.checkCancellation()
        guard !catalog.countries.isEmpty else { throw WarningRepository.RepositoryError.unavailable }
        return catalog
    }
}

actor WarningRepository: WarningRepositoryProviding {
    private var warningRequests: [Int: UUID] = [:]
    private var regionRequests: [Country: UUID] = [:]
    private let norway: any VarsomAPIProviding
    private let sweden: any LavinprognoserAPIProviding
    private let iceland: any IcelandAPIProviding
    private let cache: (any CacheServiceProtocol)?
    private let language: @Sendable () -> VarsomApiClient.Language
    private let sharedForecasts: SharedForecastStore?
    private let now: @Sendable () -> Date

    static func live() -> WarningRepository {
        WarningRepository(sharedForecasts: SharedForecastStore(reloadWidgets: true))
    }

    init(
        norway: any VarsomAPIProviding = VarsomApiClient(),
        sweden: any LavinprognoserAPIProviding = LavinprognoserApiClient(),
        iceland: any IcelandAPIProviding = IcelandApiClient(),
        cache: (any CacheServiceProtocol)? = CacheService(),
        language: @escaping @Sendable () -> VarsomApiClient.Language = VarsomApiClient.currentLang,
        sharedForecasts: SharedForecastStore? = nil,
        now: @escaping @Sendable () -> Date = { Date.current }
    ) {
        self.norway = norway
        self.sweden = sweden
        self.iceland = iceland
        self.cache = cache
        self.language = language
        self.sharedForecasts = sharedForecasts
        self.now = now
    }

    func savedRegions() async -> RegionCatalog {
        var catalog = RegionCatalog()
        for country in Country.allCases {
            catalog.countries[country] = await savedRegions(country: country, inAnyLanguage: false)
        }
        return catalog
    }

    /// After a failed download, forecasts in the previous language are better than none.
    private func savedRegions(country: Country, inAnyLanguage: Bool = true) async -> CountryRegions? {
        guard let saved = await cache?.loadRegions(country: country),
              inAnyLanguage || isInCurrentLanguage(saved, country: country) else { return nil }
        return CountryRegions(regions: saved.data, source: .cache, downloadedAt: saved.cachedAt, isFresh: false)
            .withoutExpiredDays(at: now())
    }

    func loadRegions(country: Country) async throws -> CountryRegions {
        try Task.checkCancellation()
        let requestID = UUID()
        regionRequests[country] = requestID
        let requestLanguage = language()
        do {
            let loaded: CountryRegions
            switch country {
            case .norway:
                let regions = try await norway.loadRegions(lang: requestLanguage).filter { $0.TypeName == "A" }
                loaded = CountryRegions(regions: regions, downloadedAt: now())
            case .sweden:
                loaded = CountryRegions(
                    regions: try await sweden.loadRegions(lang: requestLanguage), downloadedAt: now())
            case .iceland:
                loaded = await restoringFailedRegions(in: try await iceland.loadRegions(lang: requestLanguage))
            }
            try Task.checkCancellation()
            if regionRequests[country] == requestID {
                await cache?.saveRegions(
                    loaded.regions, country: country,
                    language: SharedForecastStore.languageKey(country: country, language: requestLanguage),
                    downloadedAt: loaded.downloadedAt)
            }
            return loaded
        } catch {
            try error.rethrowCancellation()
            let saved = await savedRegions(country: country)
            try Task.checkCancellation()
            guard let saved else { throw error }
            return saved
        }
    }

    /// Fill gaps in a partial Iceland download from the saved catalog. Expired days
    /// are dropped so an old danger level never sits beside current regions; without
    /// usable saved data the region stays listed, with no danger level.
    private func restoringFailedRegions(in result: IcelandRegions) async -> CountryRegions {
        guard !result.failedRegionIDs.isEmpty else {
            return CountryRegions(regions: result.regions, downloadedAt: now())
        }
        let saved = await savedRegions(country: .iceland)
        let restored = RegionOption.icelandRegions.filter { result.failedRegionIDs.contains($0.id) }.map { option in
            saved?.regions.first { $0.id == option.id }
                ?? RegionSummary(Id: option.id, Name: option.name, TypeName: "A", AvalancheWarningList: [])
        }
        let regions = result.regions + restored
        // The saved date covers the whole country, so the restored regions' age
        // is never understated.
        let savedAt = restored.contains { !$0.AvalancheWarningList.isEmpty } ? saved?.downloadedAt : nil
        return CountryRegions(
            regions: RegionOption.icelandRegions.compactMap { option in regions.first { $0.id == option.id } },
            source: savedAt == nil ? .network : .cache, downloadedAt: savedAt ?? now(), isFresh: false)
    }

    func savedWarnings(regionID: Int) async -> LoadedWarnings? {
        await savedWarnings(regionID: regionID, inAnyLanguage: false)
    }

    private func isInCurrentLanguage<T>(_ saved: CacheEntry<T>, country: Country) -> Bool {
        saved.language == nil
            || saved.language == SharedForecastStore.languageKey(country: country, language: language())
    }

    private func savedWarnings(regionID: Int, inAnyLanguage: Bool) async -> LoadedWarnings? {
        guard let saved = await cache?.loadWarningsDetailed(regionId: regionID), !saved.data.isEmpty,
              inAnyLanguage || isInCurrentLanguage(saved, country: Country.from(regionId: regionID))
        else { return nil }
        return LoadedWarnings(
            warnings: saved.data.sorted { $0.ValidFrom < $1.ValidFrom }, source: .cache, downloadedAt: saved.cachedAt)
    }

    func loadWarnings(_ request: WarningRequest, cachePolicy: WarningCachePolicy = .fallback) async throws
        -> LoadedWarnings
    {
        try Task.checkCancellation()
        let requestID = UUID()
        warningRequests[request.regionID] = requestID
        let started = now()
        let requestLanguage = language()
        let languageKey = SharedForecastStore.languageKey(regionID: request.regionID, language: requestLanguage)
        do {
            let warnings: [AvalancheWarningDetailed]
            switch Country.from(regionId: request.regionID) {
            case .norway:
                warnings = try await norway.loadWarningsDetailed(
                    lang: requestLanguage, regionId: request.regionID,
                    from: request.from, to: request.to)
            case .sweden:
                warnings = try await sweden.loadWarningsDetailed(
                    lang: requestLanguage, regionId: request.regionID, daysBefore: request.historyDays)
            case .iceland:
                warnings = try await iceland.loadWarningsDetailed(
                    lang: requestLanguage, regionId: request.regionID, from: request.from, to: request.to)
            }
            try Task.checkCancellation()
            if cachePolicy == .fallback, warningRequests[request.regionID] == requestID {
                await cache?.saveWarningsDetailed(warnings, regionId: request.regionID, language: languageKey)
            }
            if warningRequests[request.regionID] == requestID {
                await sharedForecasts?.save(ForecastSnapshot(
                    regionID: request.regionID, language: languageKey,
                    requestStartedAt: started, downloadedAt: now(), warnings: warnings.map(\.summary)))
            }
            return LoadedWarnings(
                warnings: warnings.sorted { $0.ValidFrom < $1.ValidFrom }, source: .network, downloadedAt: now())
        } catch {
            try error.rethrowCancellation()
            if cachePolicy == .fallback,
               let saved = await savedWarnings(regionID: request.regionID, inAnyLanguage: true)
            {
                try Task.checkCancellation()
                return saved
            }
            throw error
        }
    }

    /// Lightweight summaries for Siri and local-region lookup. Widgets use detailed
    /// warnings so emergency text survives conversion to their compact display model.
    func loadSummaries(_ request: WarningRequest) async throws -> [AvalancheWarningSimple] {
        let warnings: [AvalancheWarningSimple]
        switch Country.from(regionId: request.regionID) {
        case .norway:
            warnings = try await norway.loadWarnings(
                lang: language(), regionId: request.regionID,
                from: request.from, to: request.to)
        case .sweden:
            warnings = try await sweden.loadWarnings(
                lang: language(), regionId: request.regionID, daysBefore: max(1, request.historyDays))
        case .iceland:
            warnings = try await iceland.loadWarningsDetailed(
                lang: language(), regionId: request.regionID, from: request.from, to: request.to).map(\.summary)
        }
        try Task.checkCancellation()
        return warnings.sorted { $0.ValidFrom < $1.ValidFrom }
    }

    /// Uses detailed bulletins so emergency text survives, and never caches: an
    /// archive request must not replace the app's or widgets' current forecast.
    func loadWarnings(on date: Date, regionID: Int) async throws -> [AvalancheWarningSimple] {
        let warnings: [AvalancheWarningDetailed]
        switch Country.from(regionId: regionID) {
        case .norway:
            warnings = try await norway.loadWarningsDetailed(lang: language(), regionId: regionID, from: date, to: date)
        case .sweden:
            warnings = [try await sweden.loadWarningDetailed(lang: language(), regionId: regionID, date: date)]
        case .iceland:
            warnings = try await iceland.loadWarningsDetailed(lang: language(), regionId: regionID, from: date, to: date)
        }
        try Task.checkCancellation()
        return warnings.map(\.summary).sorted { $0.ValidFrom < $1.ValidFrom }
    }

    enum RepositoryError: Error { case unavailable }
}

extension Error {
    func rethrowCancellation() throws {
        try Task.checkCancellation()
        if self is CancellationError || (self as? URLError)?.code == .cancelled { throw CancellationError() }
    }
}
