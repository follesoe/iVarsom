import MapKit
import SwiftUI

/// Owned outside the map so country changes also update a temporarily hidden
/// map, while ordinary view recreation preserves the person's camera position.
@MainActor
struct RegionMapCamera {
    var position: MapCameraPosition = .automatic
    private var countries: Set<Country> = []
    private let geoData: RegionGeoData?

    init(geoData: RegionGeoData? = RegionGeoData.load()) {
        self.geoData = geoData
    }

    mutating func updateCountries(_ countries: Set<Country>) {
        guard self.countries != countries else { return }
        self.countries = countries
        let regionIDs = Set(geoData?.features.filter {
            countries.contains(Country.from(regionId: $0.id))
        }.map(\.id) ?? [])
        if let bounds = geoData?.mapRegion(for: regionIDs) {
            position = .region(bounds)
        }
    }

    /// Automatic centering must not replace selected-country bounds with a
    /// hidden country's location. Explicit Show My Location remains unrestricted.
    @discardableResult
    mutating func centerOnLocation(_ location: Location2D, span: Double = 4) -> Bool {
        guard let region = geoData?.findNearestRegion(at: location),
              countries.contains(Country.from(regionId: region.id)) else { return false }
        position = .region(MKCoordinateRegion(
            center: location,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
        return true
    }
}
