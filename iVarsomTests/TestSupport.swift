import CoreLocation
import Foundation

@testable import Skredvarsel

enum TestFailure: Error { case offline }

@MainActor
final class StubIcelandClient: IcelandAPIProviding {
    var regions: Result<[RegionSummary], any Error> = .success([])
    var failedRegionIDs: Set<Int> = []
    var detailed: (Int) async throws -> [AvalancheWarningDetailed] = { [Fixtures.warning($0)] }
    private(set) var requestedLanguages: [VarsomApiClient.Language] = []
    private(set) var requestedRegionIDs: [Int] = []

    func loadRegions(lang: VarsomApiClient.Language) async throws -> IcelandRegions {
        requestedLanguages.append(lang)
        return IcelandRegions(regions: try regions.get(), failedRegionIDs: failedRegionIDs)
    }

    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, from: Date, to: Date) async throws
        -> [AvalancheWarningDetailed]
    {
        requestedLanguages.append(lang)
        requestedRegionIDs.append(regionId)
        return try await detailed(regionId)
    }
}

enum Fixtures {
    static let date = Date(timeIntervalSince1970: 1_791_504_000)

    static func region(_ id: Int = 3003, name: String = "Test Region") -> RegionSummary {
        RegionSummary(Id: id, Name: name, TypeName: "A", AvalancheWarningList: [])
    }

    static func warning(_ id: Int = 3003, date: Date = date, danger: DangerLevel = .level3) -> AvalancheWarningDetailed
    {
        AvalancheWarningDetailed(
            PreviousWarningRegId: nil, DangerLevelName: nil, UtmZone: 33, UtmEast: 0, UtmNorth: 0,
            Author: nil, AvalancheDanger: nil, EmergencyWarning: nil, SnowSurface: nil,
            CurrentWeaklayers: nil, LatestAvalancheActivity: nil, LatestObservations: nil,
            ExposedHeightFill: 0, ExposedHeight1: 0, AvalancheProblems: nil, AvalancheAdvices: nil,
            RegId: id, RegionId: id, RegionName: "Test Region", RegionTypeId: 10, RegionTypeName: "A",
            DangerLevel: danger, ValidFrom: date, ValidTo: date.addingTimeInterval(86400),
            NextWarningTime: date.addingTimeInterval(86400), PublishTime: date, MainText: "Test warning", LangKey: 1)
    }

    /// Södra Jämtlandsfjällen on a day it is split, with the higher level in the west.
    static func splitWarning(
        west: DangerLevel = .level3, east: DangerLevel = .level1, date: Date = date
    ) -> AvalancheWarningDetailed {
        var region = warning(100003, date: date, danger: max(west, east))
        region.RegionName = "Södra Jämtlandsfjällen"
        region.MainText = "Both parts"
        region.Parts = [(100012, "West", west), (100014, "East", east)].map { id, name, level in
            var part = region
            part.RegId = 500_000 + id
            part.DangerLevel = level
            part.MainText = "\(name) text"
            part.Part = ForecastPart(
                id: id, name: name, places: nil, url: URL(string: "https://www.lavinprognoser.se/\(name)/"))
            return part
        }
        return region
    }

    static func splitRegion() -> RegionSummary {
        RegionSummary(
            Id: 100003, Name: "Södra Jämtlandsfjällen", TypeName: "A", AvalancheWarningList: [splitWarning().summary])
    }

    /// A region with one forecast for each day, counted from the fixture date.
    static func region(_ id: Int = 3003, days: [Int], danger: DangerLevel) -> RegionSummary {
        var region = region(id)
        region.AvalancheWarningList = days.map {
            warning(id, date: date.addingTimeInterval(Double($0) * 86400), danger: danger).summary
        }
        return region
    }

    static func json<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .formatted(Formatter.varsomDate)
        return try encoder.encode(value)
    }

    static func varsomAPIJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .formatted(Formatter.varsomAPIDate)
        return try encoder.encode(value)
    }
}

extension AvalancheWarningSimple {
    /// What `partsText` shows, without the location symbol.
    var partLevels: [String]? { Parts?.map { "\($0.Part?.shortName ?? "") \($0.DangerLevel.description)" } }
}

final class TemporaryDirectory: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    deinit { try? FileManager.default.removeItem(at: url) }
}

@MainActor
final class TestPreferences {
    let name = "iVarsom.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    init() { defaults = UserDefaults(suiteName: name)! }
    isolated deinit { defaults.removePersistentDomain(forName: name) }
    func favorites() -> FavoritesService {
        FavoritesService(defaults: defaults, cloudStore: nil, migrateLegacyDefaults: false)
    }
}

