import MapKit
import SwiftUI
import Testing

@testable import Skredvarsel

@MainActor
struct RegionMapCameraTests {
    @Test func countryChangesUpdateTheCameraWhileTheMapIsAbsent() throws {
        let geoData = try #require(RegionGeoData.load())
        var camera = RegionMapCamera(geoData: geoData)
        camera.updateCountries([.norway])
        // The parent retains this panned camera while a forecast replaces the map.
        camera.position = .camera(MapCamera(
            centerCoordinate: Location2D(latitude: 62.8, longitude: 9.2),
            distance: 100_000, heading: 45, pitch: 30))
        camera.updateCountries([.iceland])
        let returnedMap = try #require(camera.position.region)
        #expect(returnedMap.center.longitude < -13)
        #expect(returnedMap.center.latitude > 63 && returnedMap.center.latitude < 67)
        #expect(returnedMap.span.longitudeDelta > 8) // Fit all five Icelandic regions.
    }

    @Test func recreatingAMapWithTheSameCountriesPreservesPanningAndZoom() throws {
        let geoData = try #require(RegionGeoData.load())
        var camera = RegionMapCamera(geoData: geoData)
        camera.updateCountries([.norway, .iceland])
        camera.position = .camera(MapCamera(
            centerCoordinate: Location2D(latitude: 62.8, longitude: 9.2),
            distance: 100_000, heading: 45, pitch: 30))
        // The parent survives compact/regular changes and forecast navigation.
        camera.updateCountries([.norway, .iceland])
        let restored = try #require(camera.position.camera)
        #expect(abs(restored.centerCoordinate.latitude - 62.8) < 0.000001)
        #expect(abs(restored.centerCoordinate.longitude - 9.2) < 0.000001)
        #expect(abs(restored.distance - 100_000) < 1)
        #expect(restored.pitch == 30)
        #expect(restored.heading == 45)
    }

    @Test(arguments: [1.5, 4.0])
    func automaticLocationKeepsSelectedCountryBoundsWhenLocalCountryIsHidden(span: Double) throws {
        let geoData = try #require(RegionGeoData.load())
        var camera = RegionMapCamera(geoData: geoData)
        camera.updateCountries([.iceland])
        let bounds = try #require(camera.position.region)
        let centeredOnHiddenCountry = camera.centerOnLocation(Location2D(latitude: 62.8, longitude: 9.2), span: span)
        #expect(!centeredOnHiddenCountry)
        let unchanged = try #require(camera.position.region)
        #expect(unchanged.center.longitude == bounds.center.longitude)
        #expect(unchanged.center.latitude == bounds.center.latitude)
        #expect(unchanged.span.longitudeDelta == bounds.span.longitudeDelta)
        #expect(unchanged.span.latitudeDelta == bounds.span.latitudeDelta)

        let centeredOnSelectedCountry = camera.centerOnLocation(Location2D(latitude: 66.15, longitude: -18.9), span: span)
        #expect(centeredOnSelectedCountry)
        let local = try #require(camera.position.region)
        #expect(local.center.latitude == 66.15)
        #expect(local.center.longitude == -18.9)
        #expect(local.span.latitudeDelta == span)
        #expect(local.span.longitudeDelta == span)
    }
}

extension RegionMapCameraTests {
    @Test("Noting where the map is leaves its position alone: setting that would stop the next pan")
    func rememberingTheCameraDoesNotMoveTheMap() throws {
        let geoData = try #require(RegionGeoData.shared)
        var camera = RegionMapCamera(geoData: geoData)
        camera.updateCountries([.norway])
        let position = camera.position
        camera.remember(MapCamera(
            centerCoordinate: Location2D(latitude: 62.8, longitude: 9.2), distance: 100_000))
        #expect(camera.position == position)
        // A place chosen since then is not taken back to where the last map was.
        camera.restore()
        #expect(camera.position == position)
    }

