import CoreLocation
import Foundation
import Observation

@Observable
@MainActor
final class RegionLocationModel {
    private(set) var authorizationStatus: CLAuthorizationStatus?
    private(set) var isRefreshing = false
    private(set) var hasRefreshed = false
    private(set) var coordinate: Location2D?
    /// The region the person is in or nearest to, with their own part's forecast
    /// on days it is split.
    private(set) var region: RegionSummary?
    private(set) var forecastLocation: ForecastLocation?
    private let manager: any LocationProviding
    private let repository: any WarningRepositoryProviding
    private let now: () -> Date
    @ObservationIgnored private var requestID = UUID()
    /// The newest overview forecasts, which can arrive while a position is awaited.
    @ObservationIgnored private var regions: [RegionSummary] = []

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

    /// Whether a position is on its way. With permission given, that includes the
    /// moment before the first request, which starts when the app becomes active.
    var isFindingLocation: Bool { isRefreshing || (isAuthorized && !hasRefreshed) }

    /// Learns whether permission is given, without asking for it. Core Location
    /// reports that shortly after the manager is created.
    func readAuthorization() async {
        guard (try? await manager.checkAuthorization()) != nil else { return }
        authorizationStatus = manager.authorizationStatus
    }

    /// Navigation consumes its own result. A concurrent presentation refresh
    /// must not supersede it or make it read another request's location state.
    func regionIDForNavigation() async throws -> Int {
        guard try await manager.requestPermission() else { throw ForecastError.locationRequired }
        try Task.checkCancellation()
        guard let coordinate = try await manager.updateLocation(),
              let feature = RegionGeoData.shared?.findNearestRegion(at: coordinate) else {
            throw ForecastError.locationUnavailable
        }
        try Task.checkCancellation()
        return feature.id
    }

    /// Shows newer forecasts for the region the person is in, without asking for
    /// a new position.
    func update(regions: [RegionSummary]) {
        self.regions = regions
        if let forecastLocation { showListedRegion(at: forecastLocation) }
    }

    /// Whether the region is in the list. Otherwise its forecast must be downloaded.
    @discardableResult
    private func showListedRegion(at location: ForecastLocation) -> Bool {
        guard let listed = regions.first(where: { $0.id == location.regionID }) else { return false }
        region = listed.forecast(inPart: location.partID)
        forecastLocation = location
        return true
    }

    func refresh(regions: [RegionSummary], requestPermission: Bool = false) async {
        self.regions = regions
        let request = UUID()
        requestID = request
        isRefreshing = true
        defer {
            if requestID == request {
                isRefreshing = false
                hasRefreshed = true
            }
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
            guard let geoData = RegionGeoData.shared, let nearest = geoData.nearestLocation(at: location) else { return }
            if showListedRegion(at: nearest) { return }
            let warnings = try await repository.loadSummaries(
                WarningRequest(regionID: nearest.regionID, date: now(), daysBefore: 0, daysAfter: 2))
            try Task.checkCancellation()
            guard requestID == request else { return }
            let name = geoData.features.first { $0.id == nearest.regionID }?.name ?? ""
            // Sweden's answer starts with yesterday, and lists start with the current day.
            let date = now()
            region = RegionSummary(
                Id: nearest.regionID, Name: name, TypeName: "A",
                AvalancheWarningList: warnings.filter { $0.validityEnd > date })
                .forecast(inPart: nearest.partID)
            forecastLocation = nearest
        } catch { /* Optional location failures preserve the last known region. */  }
    }
}
