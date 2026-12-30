import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class RegionBrowserModel {
    private(set) var state: LoadState<RegionCatalog> = .idle
    var searchTerm = ""
    var selectedRegionID: Int? {
        didSet {
            chosenPartID = nil
            detail.selectRegion(selectedRegionID, overview: selectedRegionID.flatMap(overview))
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

    /// The listed forecasts for a region, with where they came from.
    private func overview(id: Int) -> RegionOverview? {
        for loaded in (state.value?.countries ?? [:]).values {
            guard let region = loaded.regions.first(where: { $0.id == id }) else { continue }
            return RegionOverview(
                warnings: region.AvalancheWarningList, source: loaded.source, downloadedAt: loaded.downloadedAt)
        }
        return nil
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
    /// The favorites in the person's own order, starting with the local region if
    /// their position is one.
    var favoriteRegions: [RegionSummary] {
        let usesLocalRegion = favorites.ids.contains(RegionOption.currentPositionOption.id)
        let regions = Dictionary(visibleRegions.map { ($0.id, $0) }) { first, _ in first }
        var result = favorites.ids.compactMap { regions[$0] }.filter {
            matchesSearch($0) && !(usesLocalRegion && $0.id == location.region?.id)
        }
        if usesLocalRegion, let localRegion = location.region, matchesSearch(localRegion) {
            result.insert(localRegion, at: 0)
        }
        return result
    }

    /// The favorites below the local region's tile, which stands for them if it is
    /// one itself.
    var favoriteTiles: [RegionSummary] { favoriteRegions.filter { $0.id != location.region?.id } }

    func moveFavoriteTiles(from source: IndexSet, to destination: Int) {
        var order = favoriteTiles.map(\.id)
        order.move(fromOffsets: source, toOffset: destination)
        favorites.reorder(order)
    }

    func isFavorite(_ id: Int) -> Bool { favorites.ids.contains(id) }

    func toggleFavorite(_ id: Int) {
        if isFavorite(id) { favorites.removeFavorite(id) } else { favorites.addFavorite(id) }
    }

    var isSelectedRegionFavorite: Bool { selectedRegionID.map(isFavorite) ?? false }

    func toggleSelectedRegionFavorite() { selectedRegionID.map(toggleFavorite) }

    /// Whether the local region is a favorite, by its name or as the current position.
    var isLocalRegionFavorite: Bool {
        location.region.map { isFavorite($0.id) || isFavorite(RegionOption.currentPositionOption.id) } ?? false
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

    /// Moves the list and the open forecast page to the day that has just begun.
    func refreshForNewDay() async {
        async let page: Void = detail.load()
        await refreshOnActivation()
        await page
    }

    /// Fills the first screen with what the device already knows. Doesn't wait for
    /// the scene to become active, which happens after the launch animation.
    func prepareForActivation() async {
        async let authorization: Void = location.readAuthorization()
        await showSavedRegions()
        await authorization
    }

    /// Shows the saved regions if there is nothing to show yet.
    private func showSavedRegions() async {
        guard state.value == nil else { return }
        let saved = await repository.savedRegions()
        guard !Task.isCancelled, state.value == nil, !saved.allRegions.isEmpty else { return }
        state = .loading(previous: saved)
    }

    /// Shows the saved regions at once and then each country as it arrives.
    func loadRegions() async {
        let request = UUID()
        requestID = request
        state = .loading(previous: state.value?.withoutExpiredDays(at: now()))
        defer {
            if requestID == request, state.phase == .loading {
                state = state.value.map { .loaded($0) } ?? .idle
            }
        }
        await showSavedRegions()
        guard !Task.isCancelled, requestID == request else { return }
        // Finding the person's position doesn't have to wait for the download when
        // their region is already listed.
        let known = allRegions
        location.update(regions: known)
        async let located: Void = refreshLocation(ifListed: known)
        do {
            let catalog = try await repository.loadRegions(replacing: state.value ?? RegionCatalog()) { catalog in
                guard requestID == request else { return }
                state = .loading(previous: catalog)
                location.update(regions: catalog.allRegions)
                if let overview = selectedRegionID.flatMap(overview) { detail.update(overview: overview) }
            }
            guard requestID == request else { return }
            state = .loaded(catalog)
            if catalog.isEntirelyFresh { lastRefresh = now() }
            if known.isEmpty {
                await location.refresh(regions: catalog.allRegions)
            } else {
                await located
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), requestID == request else { return }
            state = .failed
            // No list to wait for: the search for the person's region still has to end.
            if known.isEmpty { await location.refresh(regions: []) }
        }
    }

    private func refreshLocation(ifListed regions: [RegionSummary]) async {
        if !regions.isEmpty { await location.refresh(regions: regions) }
    }

    /// Whether a country is listed. Others can arrive before it.
    func phase(of country: Country) -> LoadPhase {
        if state.value?.countries[country] != nil { return .loaded }
        switch state.phase {
        case .idle, .loading: return .loading
        case .loaded, .failed: return .failed
        }
    }

    /// When the forecasts for these regions were downloaded, if any are saved ones.
    func savedAt(_ regions: [RegionSummary]) -> Date? {
        // A local region outside the list has a forecast of its own.
        let ids = Set(regions.map(\.id))
        return state.value?.countries.values
            .filter { $0.source == .cache && $0.regions.contains { ids.contains($0.id) } }
            .map(\.downloadedAt).min()
    }

    func selectRegion(id: Int) async {
        let request = UUID()
        navigationID = request
        do {
            let resolvedID = id == RegionOption.currentPositionOption.id
                ? try await location.regionIDForNavigation() : id
            guard !Task.isCancelled, navigationID == request, region(id: resolvedID) != nil else { return }
            selectedRegionID = resolvedID
            // Also when the region is open already, on a day chosen on the map.
            detail.selectDay(daysFromNow: 0)
        } catch { /* Keep the current selection when location is unavailable. */ }
    }

    private func matchesSearch(_ region: RegionSummary) -> Bool {
        searchTerm.isEmpty || region.Name.localizedCaseInsensitiveContains(searchTerm)
    }
}