    @Test func comingFromAForecastShowsItsRegionOnce() throws {
        let geoData = try #require(RegionGeoData.shared)
        var camera = RegionMapCamera(geoData: geoData)
        camera.updateCountries([.norway])
        camera.show(regionID: 3017)
        let center = try #require(camera.position.region?.center)
        #expect(geoData.containingRegion(at: center)?.id == 3017)
        #expect(camera.isPlaced)  // Finding the location later doesn't move it.
        camera.position = .camera(MapCamera(
            centerCoordinate: Location2D(latitude: 62.8, longitude: 9.2), distance: 100_000))
        camera.show(regionID: 3017)
        #expect(camera.position.camera != nil)
        camera.show(regionID: 3017, isRequested: true)
        #expect(camera.position.region != nil)
        camera.show(regionID: 3003)
        #expect(camera.position.region != nil)
    }

    @Test(arguments: [(3003, true), (3017, false), (nil, false)] as [(Int?, Bool)])
    func comingBackFromAnotherRegionShowsTheFirstAgain(other: Int?, isShownAgain: Bool) {
        var camera = RegionMapCamera()
        camera.updateCountries([.norway])
        camera.show(regionID: 3017)
        camera.position = .camera(MapCamera(
            centerCoordinate: Location2D(latitude: 78.2, longitude: 15.6), distance: 100_000))
        camera.selectionChanged(to: other)
        camera.selectionChanged(to: 3017)
        camera.show(regionID: 3017)
        #expect((camera.position.region != nil) == isShownAgain)
    }
}

struct MapDayTests {
    private let data = RegionGeoData.shared!

    @Test func eachDayHasItsOwnLevel() {
        var region = Fixtures.region(3003, days: [0, 1], danger: .level2)
        region.AvalancheWarningList[1].DangerLevel = .level4
        let levels = (0...2).map { offset in
            data.mapAreas(for: region, at: Fixtures.date, daysFromNow: offset).map(\.dangerLevel)
        }
        #expect(levels == [[.level2], [.level4], [.unknown]])
        let tomorrow = data.mapArea(for: region, partID: nil, at: Fixtures.date, daysFromNow: 1)
        #expect(tomorrow?.daysFromNow == 1)
        // The arrow says how today compares with tomorrow.
        #expect(tomorrow?.trend == nil)
        #expect(data.mapArea(for: region, partID: nil, at: Fixtures.date)?.trend != nil)
    }

    @Test func chosenPartOrTheWholeRegion() {
        let region = Fixtures.splitRegion()
        func area(_ partID: Int?) -> ForecastMapArea? { data.mapArea(for: region, partID: partID, at: Fixtures.date) }
        #expect(area(100014)?.id == 100014)
        #expect(area(100014)?.dangerLevel == .level1)
        #expect(area(nil)?.id == 100003)
        #expect(area(nil)?.dangerLevel == .level3)
        // Not split on this day.
        var whole = region
        whole.AvalancheWarningList = [Fixtures.warning(100003, danger: .level2).summary]
        #expect(data.mapArea(for: whole, partID: 100014, at: Fixtures.date)?.id == 100003)
    }

    @Test func cardFindsTheForecastForItsDayAndPart() {
        let split = Fixtures.splitWarning()
        let region = Fixtures.splitRegion()
        let forecasts = [Fixtures.splitWarning(date: Fixtures.date.addingTimeInterval(-86400)), split]
        let east = data.mapArea(for: region, partID: 100014, at: Fixtures.date)!
        #expect(forecasts.forecast(for: east)?.MainText == "East text")
        let whole = data.mapArea(for: region, partID: nil, at: Fixtures.date)!
        #expect(forecasts.forecast(for: whole)?.ValidFrom == split.ValidFrom)
        #expect(forecasts.forecast(for: whole)?.Parts?.count == 2)
        #expect([AvalancheWarningDetailed]().forecast(for: whole) == nil)
        #expect([Fixtures.warning()].forecast(for: whole) == nil)
    }
}

struct SplitRegionMapTests {
    private let data = RegionGeoData.load()!

    @Test func everySwedishRegionHasBordersForItsTwoParts() throws {
        #expect(Set(data.parts.keys) == Set(RegionOption.swedenRegions.map(\.id)))
        let parts = data.parts.values.flatMap(\.self)
        #expect(parts.count == 14)
        // Whole regions stay apart, so that pickers and lookups never see a part.
        #expect(Set(parts.map(\.id)).isDisjoint(with: data.features.map(\.id)))
        for (regionID, parts) in data.parts {
            #expect(parts.count == 2)
            for part in parts {
                let center = try #require(part.polygons.first.flatMap(RegionGeoData.areaCentroid))
                #expect(data.containingLocation(at: center) == ForecastLocation(regionID: regionID, partID: part.id))
            }
        }
    }

