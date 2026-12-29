import AppIntents
import Foundation
import Observation

@Observable
@MainActor
final class ForecastNavigation {
    static let shared = ForecastNavigation()
    struct Request: Equatable {
        let id = UUID()
        let regionID: Int
    }
    private(set) var request: Request?
    @ObservationIgnored private var claimedID: UUID?

    func open(regionID: Int) { request = Request(regionID: regionID) }
    func claimRequest() -> Request? {
        guard let request, request.id != claimedID else { return nil }
        claimedID = request.id
        return request
    }

    func finish(_ completed: Request) {
        if request == completed { request = nil }
    }

    func release(_ pending: Request) {
        if request == pending { claimedID = nil }
    }
}

struct OpenRegionIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open avalanche forecast"
    static let description = IntentDescription("Open the full bulletin for a region or your current position.")

    @Parameter(title: "Region", description: "The official forecast area requested, such as Lyngen, or the current position if explicitly requested.")
    var target: RegionConfigOptionAppEntity

    static var parameterSummary: some ParameterSummary { Summary("Open forecast for \(\.$target)") }

    init() {}
    init(region: RegionConfigOptionAppEntity) { target = region }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let id = Int(target.id) else { throw ForecastError.invalidRegion }
        let location = try await ForecastRegionResolver.resolveForIntent(id, openingApp: true)
        ForecastNavigation.shared.open(regionID: location.regionID)
        return .result()
    }
}
