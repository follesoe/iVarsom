import Foundation

protocol IcelandAPIProviding: Sendable {
    func loadRegions(lang: VarsomApiClient.Language) async throws -> [RegionSummary]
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

    func loadRegions(lang: VarsomApiClient.Language) async throws -> [RegionSummary] {
        // The overview has no publication time. Read the five bulletins to avoid
        // inventing freshness/validity for region rows and map colors.
        let date = now()
        return try await withThrowingTaskGroup(of: RegionSummary.self) { group in
            for region in RegionOption.icelandRegions {
                group.addTask {
                    let calendar = ForecastSelection.calendar(regionID: region.id)
                    let warnings = try await self.loadWarningsDetailed(
                        lang: lang, regionId: region.id, from: calendar.startOfDay(for: date),
                        to: calendar.date(byAdding: .day, value: 2, to: date)!)
                    return RegionSummary(Id: region.id, Name: region.name, TypeName: "A",
                                         AvalancheWarningList: warnings.map(\.summary))
                }
            }
            var result: [RegionSummary] = []
            for try await region in group { result.append(region) }
            try Task.checkCancellation()
            return RegionOption.icelandRegions.compactMap { option in result.first { $0.id == option.id } }
        }
    }

    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, from: Date, to: Date) async throws
        -> [AvalancheWarningDetailed]
    {
        guard let code = Country.icelandRegionCodes[regionId] else { throw APIError.invalidRegion }
        let language = lang == .icelandic ? "is" : "en"
        let url = URL(string: "https://www.gottvedur.is/snjoflod/api/avalanche/forecast/details/\(code)/?lang=\(language)")!
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Skredvarsel/6.0 (Apple platforms; github.com/follesoe/iVarsom)", forHTTPHeaderField: "User-Agent")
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
