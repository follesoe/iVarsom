import Foundation
import Observation

@Observable
@MainActor
final class RegionBrowserModel {
    private(set) var state: LoadState<RegionCatalog> = .idle
    var searchTerm = ""
    var selectedRegionID: Int? {
        didSet {
            chosenPartID = nil
            detail.selectRegion(selectedRegionID)
        }
    }
    /// The part of the selected region that was chosen on the map.
    private var chosenPartID: Int?
    let detail: WarningDetailModel
    let location: RegionLocationModel
    let favorites: FavoritesService
    let countryPreferences: CountryPreferences
    private let repository: any WarningRepositoryProviding
    private let now: () -> Date
    @ObservationIgnored private var requestID = UUID()
    @ObservationIgnored private var navigationID = UUID()
    @ObservationIgnored private var lastRefresh: Date?

    init(
        repository: any WarningRepositoryProviding = WarningRepository.live(),
        locationManager: any LocationProviding = LocationManager(),
        favorites: FavoritesService = FavoritesService(),
        countryPreferences: CountryPreferences = .shared,
        now: @escaping () -> Date = { Date.current }
    ) {
        self.repository = repository
        self.favorites = favorites
        self.countryPreferences = countryPreferences
        self.now = now
        detail = WarningDetailModel(repository: repository, now: now)
        location = RegionLocationModel(manager: locationManager, repository: repository, now: now)
    }

    var regions: [RegionSummary] { state.value?.norway ?? [] }
    var swedenRegions: [RegionSummary] { state.value?.sweden ?? [] }
    var icelandRegions: [RegionSummary] { state.value?.iceland ?? [] }
    var allRegions: [RegionSummary] { state.value?.allRegions ?? [] }
    var visibleRegions: [RegionSummary] {
        allRegions.filter { countryPreferences.selected.contains(Country.from(regionId: $0.id)) }
    }
    var visibleCountries: [Country] {
        let native = Country.allCases.first { $0.languageCode == Locale.current.language.languageCode?.identifier }
        return Country.allCases.filter(countryPreferences.selected.contains)
            .sorted { $0 == native && $1 != native }
    }
    var siriExampleRegion: String {
        // The local favorite can be in a hidden country, outside Siri's named choices.
        if let favorite = favoriteRegions.first(where: { countryPreferences.selected.contains(Country.from(regionId: $0.id)) }) {
            return favorite.Name
        }
        switch visibleCountries.first {
        case .iceland: return "Tröllaskagi"
        case .sweden: return "Abisko"
        case .norway, nil: return "Lyngen"
        }
    }
    var attributionCountries: [Country] {
        let localCountry = location.region.map { Country.from(regionId: $0.id) }
        return Country.allCases.filter { countryPreferences.selected.contains($0) || $0 == localCountry }
    }
    func filteredRegions(in country: Country) -> [RegionSummary] {
        visibleRegions.filter { Country.from(regionId: $0.id) == country && matchesSearch($0) }
    }
    var selectedRegion: RegionSummary? {
        selectedRegionID.flatMap(region)
    }

    /// The part of the selected region that the person is in.
    var localPartID: Int? {
        guard let local = location.forecastLocation, local.regionID == selectedRegionID else { return nil }
        return local.partID
    }
    /// The part to show first when the selected region is split.
    var firstPartID: Int? { chosenPartID ?? localPartID }

    func select(_ area: ForecastMapArea) {
        selectedRegionID = area.region.id
        chosenPartID = area.part?.id
    }

    private func region(id: Int) -> RegionSummary? {
        if let region = allRegions.first(where: { $0.id == id }) { return region }
        if let region = location.region, region.id == id { return region }
        // A deep link can open before (or without) a successful catalog download.
        // Resolve metadata afresh so the live catalog takes over when it arrives.
        guard let option = RegionOption.regions.first(where: { $0.id == id }) else { return nil }
        return RegionSummary(Id: id, Name: option.name, TypeName: "A", AvalancheWarningList: [])
    }
    var filteredRegions: [RegionSummary] { filteredRegions(in: .norway) }
    var filteredSwedenRegions: [RegionSummary] { filteredRegions(in: .sweden) }
    var favoriteRegions: [RegionSummary] {
        let usesLocalRegion = favorites.ids.contains(RegionOption.currentPositionOption.id)
        var result = visibleRegions.filter {
            matchesSearch($0) && favorites.ids.contains($0.id) && !(usesLocalRegion && $0.id == location.region?.id)
        }
        if usesLocalRegion, let localRegion = location.region, matchesSearch(localRegion) {
            result.insert(localRegion, at: 0)
        }
        return result
    }

    var isSelectedRegionFavorite: Bool {
        selectedRegionID.map(favorites.ids.contains) ?? false
    }

    func toggleSelectedRegionFavorite() {
        guard let id = selectedRegionID else { return }
        if favorites.ids.contains(id) { favorites.removeFavorite(id) } else { favorites.addFavorite(id) }
    }

    func removeFavorite(id: Int) {
        if favorites.ids.contains(id) {
            favorites.removeFavorite(id)
        } else if id == location.region?.id {
            favorites.removeFavorite(RegionOption.currentPositionOption.id)
        }
    }

    func needsRefresh() -> Bool {
        guard let lastRefresh else { return true }
        let date = now()
        let forecasts = allRegions.flatMap(\.AvalancheWarningList)
        return !Calendar.current.isDate(date, inSameDayAs: lastRefresh)
            || date >= ForecastRefreshPolicy.nextRefresh(warnings: forecasts, downloadedAt: lastRefresh)
            || date < lastRefresh
    }

    func refreshOnActivation() async {
        if needsRefresh() {
            // Loading the catalog also refreshes the local region.
            await loadRegions()
        } else {
            // Location and permission can change while the catalog is still fresh.
            await location.refresh(regions: allRegions)
        }
    }

    func loadRegions() async {
        let request = UUID()
        requestID = request
        let previous = state.value
        state = .loading(previous: previous)
        defer {
            if requestID == request, state.phase == .loading {
                state = previous.map { .loaded($0) } ?? .idle
            }
        }
        do {
            let catalog = try await repository.loadRegions()
            try Task.checkCancellation()
            guard requestID == request else { return }
            state = .loaded(catalog)
            if catalog.isEntirelyFresh { lastRefresh = now() }
            await location.refresh(regions: catalog.allRegions)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), requestID == request else { return }
            state = .failed
        }
    }

    func selectRegion(id: Int) async {
        let request = UUID()
        navigationID = request
        do {
            let resolvedID = id == RegionOption.currentPositionOption.id
                ? try await location.regionIDForNavigation() : id
            guard !Task.isCancelled, navigationID == request, region(id: resolvedID) != nil else { return }
            selectedRegionID = resolvedID
        } catch { /* Keep the current selection when location is unavailable. */ }
    }

    private func matchesSearch(_ region: RegionSummary) -> Bool {
        searchTerm.isEmpty || region.Name.localizedCaseInsensitiveContains(searchTerm)
    }
}
