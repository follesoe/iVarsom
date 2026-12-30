import CoreLocation
import Foundation
import Observation
import Synchronization
import Testing

@testable import Skredvarsel

@MainActor
struct RegionBrowserModelTests {
    private let preferences = TestPreferences()
    private let directory = TemporaryDirectory()
    private let norway = StubNorwayClient()
    private let sweden = StubSwedenClient()
    private let iceland = StubIcelandClient()
    private let location = StubLocation()

    private func model(now: @escaping () -> Date = { Fixtures.date }) -> RegionBrowserModel {
        RegionBrowserModel(
            repository: WarningRepository(
                norway: norway, sweden: sweden, iceland: iceland,
                cache: CacheService(directory: directory.url), now: { Fixtures.date }),
            locationManager: location, favorites: preferences.favorites(), countryPreferences: CountryPreferences(defaults: preferences.defaults), now: now)
    }

    @Test("The detail column and the map's forecast sheet share one favorite toggle")
    func togglesSelectedRegionFavorite() {
        let vm = model()
        vm.toggleSelectedRegionFavorite()  // No selection: no change.
        #expect(vm.favorites.ids.isEmpty)
        vm.selectedRegionID = 3003
        #expect(!vm.isSelectedRegionFavorite)
        vm.toggleSelectedRegionFavorite()
        #expect(vm.isSelectedRegionFavorite)
        #expect(vm.favorites.ids.contains(3003))
        vm.toggleSelectedRegionFavorite()
        #expect(!vm.isSelectedRegionFavorite)
    }

    @Test("Cold-launch fixed-region navigation does not wait for or compete with a catalog refresh")
    func navigationDuringCatalogLoad() async {
        let gate = WarningGate()
        norway.onLoadRegions = {
            try await gate.load().map { Fixtures.region($0.RegionId, name: "Refreshed name") }
        }
        let vm = model()
        let activation = Task { await vm.refreshOnActivation() }
        await gate.waitUntilStarted()
        await vm.selectRegion(id: 3003)
        #expect(vm.selectedRegion?.id == 3003)
        #expect(vm.detail.regionID == 3003)
        #expect(norway.regionRequests == 1)
        gate.finish(.success([Fixtures.warning()]))
        await activation.value
        #expect(vm.selectedRegion?.Name == "Refreshed name")
    }

    @Test("Local navigation owns its result even when activation starts another location request",
          arguments: ["complete", "cancel", "newTarget"])
    func concurrentLocalNavigation(outcome: String) async {
        let (events, started) = AsyncStream<Void>.makeStream()
        var pending: [CheckedContinuation<Location2D?, Never>] = []
        location.isAuthorized = true
        location.onUpdateLocation = {
            await withCheckedContinuation {
                pending.append($0)
                started.yield(())
            }
        }
        let vm = model()
        let navigation = Task { await vm.selectRegion(id: RegionOption.currentPositionOption.id) }
        var iterator = events.makeAsyncIterator()
        await iterator.next()
        let activation = Task { await vm.refreshOnActivation() }
        await iterator.next()
        if outcome == "cancel" { navigation.cancel() }
        if outcome == "newTarget" { await vm.selectRegion(id: 100001) }
        pending[0].resume(returning: Location2D(latitude: 78.22, longitude: 15.65))
        await navigation.value
        let expected: Int? = outcome == "cancel" ? nil : (outcome == "newTarget" ? 100001 : 3003)
        #expect(vm.selectedRegion?.id == expected)
        #expect(vm.location.region == nil) // Presentation request is still waiting.
        pending[1].resume(returning: Location2D(latitude: 69.65, longitude: 18.96))
        await activation.value
        #expect(vm.location.region?.id == 3011)
        #expect(vm.selectedRegion?.id == expected)
    }

