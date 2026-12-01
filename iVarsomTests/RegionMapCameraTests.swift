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
