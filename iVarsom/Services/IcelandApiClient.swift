import Foundation

/// Each region is a separate request, so some can fail while others are current.
/// A region without a bulletin is a success with an empty warning list.
struct IcelandRegions: Sendable {
    var regions: [RegionSummary]
    var failedRegionIDs: Set<Int> = []
}

protocol IcelandAPIProviding: Sendable {
    /// Throws only when every region fails.
    func loadRegions(lang: VarsomApiClient.Language) async throws -> IcelandRegions
    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, from: Date, to: Date) async throws
        -> [AvalancheWarningDetailed]
}

actor IcelandApiClient: IcelandAPIProviding {
    enum APIError: Error { case invalidRegion, requestFailed, invalidResponse }

    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date

    init(transport: any HTTPTransport = URLSessionTransport(), now: @escaping @Sendable () -> Date = { .current }) {
        self.transport = transport
        self.now = now
    }

    func loadRegions(lang: VarsomApiClient.Language) async throws -> IcelandRegions {
        // The overview has no publication time. Read the five bulletins to avoid
        // inventing freshness/validity for region rows and map colors.
        let date = now()
        return try await withThrowingTaskGroup(of: (Int, Result<RegionSummary, any Error>).self) { group in
            for region in RegionOption.icelandRegions {
                group.addTask {
                    do {
                        let calendar = ForecastSelection.calendar(regionID: region.id)
                        let warnings = try await self.loadWarningsDetailed(
                            lang: lang, regionId: region.id, from: calendar.startOfDay(for: date),
                            to: calendar.date(byAdding: .day, value: 2, to: date)!)
                        return (region.id, .success(RegionSummary(
                            Id: region.id, Name: region.name, TypeName: "A",
                            AvalancheWarningList: warnings.map(\.summary))))
                    } catch {
                        try error.rethrowCancellation()
                        return (region.id, .failure(error))
                    }
                }
            }
            var loaded: [Int: RegionSummary] = [:]
            var failures: [Int: any Error] = [:]
            for try await (id, result) in group {
                switch result {
                case .success(let region): loaded[id] = region
                case .failure(let error): failures[id] = error
                }
            }
            try Task.checkCancellation()
            if loaded.isEmpty, let error = failures.values.first { throw error }
            return IcelandRegions(regions: RegionOption.icelandRegions.compactMap { loaded[$0.id] },
                                  failedRegionIDs: Set(failures.keys))
        }
    }

    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, from: Date, to: Date) async throws
        -> [AvalancheWarningDetailed]
    {
        guard let code = Country.icelandRegionCodes[regionId] else { throw APIError.invalidRegion }
        let language = lang == .icelandic ? "is" : "en"
        let url = URL(string: "https://www.vedur.is/snjoflod/api/avalanche/forecast/details/\(code)/?lang=\(language)")!
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Skredvarsel/6.1 (Apple platforms; github.com/follesoe/iVarsom)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await transport.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.requestFailed }
        try Task.checkCancellation()
        // The website treats an empty object as no bulletin. Other malformed
        // responses must fail, allowing the caller to retain its saved forecast.
        if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], object.isEmpty { return [] }
        let detail = try JSONDecoder().decode(IcelandResponse.Detail.self, from: data)
        guard detail.regionId == code else { throw APIError.invalidResponse }
        let downloaded = now()
        return try IcelandMapper(language: lang).warnings(from: detail, regionID: regionId, from: from, to: to)
            .map { warning in
                var warning = warning
                warning.DownloadedAt = downloaded
                return warning
            }
    }
}
