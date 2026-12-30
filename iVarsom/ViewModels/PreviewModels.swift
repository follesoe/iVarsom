#if DEBUG
    import CoreLocation
    import Foundation

    @MainActor
    enum PreviewModels {
        private static var defaults: UserDefaults { UserDefaults(suiteName: "no.follesoe.iVarsom.previews")! }

        static func browser(regions: [RegionSummary] = testARegions) -> RegionBrowserModel {
            let favorites = FavoritesService(defaults: defaults, cloudStore: nil, migrateLegacyDefaults: false)
            regions.forEach { favorites.addFavorite($0.id) }
            return RegionBrowserModel(
                repository: PreviewRepository(regions: regions),
                locationManager: PreviewLocation(), favorites: favorites, countryPreferences: CountryPreferences(defaults: defaults))
        }

        static func reviewPrompt() -> ReviewPromptService { ReviewPromptService(defaults: defaults) }
    }

    private struct PreviewRepository: WarningRepositoryProviding {
        let regions: [RegionSummary]
        func savedRegions() async -> RegionCatalog { RegionCatalog() }
        func loadRegions(country: Country) async throws -> CountryRegions {
            CountryRegions(regions: country == .norway ? regions.map(startingToday) : [], downloadedAt: .current)
        }
        /// The fixtures are from 2022, and tiles only show a level that is in effect.
        private func startingToday(_ region: RegionSummary) -> RegionSummary {
            var region = region
            let calendar = ForecastSelection.calendar(regionID: region.id)
            for index in region.AvalancheWarningList.indices {
                let day = calendar.date(byAdding: .day, value: index, to: calendar.startOfDay(for: .current))!
                region.AvalancheWarningList[index].ValidFrom = day
                region.AvalancheWarningList[index].ValidTo = calendar.date(byAdding: .day, value: 1, to: day)!
            }
            return region
        }
        func savedWarnings(regionID: Int) async -> LoadedWarnings? { nil }
        func loadWarnings(_ request: WarningRequest, cachePolicy: WarningCachePolicy) async throws -> LoadedWarnings {
            let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
            return LoadedWarnings(
                warnings: warnings.filter { $0.RegionId == request.regionID }, source: .network, downloadedAt: .current)
        }
        func loadSummaries(_ request: WarningRequest) async throws -> [AvalancheWarningSimple] { [] }
        func loadWarnings(on date: Date, regionID: Int) async throws -> [AvalancheWarningSimple] { [] }
    }

    @MainActor
    private final class PreviewLocation: LocationProviding {
        var authorizationStatus: CLAuthorizationStatus? { .notDetermined }
        var isAuthorized: Bool { false }
        func checkAuthorization() async throws -> Bool { false }
        func requestPermission() async throws -> Bool { false }
        func updateLocation() async throws -> Location2D? { nil }
    }
#endif