actor StubTransport: HTTPTransport {
    private(set) var requests: [URLRequest] = []
    let status: @Sendable (URLRequest) -> Int
    let body: @Sendable (URLRequest) throws -> Data

    init(status: Int = 200, body: @escaping @Sendable (URLRequest) throws -> Data) {
        self.init(statusFor: { _ in status }, body: body)
    }

    init(statusFor status: @escaping @Sendable (URLRequest) -> Int,
         body: @escaping @Sendable (URLRequest) throws -> Data) {
        self.status = status
        self.body = body
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        return (
            try body(request),
            HTTPURLResponse(url: request.url!, statusCode: status(request), httpVersion: nil, headerFields: nil)!
        )
    }
}

@MainActor
final class StubNorwayClient: VarsomAPIProviding {
    var regions: Result<[RegionSummary], any Error> = .success([Fixtures.region()])
    var onLoadRegions: (() async throws -> [RegionSummary])?
    var detailed: (Int) async throws -> [AvalancheWarningDetailed] = { [Fixtures.warning($0)] }
    private(set) var regionRequests = 0
    func loadRegions(lang: VarsomApiClient.Language) async throws -> [RegionSummary] {
        regionRequests += 1
        if let onLoadRegions { return try await onLoadRegions() }
        return try regions.get()
    }
    private(set) var summaryRegionID: Int?
    func loadWarnings(lang: VarsomApiClient.Language, regionId: Int, from: Date, to: Date) async throws
        -> [AvalancheWarningSimple]
    {
        summaryRegionID = regionId
        return [Fixtures.warning(regionId).summary]
    }
    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, from: Date, to: Date) async throws
        -> [AvalancheWarningDetailed]
    {
        try await detailed(regionId)
    }
}

@MainActor
final class StubSwedenClient: LavinprognoserAPIProviding {
    var regions: Result<[RegionSummary], any Error> = .success([Fixtures.region(100001)])
    var onLoadRegions: (() async throws -> [RegionSummary])?
    private(set) var requestedDaysBefore: Int?
    private(set) var requestedLanguages: [VarsomApiClient.Language] = []
    private(set) var regionRequests = 0
    func loadRegions(lang: VarsomApiClient.Language) async throws -> [RegionSummary] {
        regionRequests += 1
        requestedLanguages.append(lang)
        if let onLoadRegions { return try await onLoadRegions() }
        return try regions.get()
    }
    private(set) var summaryRegionID: Int?
    var summaries: (Int) -> [AvalancheWarningSimple] = { [Fixtures.warning($0).summary] }
    func loadWarnings(lang: VarsomApiClient.Language, regionId: Int, daysBefore: Int) async throws
        -> [AvalancheWarningSimple]
    {
        summaryRegionID = regionId
        requestedDaysBefore = daysBefore
        requestedLanguages.append(lang)
        return summaries(regionId)
    }
    var detailed: (Int) async throws -> [AvalancheWarningDetailed] = { [Fixtures.warning($0)] }
    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, daysBefore: Int) async throws
        -> [AvalancheWarningDetailed]
    {
        requestedDaysBefore = daysBefore
        requestedLanguages.append(lang)
        return try await detailed(regionId)
    }
    private(set) var requestedDates: [Date] = []
    var archived: (Int, Date) async throws -> AvalancheWarningDetailed = { Fixtures.warning($0, date: $1) }
    func loadWarningDetailed(lang: VarsomApiClient.Language, regionId: Int, date: Date) async throws
        -> AvalancheWarningDetailed
    {
        requestedDates.append(date)
        requestedLanguages.append(lang)
        return try await archived(regionId, date)
    }
}

@MainActor
final class StubLocation: LocationProviding {
    var authorizationStatus: CLAuthorizationStatus? = .notDetermined
    var isAuthorized: Bool {
        get { authorizationStatus.map(LocationManager.isAuthorized) ?? false }
        set { authorizationStatus = newValue ? .authorizedWhenInUse : .denied }
    }
    var coordinate: Location2D?
    var onUpdateLocation: (() async throws -> Location2D?)?
    private(set) var locationRequests = 0
    private(set) var permissionRequests = 0
    private(set) var authorizationChecks = 0
    func checkAuthorization() async throws -> Bool {
        authorizationChecks += 1
        return isAuthorized
    }
    func requestPermission() async throws -> Bool {
        permissionRequests += 1
        return isAuthorized
    }
    func updateLocation() async throws -> Location2D? {
        locationRequests += 1
        if let onUpdateLocation { return try await onUpdateLocation() }
        return coordinate
    }
}

/// Waits for work on the main actor to reach a state, for example while a download is held back.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<2000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

/// Deterministically suspend a request, including one that ignores cancellation.
@MainActor
final class WarningGate {
    private var started = false
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var continuation: CheckedContinuation<[AvalancheWarningDetailed], any Error>?

    func load() async throws -> [AvalancheWarningDetailed] {
        try await withCheckedThrowingContinuation {
            continuation = $0
            started = true
            startedContinuation?.resume()
            startedContinuation = nil
        }
    }
    func waitUntilStarted() async {
        if started { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }
    func finish(_ result: Result<[AvalancheWarningDetailed], any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}
