import CoreLocation
import Foundation
import Observation

@Observable
@MainActor
final class RegionLocationModel {
    private(set) var authorizationStatus: CLAuthorizationStatus?
    private(set) var isRefreshing = false
    private(set) var coordinate: Location2D?
    /// The region the person is in or nearest to, with their own part's forecast
    /// on days it is split.
    private(set) var region: RegionSummary?
    private(set) var forecastLocation: ForecastLocation?
    private let manager: any LocationProviding
    private let repository: any WarningRepositoryProviding
    private let now: () -> Date
    @ObservationIgnored private var requestID = UUID()

    init(
        manager: any LocationProviding = LocationManager(), repository: any WarningRepositoryProviding,
        now: @escaping () -> Date = { Date.current }
    ) {
        self.manager = manager
        self.repository = repository
        self.now = now
        authorizationStatus = manager.authorizationStatus
    }

    var isAuthorized: Bool { authorizationStatus.map(LocationManager.isAuthorized) ?? false }

    /// Navigation consumes its own result. A concurrent presentation refresh
    /// must not supersede it or make it read another request's location state.
    func regionIDForNavigation() async throws -> Int {
        guard try await manager.requestPermission() else { throw ForecastError.locationRequired }
        try Task.checkCancellation()
        guard let coordinate = try await manager.updateLocation(),
              let feature = RegionGeoData.load()?.findNearestRegion(at: coordinate) else {
            throw ForecastError.locationUnavailable
        }
        try Task.checkCancellation()
        return feature.id
    }

    func refresh(regions: [RegionSummary], requestPermission: Bool = false) async {
        let request = UUID()
        requestID = request
        isRefreshing = true
        defer {
            if requestID == request { isRefreshing = false }
        }
        do {
            let authorized = try await (requestPermission ? manager.requestPermission() : manager.checkAuthorization())
            try Task.checkCancellation()
            guard requestID == request else { return }
            authorizationStatus = manager.authorizationStatus
            guard authorized else {
                coordinate = nil
                region = nil
                forecastLocation = nil
                return
            }
            guard let location = try await manager.updateLocation() else { return }
            try Task.checkCancellation()
            guard requestID == request else { return }
            coordinate = location
            guard let geoData = RegionGeoData.load(), let nearest = geoData.nearestLocation(at: location) else { return }
            if let knownRegion = regions.first(where: { $0.id == nearest.regionID }) {
                region = knownRegion.forecast(inPart: nearest.partID)
                forecastLocation = nearest
                return
            }
            let warnings = try await repository.loadSummaries(
                WarningRequest(regionID: nearest.regionID, date: now(), daysBefore: 0, daysAfter: 2))
            try Task.checkCancellation()
            guard requestID == request else { return }
            let name = geoData.features.first { $0.id == nearest.regionID }?.name ?? ""
            region = RegionSummary(Id: nearest.regionID, Name: name, TypeName: "A", AvalancheWarningList: warnings)
                .forecast(inPart: nearest.partID)
            forecastLocation = nearest
        } catch { /* Optional location failures preserve the last known region. */  }
    }
}