    @Test("A region opens with the level from the list, marked as saved if the list is")
    func selectionShowsListedLevel() async {
        norway.regions = .success([Fixtures.region(3003, days: [0, 1], danger: .level4)])
        let vm = model()
        await vm.loadRegions()
        await vm.selectRegion(id: 3003)
        #expect(vm.detail.selectedWarning?.DangerLevel == .level4)
        #expect(vm.detail.isOverview)
        #expect(vm.detail.savedAt == nil)
        norway.regions = .failure(TestFailure.offline)
        await vm.loadRegions()
        vm.selectedRegionID = nil
        await vm.selectRegion(id: 3003)
        #expect(vm.detail.selectedWarning?.DangerLevel == .level4)
        #expect(vm.detail.savedAt != nil)
    }

    @Test("Opening a region again shows today, whatever day was chosen on the map")
    func openingAgainShowsToday() async {
        var region = Fixtures.region(3003, days: [0, 1], danger: .level3)
        region.AvalancheWarningList[1].RegId += 1
        norway.regions = .success([region])
        let vm = model()
        await vm.loadRegions()
        await vm.selectRegion(id: 3003)
        vm.detail.selectDay(daysFromNow: 1)
        #expect(vm.detail.selectedWarning?.ValidFrom == Fixtures.date.addingTimeInterval(86400))
        await vm.selectRegion(id: 3003)
        #expect(vm.detail.selectedWarning?.ValidFrom == Fixtures.date)
    }

    @Test("Favorites keep the person's order, and moving one leaves the hidden ones in place")
    func favoriteTilesCanBeReordered() async {
        norway.regions = .success([3003, 3006, 3011].map { Fixtures.region($0) })
        let vm = model()
        await vm.loadRegions()
        for id in [3011, 100001, 3003, 3006] { vm.favorites.addFavorite(id) }
        #expect(vm.favoriteTiles.map(\.id) == [3011, 100001, 3003, 3006])
        vm.countryPreferences.set(.sweden, enabled: false)
        #expect(vm.favoriteTiles.map(\.id) == [3011, 3003, 3006])
        vm.moveFavoriteTiles(from: [2], to: 0)
        #expect(vm.favoriteTiles.map(\.id) == [3006, 3011, 3003])
        #expect(vm.favorites.ids == [3006, 100001, 3011, 3003])
        vm.toggleFavorite(3011)
        #expect(vm.favoriteTiles.map(\.id) == [3006, 3003])
    }

