import MapKit
import SwiftUI

/// Owned outside the map so country changes also update a temporarily hidden
/// map, while ordinary view recreation preserves the person's camera position.
@MainActor
struct RegionMapCamera {
    var position: MapCameraPosition = .automatic
    /// The map centers on the person's location once; afterwards it keeps the
    /// position they chose, across activations and folds.
    var isPlaced = false
    private var countries: Set<Country> = []
    private var shownRegionID: Int?
    private let lastShown = LastShown()
    private let geoData: RegionGeoData?

    init(geoData: RegionGeoData? = RegionGeoData.shared) {
        self.geoData = geoData
    }

    /// Notes where the map is, without setting its position: that would stop the
    /// map's momentum and a pan that has just begun.
    func remember(_ camera: MapCamera) { lastShown.camera = camera }

    /// Opens a new map, such as the one shown after iPhone Duo folds or unfolds,
    /// where the last one was. A position set by panning doesn't record that.
    mutating func restore() {
        if position.positionedByUser, let camera = lastShown.camera { position = .camera(camera) }
    }

    /// A class, so that a change isn't a change to the state the map is drawn from.
    @MainActor
    private final class LastShown {
        var camera: MapCamera?
    }

    mutating func updateCountries(_ countries: Set<Country>) {
        guard self.countries != countries else { return }
        self.countries = countries
        shownRegionID = nil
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

    /// Brings a region into view, with its surroundings, for someone coming from
    /// its forecast. Coming back again keeps the map where they have since moved it,
    /// unless they asked to see the region there.
    mutating func show(regionID: Int, isRequested: Bool = false) {
        guard isRequested || shownRegionID != regionID, var bounds = geoData?.mapRegion(for: [regionID]) else { return }
        shownRegionID = regionID
        isPlaced = true
        bounds.span.latitudeDelta *= 2.5
        bounds.span.longitudeDelta *= 2.5
        position = .region(bounds)
    }

    /// Someone who has been to another region since needs to be taken back.
    mutating func selectionChanged(to regionID: Int?) {
        if let regionID, regionID != shownRegionID { shownRegionID = nil }
    }
}
