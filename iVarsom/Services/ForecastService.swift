import Foundation

enum ForecastError: Error, LocalizedError {
    case invalidRegion, locationRequired, locationUnavailable, outsideCoverage, unavailable, noForecast, noFavorites

    /// The `Localizable.strings` key of the description.
    var key: String {
        switch self {
        case .invalidRegion: "Region unavailable"
        case .locationRequired: "Location access required"
        case .locationUnavailable: "Location unavailable"
        case .outsideCoverage: "Your location is outside the forecast areas. Choose a region by name."
        case .unavailable: "Service unavailable"
        case .noForecast: "No forecast available for this day"
        case .noFavorites: "Add a favorite region in the app first."
        }
    }

    var errorDescription: String? { Bundle.main.localizedString(forKey: key, value: nil, table: nil) }
}

struct LoadedForecast: Sendable {
    let snapshot: ForecastSnapshot
    let isCached: Bool

    /// The forecast for a person in the part. The shared store keeps whole regions.
    func forecast(inPart partID: Int?) -> LoadedForecast {
        LoadedForecast(
            snapshot: ForecastSnapshot(
                regionID: snapshot.regionID, language: snapshot.language,
                requestStartedAt: snapshot.requestStartedAt, downloadedAt: snapshot.downloadedAt,
                warnings: snapshot.warnings.map { $0.forecast(inPart: partID) }),
            isCached: isCached)
    }
}

/// Shared by widgets and Shortcuts. Never falls back to a different region or
/// language, and leaves validity selection to the consumer.
actor ForecastService {
    private let repository: any WarningRepositoryProviding
    private let store: SharedForecastStore
    private let now: @Sendable () -> Date
    private let language: @Sendable () -> VarsomApiClient.Language

    init(repository: any WarningRepositoryProviding = WarningRepository(cache: nil),
         store: SharedForecastStore = SharedForecastStore(),
         now: @escaping @Sendable () -> Date = { Date.current },
         language: @escaping @Sendable () -> VarsomApiClient.Language = VarsomApiClient.currentLang) {
        self.repository = repository
        self.store = store
        self.now = now
        self.language = language
    }

    func load(regionID: Int, forceRefresh: Bool = false) async throws -> LoadedForecast {
        try Task.checkCancellation()
        guard RegionOption.regions.contains(where: { $0.id == regionID }) else {
            throw ForecastError.invalidRegion
        }
        let started = now()
        let key = SharedForecastStore.languageKey(regionID: regionID, language: language())
        if !forceRefresh, let snapshot = await store.load(regionID: regionID, language: key, now: started),
           started < ForecastRefreshPolicy.nextRefresh(warnings: snapshot.warnings, downloadedAt: snapshot.downloadedAt) {
            try Task.checkCancellation()
            return LoadedForecast(snapshot: snapshot, isCached: false)
        }
        do {
            let request = WarningRequest(regionID: regionID, date: started, daysBefore: 3, daysAfter: 2)
            let loaded = try await repository.loadWarnings(request, cachePolicy: .networkOnly)
            try Task.checkCancellation()
            let snapshot = ForecastSnapshot(regionID: regionID, language: key, requestStartedAt: started,
                downloadedAt: now(), warnings: loaded.warnings.map(\.summary))
            let accepted = await store.save(snapshot)
            return LoadedForecast(snapshot: accepted, isCached: false)
        } catch {
            try error.rethrowCancellation()
            if let snapshot = await store.load(regionID: regionID, language: key, now: now()) {
                try Task.checkCancellation()
                return LoadedForecast(snapshot: snapshot, isCached: true)
            }
            throw ForecastError.unavailable
        }
    }
}

enum ForecastRegionResolver {
    @MainActor
    static func resolve(_ regionID: Int) async throws -> ForecastLocation {
        guard regionID == RegionOption.currentPositionOption.id else { return try namedRegion(regionID) }
        let manager = LocationManager()
        guard try await manager.checkWidgetAuthorization() else { throw ForecastError.locationRequired }
        guard let location = try? await manager.updateLocation(),
              let nearest = RegionGeoData.load()?.nearestLocation(at: location) else {
            try Task.checkCancellation()
            throw ForecastError.locationUnavailable
        }
        return nearest
    }

    private static func namedRegion(_ id: Int) throws -> ForecastLocation {
        guard RegionOption.regions.contains(where: { $0.id == id }) else { throw ForecastError.invalidRegion }
        return ForecastLocation(regionID: id)
    }

    /// Only an explicit foreground open can ask for permission. A voice request
    /// for "here" must resolve inside coverage, even when another region is nearby.
    @MainActor
    static func resolveForIntent(_ regionID: Int, openingApp: Bool = false) async throws -> ForecastLocation {
        guard regionID == RegionOption.currentPositionOption.id else { return try namedRegion(regionID) }
        return try await localRegion(using: LocationManager(), openingApp: openingApp)
    }

    @MainActor
    static func localRegion(using manager: any LocationProviding, openingApp: Bool) async throws -> ForecastLocation {
        let authorized = try await (openingApp ? manager.requestPermission() : manager.checkAuthorization())
        guard authorized else { throw ForecastError.locationRequired }
        guard let location = try? await manager.updateLocation(), let data = RegionGeoData.load() else {
            try Task.checkCancellation()
            throw ForecastError.locationUnavailable
        }
        guard let containing = data.containingLocation(at: location) else { throw ForecastError.outsideCoverage }
        return containing
    }
}