    @Test("The local region has one tile, also when it is a favorite")
    func localRegionHasOneTile() async throws {
        norway.regions = .success([3003, 3011].map { Fixtures.region($0) })
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 63.42, longitude: 10.42)
        let vm = model()
        await vm.loadRegions()
        await vm.location.refresh(regions: vm.allRegions, requestPermission: false)
        let local = try #require(vm.location.region?.id)
        vm.favorites.addFavorite(3003)
        vm.favorites.addFavorite(local)
        #expect(!vm.favoriteTiles.map(\.id).contains(local))
        #expect(vm.isFavorite(local))
    }

    @Test("The local row can be removed as a favorite, by name or as the current position", arguments: [true, false])
    func localFavoriteCanBeRemoved(byName: Bool) async throws {
        norway.regions = .success([3003, 3011].map { Fixtures.region($0) })
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.location.region?.id == 3003)
        #expect(!vm.isLocalRegionFavorite)
        vm.favorites.addFavorite(3011)
        vm.favorites.addFavorite(byName ? 3003 : RegionOption.currentPositionOption.id)
        #expect(vm.isLocalRegionFavorite)
        vm.removeFavorite(id: 3003)
        #expect(!vm.isLocalRegionFavorite)
        #expect(vm.favorites.ids == [3011])
    }

    @Test("Offline catalogs and unknown deep links cannot discard a known selection")
    func offlineNavigation() async {
        norway.regions = .failure(TestFailure.offline)
        sweden.regions = .failure(TestFailure.offline)
        iceland.regions = .failure(TestFailure.offline)
        let vm = model()
        await vm.loadRegions()
        await vm.selectRegion(id: 3003)
        #expect(vm.selectedRegion?.id == 3003)
        await vm.selectRegion(id: -999)
        #expect(vm.selectedRegion?.id == 3003)
        await vm.selectRegion(id: RegionOption.currentPositionOption.id)
        #expect(vm.selectedRegion?.id == 3003)
        #expect(location.locationRequests == 0)
    }

    @Test("Saved regions show at once, marked with their age and without days that have passed")
    func savedRegionsShowWhileLoading() async {
        let savedAt = Fixtures.date.addingTimeInterval(-20 * 3600)
        let cache = CacheService(directory: directory.url)
        await cache.saveRegions([Fixtures.region(days: [-1, 0, 1], danger: .level2)], country: .norway, downloadedAt: savedAt)
        let gate = WarningGate()
        norway.onLoadRegions = {
            _ = try await gate.load()
            return [Fixtures.region(days: [0, 1, 2], danger: .level4)]
        }
        let vm = model()
        let loading = Task { await vm.loadRegions() }
        await gate.waitUntilStarted()
        #expect(vm.state.phase == .loading)
        #expect(vm.regions.first?.AvalancheWarningList.map(\.ValidFrom) == [Fixtures.date, Fixtures.date.addingTimeInterval(86400)])
        #expect(vm.regions.first?.AvalancheWarningList.first?.DangerLevel == .level2)
        #expect(vm.savedAt(vm.regions) == savedAt)

        gate.finish(.success([]))
        await loading.value
        #expect(vm.state.phase == .loaded)
        #expect(vm.regions.first?.AvalancheWarningList.map(\.DangerLevel) == [.level4, .level4, .level4])
        #expect(vm.savedAt(vm.regions) == nil)
    }

    @Test("Saved regions can show before the app is active, without a download, and the first activation still loads")
    func savedRegionsShowBeforeActivation() async {
        let savedAt = Fixtures.date.addingTimeInterval(-3600)
        await CacheService(directory: directory.url)
            .saveRegions([Fixtures.region(days: [0], danger: .level2)], country: .norway, downloadedAt: savedAt)
        var downloads = 0
        norway.onLoadRegions = {
            downloads += 1
            return [Fixtures.region(days: [0], danger: .level4)]
        }
        let vm = model()
        await vm.prepareForActivation()
        #expect(downloads == 0)
        #expect(vm.savedAt(vm.regions) == savedAt)
        #expect(vm.needsRefresh())

        await vm.refreshOnActivation()
        #expect(downloads == 1)
        await vm.prepareForActivation()  // Never replaces what is already shown.
        #expect(vm.regions.first?.AvalancheWarningList.first?.DangerLevel == .level4)
        #expect(vm.savedAt(vm.regions) == nil)
    }

    @Test("With permission given, the local row waits for a position from the start", arguments: [false, true])
    func localRowBeforeFirstPosition(isAuthorized: Bool) async {
        location.authorizationStatus = nil  // Core Location reports it after a moment.
        let vm = model()
        location.isAuthorized = isAuthorized
        await vm.prepareForActivation()
        #expect(vm.location.isFindingLocation == isAuthorized)
        #expect(location.permissionRequests == 0)
        await vm.refreshOnActivation()  // The stub has no position to give.
        #expect(!vm.location.isFindingLocation)
    }

    @Test("A region outside the saved list is not marked with that list's age")
    func savedMarkBelongsToListedRegions() async {
        let savedAt = Fixtures.date.addingTimeInterval(-3600)
        await CacheService(directory: directory.url)
            .saveRegions([Fixtures.region(days: [0], danger: .level2)], country: .norway, downloadedAt: savedAt)
        let vm = model()
        await vm.prepareForActivation()
        #expect(vm.savedAt([Fixtures.region(3003)]) == savedAt)
        #expect(vm.savedAt([Fixtures.region(3017)]) == nil)
    }

    @Test("Saved regions stay, still marked, when the download fails or is cancelled", arguments: [false, true])
    func savedRegionsSurvive(cancelled: Bool) async {
        let savedAt = Fixtures.date.addingTimeInterval(-3600)
        await CacheService(directory: directory.url)
            .saveRegions([Fixtures.region(days: [0], danger: .level2)], country: .norway, downloadedAt: savedAt)
        let gate = WarningGate()
        norway.onLoadRegions = {
            _ = try await gate.load()
            return []
        }
        let vm = model()
        let loading = Task { await vm.loadRegions() }
        await gate.waitUntilStarted()
        if cancelled { loading.cancel() }
        gate.finish(.failure(cancelled ? URLError(.cancelled) : TestFailure.offline))
        await loading.value
        #expect(vm.state.phase == .loaded)
        #expect(vm.regions.first?.AvalancheWarningList.first?.DangerLevel == .level2)
        #expect(vm.savedAt(vm.regions) == savedAt)
        #expect(vm.needsRefresh())
    }

    @Test("A slow provider doesn't hold back the other countries")
    func countriesShowAsTheyArrive() async {
        iceland.regions = .success([Fixtures.region(200002)])
        let gate = WarningGate()
        sweden.onLoadRegions = { try await gate.load().map { Fixtures.region($0.RegionId) } }
        let vm = model()
        #expect(vm.phase(of: .norway) == .loading)
        let loading = Task { await vm.loadRegions() }
        #expect(await eventually { !vm.regions.isEmpty && !vm.icelandRegions.isEmpty })
        #expect(vm.state.phase == .loading)
        #expect(vm.phase(of: .norway) == .loaded)
        #expect(vm.phase(of: .sweden) == .loading)
        #expect(vm.swedenRegions.isEmpty)
        gate.finish(.success([Fixtures.warning(100001)]))
        await loading.value
        #expect(vm.swedenRegions.map(\.id) == [100001])
        #expect(!vm.needsRefresh())
    }

    @Test func countryThatFailsWithNothingSavedIsUnavailable() async {
        sweden.regions = .failure(TestFailure.offline)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.phase(of: .norway) == .loaded)
        #expect(vm.phase(of: .sweden) == .failed)
    }

    @Test("The search for the local region ends, also when no country can load")
    func locationSearchEndsWithoutRegions() async {
        norway.regions = .failure(TestFailure.offline)
        sweden.regions = .failure(TestFailure.offline)
        iceland.regions = .failure(TestFailure.offline)
        location.isAuthorized = true
        let vm = model()
        #expect(vm.location.isFindingLocation)
        await vm.loadRegions()
        #expect(vm.state.phase == .failed)
        #expect(!vm.location.isFindingLocation)
        #expect(location.permissionRequests == 0)
    }

    @Test("The local region uses the saved list at once and then the new forecast")
    func localRegionFollowsTheList() async {
        await CacheService(directory: directory.url)
            .saveRegions([Fixtures.region(days: [0], danger: .level2)], country: .norway)
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        let gate = WarningGate()
        norway.onLoadRegions = {
            _ = try await gate.load()
            return [Fixtures.region(days: [0], danger: .level4)]
        }
        let vm = model()
        let loading = Task { await vm.loadRegions() }
        #expect(await eventually { vm.location.region != nil })
        #expect(vm.location.region?.AvalancheWarningList.first?.DangerLevel == .level2)
        gate.finish(.success([]))
        await loading.value
        #expect(vm.location.region?.AvalancheWarningList.first?.DangerLevel == .level4)
        #expect(location.locationRequests == 1)
        #expect(norway.summaryRegionID == nil)
    }

    @Test("Without the Swedish list, the local region starts today although the answer starts yesterday")
    func unlistedLocalRegionStartsToday() async {
        sweden.regions = .failure(TestFailure.offline)
        sweden.summaries = { id in
            [(-1, DangerLevel.level2), (0, .level4), (1, .level3)].map { day, level in
                Fixtures.warning(id, date: Fixtures.date.addingTimeInterval(Double(day) * 86400), danger: level).summary
            }
        }
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 67.9, longitude: 18.5)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.location.region.map { Country.from(regionId: $0.id) } == .sweden)
        #expect(vm.location.region?.AvalancheWarningList.map(\.DangerLevel) == [.level4, .level3])
    }

    @Test("A tile shows the level in effect now, also when the list starts with a day that has passed", arguments: [
        (0, DangerLevel.level2, [DangerLevel.level4, .level3]), (1, .level4, [.level3]), (2, .level3, []),
        (3, nil, []), (-1, nil, [.level2, .level4]),
    ] as [(Int, DangerLevel?, [DangerLevel])])
    func tileShowsTheLevelInEffect(day: Int, level: DangerLevel?, later: [DangerLevel]) {
        var region = Fixtures.region(days: [0, 1, 2], danger: .level2)
        region.AvalancheWarningList[1].DangerLevel = .level4
        region.AvalancheWarningList[2].DangerLevel = .level3
        let now = Fixtures.date.addingTimeInterval(Double(day) * 86400 + 60)
        let tile = RegionTile(region: region, kind: .favorite, now: now)
        #expect(tile.today?.DangerLevel == level)
        #expect(tile.laterDays.map(\.DangerLevel) == later)
    }

    @Test("An open page follows the list when a newer one arrives")
    func openPageFollowsTheList() async {
        await CacheService(directory: directory.url).saveRegions(
            [Fixtures.region(days: [0], danger: .level3)], country: .norway,
            downloadedAt: Fixtures.date.addingTimeInterval(-3600))
        norway.detailed = { _ in throw TestFailure.offline }
        norway.regions = .success([Fixtures.region(days: [0], danger: .level4)])
        let vm = model()
        await vm.prepareForActivation()
        await vm.selectRegion(id: 3003)
        await vm.detail.load()
        #expect(vm.detail.selectedWarning?.DangerLevel == .level3)
        await vm.loadRegions()
        #expect(vm.detail.selectedWarning?.DangerLevel == .level4)
        await vm.detail.load()
        #expect(vm.detail.selectedWarning?.DangerLevel == .level4)
    }

    @Test("At midnight, an open page moves to the new day with the list", arguments: [false, true])
    func openPageMovesToTheNewDay(pickedEarlierDay: Bool) async {
        var date = Fixtures.date.addingTimeInterval(43_200)
        let days = [-1.0, 0, 1].map { offset in
            var warning = Fixtures.warning(
                3003, date: Fixtures.date.addingTimeInterval(offset * 86400), danger: offset == 1 ? .level4 : .level2)
            warning.RegId = 10 + Int(offset)
            warning.PublishTime = Fixtures.date.addingTimeInterval(-86400)
            return warning
        }
        norway.regions = .success([Fixtures.region(days: [0, 1], danger: .level2)])
        norway.detailed = { _ in days }
        let vm = model(now: { date })
        await vm.refreshOnActivation()
        vm.selectedRegionID = 3003
        await vm.detail.load()
        #expect(vm.detail.selectedWarning?.RegId == 10)
        if pickedEarlierDay { vm.detail.selectedWarningID = 9 }

        date += 86400
        await vm.refreshForNewDay()
        #expect(vm.detail.selectedWarning?.RegId == 11)
        #expect(vm.detail.selectedWarning?.DangerLevel == .level4)
        #expect(norway.regionRequests == 2)
    }

    @Test func norwayFailureDoesNotDiscardSweden() async {
        norway.regions = .failure(TestFailure.offline)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.state.phase == .loaded)
        #expect(vm.regions.isEmpty)
        #expect(vm.swedenRegions.map(\.id) == [100001])
        #expect(vm.needsRefresh())
    }

    @Test func swedenFailureDoesNotDiscardNorway() async {
        sweden.regions = .failure(TestFailure.offline)
        iceland.regions = .failure(TestFailure.offline)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.state.phase == .loaded)
        #expect(vm.regions.map(\.id) == [3003])
        #expect(vm.swedenRegions.isEmpty)
    }

    @Test func filtersBRegionsAndSearchesBothCountries() async {
        var bRegion = Fixtures.region(3006)
        bRegion.TypeName = "B"
        norway.regions = .success([Fixtures.region(name: "Tromsø"), bRegion])
        sweden.regions = .success([Fixtures.region(100001, name: "Abisko")])
        let vm = model()
        await vm.loadRegions()
        #expect(vm.regions.count == 1)
        vm.searchTerm = "TROMSØ"
        #expect(vm.filteredRegions.count == 1)
        #expect(vm.filteredSwedenRegions.isEmpty)
        vm.searchTerm = "abisko"
        #expect(vm.filteredSwedenRegions.count == 1)
    }

    @Test func failedNetworkFallsBackPerCountry() async {
        let cache = CacheService(directory: directory.url)
        await cache.saveRegions([Fixtures.region(100001)], country: .sweden)
        norway.regions = .failure(TestFailure.offline)
        sweden.regions = .failure(TestFailure.offline)
        iceland.regions = .failure(TestFailure.offline)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.state.phase == .loaded)
        #expect(vm.swedenRegions.count == 1)
    }

    @Test func failuresWithoutCacheAreReported() async {
        norway.regions = .failure(TestFailure.offline)
        sweden.regions = .failure(TestFailure.offline)
        iceland.regions = .failure(TestFailure.offline)
        let vm = model()
        await vm.loadRegions()
        #expect(vm.state.phase == .failed)
    }

    @Test func refreshesOnDayChangeEvenWithinCacheWindow() async {
        var date = Calendar.current.startOfDay(for: Fixtures.date).addingTimeInterval(86340)
        let vm = model(now: { date })
        await vm.loadRegions()
        #expect(!vm.needsRefresh())
        date = date.addingTimeInterval(120)
        #expect(vm.needsRefresh())
    }

    @Test func deniedLocationDoesNotRequestCoordinates() async {
        let vm = model()
        await vm.location.refresh(regions: vm.allRegions, requestPermission: true)
        #expect(location.locationRequests == 0)
        #expect(!vm.location.isAuthorized)
        #expect(location.permissionRequests == 1)
    }

    @Test("The location row can distinguish undecided, denied and restricted permission",
          arguments: [CLAuthorizationStatus.notDetermined, .denied, .restricted])
    func preservesLocationPermissionState(status: CLAuthorizationStatus) async {
        let vm = model()
        location.authorizationStatus = status
        await vm.location.refresh(regions: [])
        #expect(vm.location.authorizationStatus == status)
        #expect(!vm.location.isAuthorized)
        #expect(!vm.location.isRefreshing)
        #expect(location.permissionRequests == 0)
        #expect(location.locationRequests == 0)
    }

    @Test("An unavailable location ends progress and can be retried", arguments: [false, true])
    func retriesUnavailableLocation(throwsError: Bool) async {
        location.isAuthorized = true
        let vm = model()
        location.onUpdateLocation = {
            #expect(vm.location.isRefreshing)
            if throwsError { throw TestFailure.offline }
            return nil
        }
        await vm.location.refresh(regions: [], requestPermission: true)
        #expect(vm.location.isAuthorized)
        #expect(vm.location.region == nil)
        #expect(!vm.location.isRefreshing)

        location.onUpdateLocation = nil
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        await vm.location.refresh(regions: [Fixtures.region(3003)], requestPermission: true)
        #expect(vm.location.region?.id == 3003)
        #expect(!vm.location.isRefreshing)
    }

    @Test("Opening a fixed region and reactivating never asks for location permission", arguments: [false, true])
    func activationUsesExistingLocationPermission(isAuthorized: Bool) async {
        location.isAuthorized = isAuthorized
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        let vm = model()
        await vm.selectRegion(id: 3003)
        await vm.refreshOnActivation()
        await vm.refreshOnActivation()
        #expect(vm.selectedRegion?.id == 3003)
        #expect(location.permissionRequests == 0)
        #expect(location.authorizationChecks == 2)
        #expect(location.locationRequests == (isAuthorized ? 2 : 0))
    }

    @Test("Explicit current-position actions request permission", arguments: ["map", "navigation"])
    func explicitLocationActions(action: String) async {
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        let vm = model()
        if action == "map" {
            await vm.location.refresh(regions: [Fixtures.region(3003)], requestPermission: true)
            #expect(vm.location.region?.id == 3003)
        } else {
            await vm.selectRegion(id: RegionOption.currentPositionOption.id)
            #expect(vm.selectedRegion?.id == 3003)
        }
        #expect(location.permissionRequests == 1)
        #expect(location.locationRequests == 1)
    }

    @Test func reactivationUpdatesLocalFavoriteWithoutReloadingFreshCatalog() async {
        norway.regions = .success([Fixtures.region(3003), Fixtures.region(3011)])
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        let vm = model()
        vm.favorites.addFavorite(RegionOption.currentPositionOption.id)
        await vm.refreshOnActivation()
        #expect(vm.favoriteRegions.map(\.id) == [3003])
        #expect(location.locationRequests == 1)
        #expect(!vm.needsRefresh())

        location.coordinate = Location2D(latitude: 69.65, longitude: 18.96)
        await vm.refreshOnActivation()

        #expect(vm.favoriteRegions.map(\.id) == [3011])
        #expect(vm.location.coordinate?.latitude == 69.65)
        #expect(location.locationRequests == 2)
        #expect(norway.regionRequests == 1)
        #expect(sweden.regionRequests == 1)
    }

    @Test("The local region shows the person's own part, and the named region its highest level")
    func splitRegionFollowsThePerson() async throws {
        sweden.regions = .success([Fixtures.splitRegion()])
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 63.10, longitude: 13.78)  // Bydalen
        let vm = model()
        await vm.refreshOnActivation()
        #expect(vm.swedenRegions.first?.AvalancheWarningList.first?.DangerLevel == .level3)
        let local = try #require(vm.location.region?.AvalancheWarningList.first)
        #expect(local.DangerLevel == .level1)
        #expect(local.Part?.name == "East")
        #expect(local.partLevels == ["West 3", "East 1"])

        // Their own part comes first, unless they chose the other on the map.
        vm.selectedRegionID = 100003
        #expect(vm.firstPartID == 100014)
        let data = try #require(RegionGeoData.load())
        let are = try #require(data.mapArea(
            at: Location2D(latitude: 63.40, longitude: 13.08), in: vm.allRegions, date: Fixtures.date))
        vm.select(are)
        #expect(vm.selectedRegionID == 100003)
        #expect(vm.firstPartID == 100012)
        #expect(vm.localPartID == 100014)
        #expect(Fixtures.splitWarning().forecasts(startingWith: vm.firstPartID).map { $0.Part?.id } == [100012, 100014])
        #expect(Fixtures.splitWarning().forecasts(startingWith: vm.localPartID).map { $0.Part?.id } == [100014, 100012])
        vm.selectedRegionID = 3003
        #expect(vm.firstPartID == nil)
        #expect(Fixtures.warning().forecasts(startingWith: nil).count == 1)

        // Moving to the other part must reach views that show the local region.
        let changed = Mutex(false)
        withObservationTracking { _ = vm.location.region } onChange: { changed.withLock { $0 = true } }
        location.coordinate = Location2D(latitude: 63.40, longitude: 13.08)  // Åre
        await vm.refreshOnActivation()
        #expect(changed.withLock { $0 })
        #expect(vm.location.region?.AvalancheWarningList.first?.DangerLevel == .level3)
        #expect(Fixtures.splitRegion().forecast(inPart: 100012) != Fixtures.splitRegion().forecast(inPart: 100014))

        location.isAuthorized = false
        await vm.refreshOnActivation()
        #expect(vm.location.forecastLocation == nil)
    }

    @Test func reactivationRetriesCancelledLocationWithFreshCatalog() async {
        let (events, started) = AsyncStream<Void>.makeStream()
        var pendingLocation: CheckedContinuation<Location2D?, Never>?
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        location.onUpdateLocation = {
            await withCheckedContinuation {
                pendingLocation = $0
                started.yield(())
            }
        }
        let vm = model()
        vm.favorites.addFavorite(RegionOption.currentPositionOption.id)
        let activation = Task { await vm.refreshOnActivation() }
        var iterator = events.makeAsyncIterator()
        await iterator.next()
        activation.cancel()
        pendingLocation?.resume(returning: location.coordinate)
        await activation.value
        #expect(!vm.needsRefresh())
        #expect(vm.location.coordinate == nil)
        #expect(!vm.location.isRefreshing)
        #expect(vm.favoriteRegions.isEmpty)

        location.onUpdateLocation = nil
        await vm.refreshOnActivation()

        #expect(vm.favoriteRegions.map(\.id) == [3003])
        #expect(location.locationRequests == 2)
        #expect(norway.regionRequests == 1)
        #expect(sweden.regionRequests == 1)
    }

    @Test func reactivationClearsRevokedLocationWithFreshCatalog() async {
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        let vm = model()
        vm.favorites.addFavorite(RegionOption.currentPositionOption.id)
        await vm.refreshOnActivation()
        #expect(!vm.favoriteRegions.isEmpty)

        location.isAuthorized = false
        await vm.refreshOnActivation()

        #expect(!vm.location.isAuthorized)
        #expect(vm.location.coordinate == nil)
        #expect(vm.favoriteRegions.isEmpty)
        #expect(norway.regionRequests == 1)
        #expect(sweden.regionRequests == 1)
    }

    @Test func revokingPermissionClearsLastKnownLocation() async {
        let vm = model()
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 78.22, longitude: 15.65)
        await vm.location.refresh(regions: [])
        #expect(vm.location.coordinate != nil)
        location.isAuthorized = false
        await vm.location.refresh(regions: [])
        #expect(vm.location.coordinate == nil)
        #expect(vm.location.region == nil)
        #expect(!vm.location.isAuthorized)
    }

    @Test func windowsHaveIndependentSelectionAndSharedFavorites() {
        let favorites = preferences.favorites()
        let first = RegionBrowserModel(locationManager: StubLocation(), favorites: favorites)
        let second = RegionBrowserModel(locationManager: StubLocation(), favorites: favorites)
        first.selectedRegionID = 3003
        first.favorites.addFavorite(3003)
        #expect(second.selectedRegionID == nil)
        #expect(second.favorites.ids == [3003])
    }

    @Test func selectionResolvesToRefreshedRegionSnapshot() async {
        let vm = model()
        await vm.loadRegions()
        vm.selectedRegionID = 3003
        norway.regions = .success([Fixtures.region(name: "Updated Name")])
        await vm.loadRegions()
        #expect(vm.selectedRegion?.Name == "Updated Name")
        #expect(vm.detail.regionID == 3003)
    }

    @Test func clearingBrowserSelectionInvalidatesDetail() async {
        let vm = model()
        vm.selectedRegionID = 3003
        await vm.detail.load()
        #expect(vm.detail.selectedWarning != nil)
        vm.selectedRegionID = nil
        #expect(vm.detail.state.phase == .idle)
        #expect(vm.detail.selectedWarning == nil)
    }
}
