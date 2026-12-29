import Foundation

/// `lang` selects Swedish (`.norwegian`, the native-language bulletin) or English,
/// matching `VarsomAPIProviding`.
protocol LavinprognoserAPIProviding: Sendable {
    func loadRegions(lang: VarsomApiClient.Language) async throws -> [RegionSummary]
    func loadWarnings(lang: VarsomApiClient.Language, regionId: Int, daysBefore: Int) async throws
        -> [AvalancheWarningSimple]
    func loadWarningsDetailed(lang: VarsomApiClient.Language, regionId: Int, daysBefore: Int) async throws
        -> [AvalancheWarningDetailed]
    /// The bulletin for one forecast day, including past seasons.
    func loadWarningDetailed(lang: VarsomApiClient.Language, regionId: Int, date: Date) async throws
        -> AvalancheWarningDetailed
}

actor LavinprognoserApiClient: LavinprognoserAPIProviding {
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date

    init(transport: any HTTPTransport = URLSessionTransport(), now: @escaping @Sendable () -> Date = { Date.current }) {
        self.transport = transport
        self.now = now
    }

    enum LavinError: Error {
        case requestError
        /// The provider has no bulletin for the requested area and day.
        case notFound
        case invalidUrlError
        case parseError
    }

    private static let baseUrl = "https://www.lavinprognoser.se"

    // MARK: - Public Methods

    func loadRegions(lang: VarsomApiClient.Language = VarsomApiClient.currentLang()) async throws -> [RegionSummary] {
        let useSwedish = lang == .norwegian
        let overviewPath = useSwedish ? "\(Self.baseUrl)/.json" : "\(Self.baseUrl)/en.json"
        let langKey = useSwedish ? 3 : 2  // 3=Swedish, 2=English
        guard let url = URL(string: overviewPath) else { throw LavinError.invalidUrlError }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await transport.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LavinError.requestError }

        let overview = try JSONDecoder().decode(LavinprognoserResponse.OverviewResponse.self, from: data)
        return LavinprognoserMapper(date: now(), languageKey: langKey).regions(from: overview)
    }

    func loadWarningsDetailed(
        lang: VarsomApiClient.Language = VarsomApiClient.currentLang(), regionId: Int, daysBefore: Int = 1
    ) async throws -> [AvalancheWarningDetailed] {
        guard let slug = Country.swedishSlug(for: regionId) else { throw LavinError.invalidUrlError }

        // Fetch today + previous days by explicit date to avoid gaps.
        // The "current" (no date) endpoint returns the active forecast which
        // may be tomorrow's after 18:00, skipping today entirely.
        let today = now()
        let calendar = ForecastSelection.calendar(regionID: regionId)
        let firstDay = calendar.date(byAdding: .day, value: -max(0, daysBefore), to: calendar.startOfDay(for: today))!
        let endDay = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: today))!
        let dates: [Date?] = (0...max(0, daysBefore)).map {
            calendar.date(byAdding: .day, value: -$0, to: today)
        } + [nil] // The active endpoint includes the next bulletin after the evening changeover.
        let warnings = try await withThrowingTaskGroup(of: [AvalancheWarningDetailed].self) { group in
            for date in dates {
                group.addTask {
                    do {
                        return try await self.loadForecast(slug: slug, regionId: regionId, date: date, lang: lang)
                    } catch {
                        try error.rethrowCancellation()
                        // A missing bulletin is a successful empty result, even
                        // for the active endpoint outside the forecast season.
                        if error as? LavinError == .notFound { return [] }
                        // Only dated history is optional. Treat an active-endpoint
                        // failure as a failed refresh so repositories keep saved
                        // current bulletins instead of replacing them with history.
                        if date == nil { throw error }
                        return []
                    }
                }
            }
            var result = [AvalancheWarningDetailed]()
            for try await warnings in group {
                // The active endpoint follows the server's clock. Keep it in
                // the requested window, including tomorrow's evening bulletin.
                result += warnings.filter { $0.ValidFrom >= firstDay && $0.ValidFrom < endDay }
            }
            try Task.checkCancellation()
            let unique = Dictionary(grouping: result, by: \.RegId).compactMap { _, revisions in
                // Around the changeover, the active endpoint can lack a part that
                // the day's own page has.
                revisions.max { ($0.assessedParts, $0.PublishTime) < ($1.assessedParts, $1.PublishTime) }
            }
            return unique.sorted { $0.ValidFrom < $1.ValidFrom }
        }

        // Valid responses may contain no bulletin in this date window (including
        // a seasonal notice whose display date is weeks away). Publish that empty
        // result so widgets show their unavailable message and clear stale data.
        return warnings
    }

    func loadWarningDetailed(lang: VarsomApiClient.Language, regionId: Int, date: Date) async throws
        -> AvalancheWarningDetailed
    {
        guard let slug = Country.swedishSlug(for: regionId) else { throw LavinError.invalidUrlError }
        let warnings = try await loadForecast(slug: slug, regionId: regionId, date: date, lang: lang)
        let calendar = ForecastSelection.calendar(regionID: regionId)
        return warnings.first { calendar.isDate($0.ValidFrom, inSameDayAs: date) } ?? warnings[0]
    }

    /// The bulletins on a region's page: normally one, or two around the 18:00
    /// changeover when the parts of a split region are on different days.
    private func loadForecast(slug: String, regionId: Int, date: Date?, lang: VarsomApiClient.Language) async throws
        -> [AvalancheWarningDetailed]
    {
        var query: String?
        if let date = date {
            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.calendar = Calendar(identifier: .gregorian)
            dateFormatter.timeZone = TimeZone(identifier: "Europe/Stockholm")
            dateFormatter.dateFormat = "yyyy-MM-dd"
            query = "forecast_date=\(dateFormatter.string(from: date))"
        }

        // Some areas only have a Swedish page, and their English address returns
        // 404. Show the Swedish bulletin rather than report a missing forecast.
        let swedish = (path: "oversikt-alla-omraden", languageKey: 3)
        let english = (path: "en/current-avalanche-bulletins", languageKey: 2)
        for page in lang == .norwegian ? [swedish] : [english, swedish] {
            guard let content = try await loadPage("/\(page.path)/\(slug)/", query: query) else { continue }
            let mapper = LavinprognoserMapper(date: now(), languageKey: page.languageKey)
            if let forecast = content.forecast { return [mapper.warning(from: forecast, regionId: regionId)] }

            // The page exists but has no bulletin for this day, in any language.
            let links = content.subForecastPageLinks ?? []
            guard !links.isEmpty else { throw LavinError.notFound }

            // The region is split for the day, and each part has its own bulletin.
            let parts = try await loadParts(links, query: query)
            if page.languageKey == english.languageKey, parts.contains(where: { $0 == nil }) { continue }
            let warnings = mapper.warnings(
                fromParts: Array(zip(links, parts.map { $0?.forecast })), regionId: regionId,
                regionName: RegionOption.getName(id: regionId, def: ""))
            guard !warnings.isEmpty else { throw LavinError.notFound }
            return warnings
        }
        throw LavinError.notFound
    }

    /// The parts' pages in the order of `links`; `nil` for a page that doesn't
    /// exist. Any other failure fails the region, so a part never goes missing
    /// because of a poor connection.
    private func loadParts(_ links: [LavinprognoserResponse.AreaPageLink], query: String?) async throws
        -> [LavinprognoserResponse.DetailContent?]
    {
        try await withThrowingTaskGroup(of: (Int, LavinprognoserResponse.DetailContent?).self) { group in
            for (index, link) in links.enumerated() {
                group.addTask { (index, try await self.loadPage(link.url, query: query)) }
            }
            var pages = [LavinprognoserResponse.DetailContent?](repeating: nil, count: links.count)
            for try await (index, page) in group { pages[index] = page }
            return pages
        }
    }

    /// The data behind one of the provider's pages, or `nil` when it doesn't exist.
    private func loadPage(_ path: String, query: String?) async throws -> LavinprognoserResponse.DetailContent? {
        guard let url = Self.url(path: path, file: "index.json", query: query) else { throw LavinError.invalidUrlError }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await transport.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { return nil }
        guard status == 200 else { throw LavinError.requestError }
        return try JSONDecoder().decode(LavinprognoserResponse.DetailResponse.self, from: data).content
    }

    /// A page on the provider's own host. Links in its data are paths that may
    /// already carry a date, which `query` replaces.
    static func url(path: String, file: String = "", query: String?) -> URL? {
        guard let link = URLComponents(string: path), link.path.hasPrefix("/"),
            var url = URLComponents(string: baseUrl)
        else { return nil }
        url.percentEncodedPath = link.percentEncodedPath + (link.path.hasSuffix("/") ? "" : "/") + file
        url.query = query
        return url.url
    }

    func loadWarnings(
        lang: VarsomApiClient.Language = VarsomApiClient.currentLang(), regionId: Int, daysBefore: Int = 1
    ) async throws -> [AvalancheWarningSimple] {
        let detailed = try await loadWarningsDetailed(lang: lang, regionId: regionId, daysBefore: daysBefore)
        return detailed.map(\.summary)
    }

}

private extension AvalancheWarningDetailed {
    var assessedParts: Int { Parts?.count { $0.DangerLevel != .unknown } ?? 0 }
}
