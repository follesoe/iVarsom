import Foundation
import Testing

@testable import Skredvarsel

@MainActor
struct CountryPreferencesTests {
    private let storage = TestPreferences()

    @Test func defaultsIncludeAllCountriesAndChangesSurviveRelaunch() {
        let preferences = CountryPreferences(defaults: storage.defaults)
        #expect(preferences.selected == Set(Country.allCases))
        preferences.set(.norway, enabled: false)
        preferences.set(.sweden, enabled: false)
        #expect(CountryPreferences.savedCountries(defaults: storage.defaults) == [.iceland])
        #expect(CountryPreferences(defaults: storage.defaults).selected == [.iceland])
        preferences.set(.iceland, enabled: false)
        #expect(preferences.selected == [.iceland])
    }

    @Test func corruptPreferencesRecoverWithoutDiscardingValidChoices() {
        storage.defaults.set(["unknown", "iceland"], forKey: CountryPreferences.key)
        #expect(CountryPreferences.savedCountries(defaults: storage.defaults) == [.iceland])
        storage.defaults.set(["unknown"], forKey: CountryPreferences.key)
        #expect(CountryPreferences.savedCountries(defaults: storage.defaults) == Set(Country.allCases))
    }

    @Test func pickerFiltersCountriesButSavedEntitiesStillResolve() async throws {
        let options = RegionOption.options(in: [.iceland], includeLocation: false)
        #expect(options.count == 5)
        #expect(options.allSatisfy { Country.from(regionId: $0.id) == .iceland })
        #expect(RegionOption.options(in: [.iceland]).first?.id == 1)
        let query = RegionConfigOptionAppEntity.RegionConfigOptionAppEntityQuery(countries: { [.iceland] })
        let choices = try await query.allEntities()
        #expect(choices.map(\.id) == RegionOption.options(in: [.iceland]).map { String($0.id) })
        let restored = try await query.entities(for: ["3022", "100001", "200002", "1"])
        #expect(restored.map(\.id) == ["3022", "100001", "200002", "1"])
        for name in ["Tröllaskagi", "trollaskagi", "Trollaskagi utanverdur"] {
            #expect(try await query.entities(matching: name).map(\.id) == ["200002"])
        }
        #expect(try await query.entities(matching: "Trollheimen").isEmpty)
        #expect(try await query.entities(matching: "Abisko").isEmpty)
    }

    @Test func hidingCountryFiltersBrowsingAndKeepsFavoritesAndDeepLinks() async {
        let preferences = CountryPreferences(defaults: storage.defaults)
        let favorites = storage.favorites()
        favorites.addFavorite(3003)
        favorites.addFavorite(200002)
        let iceland = StubIcelandClient()
        iceland.regions = .success([Fixtures.region(200002, name: "Tröllaskagi, utanverður")])
        let browser = RegionBrowserModel(
            repository: WarningRepository(norway: StubNorwayClient(), sweden: StubSwedenClient(), iceland: iceland, cache: nil),
            locationManager: StubLocation(), favorites: favorites, countryPreferences: preferences)
        await browser.loadRegions()
        preferences.set(.norway, enabled: false)
        preferences.set(.sweden, enabled: false)
        #expect(browser.visibleRegions.map(\.id) == [200002])
        #expect(browser.favoriteRegions.map(\.id) == [200002])
        #expect(browser.siriExampleRegion == "Tröllaskagi, utanverður")
        #expect(favorites.ids == [3003, 200002])
        await browser.selectRegion(id: 3003)
        #expect(browser.selectedRegion?.id == 3003)
        preferences.set(.norway, enabled: true)
        #expect(browser.favoriteRegions.map(\.id) == [3003, 200002])
    }

    @Test func icelandicForecastLanguageAndCacheKeysStaySeparate() {
        #expect(VarsomApiClient.language(for: Locale(identifier: "is_IS")) == .icelandic)
        #expect(VarsomApiClient.Language.icelandic.description == "2") // English at NVE.
        #expect(SharedForecastStore.languageKey(regionID: 200002, language: .icelandic) == "iceland-is")
        #expect(SharedForecastStore.languageKey(regionID: 200002, language: .norwegian) == "iceland-en")
        #expect(SharedForecastStore.languageKey(regionID: 3003, language: .norwegian) == "norway-1")
        #expect(SharedForecastStore.languageKey(regionID: 100001, language: .english) == "sweden-2")
    }

    @Test func currentLocationStillWorksWhenItsCountryIsHidden() async {
        let preferences = CountryPreferences(defaults: storage.defaults)
        preferences.set(.iceland, enabled: false)
        let favorites = storage.favorites()
        favorites.addFavorite(RegionOption.currentPositionOption.id)
        let location = StubLocation()
        location.isAuthorized = true
        location.coordinate = Location2D(latitude: 66.15, longitude: -18.9)
        let iceland = StubIcelandClient()
        iceland.regions = .success([Fixtures.region(200002)])
        let browser = RegionBrowserModel(
            repository: WarningRepository(norway: StubNorwayClient(), sweden: StubSwedenClient(), iceland: iceland, cache: nil),
            locationManager: location, favorites: favorites, countryPreferences: preferences)
        await browser.loadRegions()
        #expect(browser.favoriteRegions.map(\.id) == [200002])
        #expect(browser.attributionCountries.contains(.iceland))
        #expect(!browser.visibleRegions.contains { $0.id == 200002 })
        preferences.set(.norway, enabled: false)
        #expect(browser.siriExampleRegion == "Abisko")
    }

    @Test func icelandicLocalizationIsBundledForAppAndIntents() throws {
        let path = try #require(Bundle.main.path(forResource: "is", ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        #expect(bundle.localizedString(forKey: "Countries", value: nil, table: nil) == "Lönd")
        #expect(bundle.localizedString(forKey: "Avalanche forecast", value: nil, table: nil) == "Snjóflóðaspá")
        #expect(DangerLevel.level3.localizedName(in: bundle) == "Töluverð hætta")
        #expect(ForecastAnswerLanguage(requestLocale: Locale(identifier: "is-IS")).string("Saved forecast") == "Vistuð spá")
    }
}