    @Test(arguments: [
        (63.40, 13.08, 100003, 100012),  // Åre
        (63.10, 13.78, 100003, 100014),  // Bydalen
        (62.70, 12.39, 100007, 100023),  // Ramundberget
        (68.447, 19.114, 100002, nil),  // In the region, which grew in 2026, but in neither part
        (69.65, 18.96, 3011, nil),  // Tromsø
    ])
    func positionsBelongToAPart(latitude: Double, longitude: Double, regionID: Int, partID: Int?) {
        let coordinate = Location2D(latitude: latitude, longitude: longitude)
        let expected = ForecastLocation(regionID: regionID, partID: partID)
        #expect(data.containingLocation(at: coordinate) == expected)
        #expect(data.nearestLocation(at: coordinate) == expected)
    }

    @Test func areaCentroidIgnoresHowManyPointsASideHas() throws {
        let detailed = stride(from: 0.0, through: 2, by: 0.1).map { Location2D(latitude: 60, longitude: 10 + $0) }
        let square = detailed + [Location2D(latitude: 62, longitude: 12), Location2D(latitude: 62, longitude: 10)]
        let center = try #require(RegionGeoData.areaCentroid(of: square))
        #expect(abs(center.latitude - 61) < 1e-9)
        #expect(abs(center.longitude - 11) < 1e-9)
        #expect(RegionGeoData.areaCentroid(of: []) == nil)
    }

    @Test func partsAreDrawnOnlyWhenTheRegionIsSplit() {
        var region = Fixtures.splitRegion()
        let areas = data.mapAreas(for: region, at: Fixtures.date)
        #expect(areas.map(\.id) == [100012, 100014])
        #expect(areas.map(\.dangerLevel) == [.level3, .level1])
        #expect(areas.map(\.name) == ["Södra Jämtlandsfjällen, West", "Södra Jämtlandsfjällen, East"])

        // A part without a border must not leave a hole in the map.
        var unknown = Fixtures.splitWarning().summary
        unknown.Parts?[1].Part = ForecastPart(id: 100099, name: "New", places: nil, url: nil)
        region.AvalancheWarningList = [unknown]
        #expect(data.mapAreas(for: region, at: Fixtures.date).map(\.id) == [100003])
        #expect(data.mapAreas(for: region, at: Fixtures.date).map(\.dangerLevel) == [.level3])

        region.AvalancheWarningList = [Fixtures.warning(100003, danger: .level2).summary]
        #expect(data.mapAreas(for: region, at: Fixtures.date).map(\.id) == [100003])
    }

    @Test func tappingOutsideThePartsStillOpensTheRegion() {
        var region = Fixtures.splitRegion()
        region.Id = 100002
        var split = Fixtures.splitWarning().summary
        for (index, id) in [100015, 100016].enumerated() {
            split.Parts?[index].Part = ForecastPart(id: id, name: "Part", places: nil, url: nil)
        }
        region.AvalancheWarningList = [split]
        func area(_ latitude: Double, _ longitude: Double) -> ForecastMapArea? {
            data.mapArea(
                at: Location2D(latitude: latitude, longitude: longitude), in: [region], date: Fixtures.date)
        }
        #expect(area(68.35, 18.83)?.part?.id == 100015)
        let outside = area(68.447, 19.114)
        #expect(outside?.region.id == 100002)
        #expect(outside?.part == nil)
        #expect(outside?.dangerLevel == .level3)
        #expect(area(69.65, 18.96) == nil)  // Tromsø is not among the regions on this map.
    }

    @Test func partWithoutALevelUsesTheRegionsHighest() {
        let warning = Fixtures.splitWarning(east: .unknown).summary
        #expect(warning.forecast(inPart: 100014).DangerLevel == .level3)
        #expect(warning.forecast(inPart: 100014).Part == nil)
        #expect(warning.forecast(inPart: 100012).Part?.id == 100012)
        #expect(warning.forecast(inPart: nil).Part == nil)
        #expect(Fixtures.warning().summary.forecast(inPart: 100012).Part == nil)
    }
}
