import Foundation
import Testing
@testable import Skredvarsel

struct LavinprognoserApiClientTests {
    @Test func mapsOverviewAndIgnoresNonRegionLinks() async throws {
        let transport = StubTransport { _ in
            Data(#"{"content":{"areaPageLinksArea":{"areaPageLinks":[{"areaName":"Abisko","areaId":1,"risk":3,"url":"/abisko","riskText":"Warning"},{"areaName":"Other","areaId":0,"risk":0,"url":"/"}]}}}"#.utf8)
        }
        let regions = try await LavinprognoserApiClient(transport: transport).loadRegions()
        #expect(regions.count == 1)
        #expect(regions.first?.Id == Country.syntheticId(from: 1))
        #expect(regions.first?.AvalancheWarningList.first?.DangerLevel == .level3)
    }

    @Test func missingHistoricalDayDoesNotDiscardCurrentForecast() async throws {
        let date = Date(year: 2026, month: 2, day: 21, hour: 12)
        let transport = StubTransport { request in
            guard request.url?.query == nil || request.url?.query?.contains("2026-02-21") == true else { throw TestFailure.offline }
            return Data(#"{"content":{"forecast":{"id":123,"risk":3,"areaId":1,"validFrom":"Friday 20/02-2026 18:00","validTo":"Saturday 21/02-2026 18:00","publishedDate":"2026-02-20","location":"Abisko","assessmentContent":"<p>Wind &amp; snow</p><script>hidden</script>"}}}"#.utf8)
        }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { date })
            .loadWarningsDetailed(regionId: 100001, daysBefore: 2)
        #expect(warnings.count == 1)
        #expect(warnings.first?.MainText == "Wind & snow")
        #expect(warnings.first?.DangerLevel == .level3)
        #expect(await transport.requests.count == 4)
    }

    /// Siri can ask in a different language from the app's (iOS 27).
    @Test(arguments: [(VarsomApiClient.Language.english, "/en/current-avalanche-bulletins/"),
                      (.norwegian, "/oversikt-alla-omraden/")])
    func requestedLanguageSelectsBulletinEndpoint(lang: VarsomApiClient.Language, path: String) async throws {
        let date = Date(year: 2026, month: 2, day: 21, hour: 12)
        let transport = StubTransport { _ in
            Data(#"{"content":{"forecast":{"id":123,"risk":3,"areaId":1,"validFrom":"Friday 20/02-2026 18:00","validTo":"Saturday 21/02-2026 18:00","publishedDate":"2026-02-20","location":"Abisko","assessmentContent":"<p>Text</p>"}}}"#.utf8)
        }
        _ = try await LavinprognoserApiClient(transport: transport, now: { date })
            .loadWarningsDetailed(lang: lang, regionId: 100001, daysBefore: 0)
        let urls = await transport.requests.compactMap { $0.url?.absoluteString }
        #expect(!urls.isEmpty)
        // The bare domain redirects here, which would add a request each time.
        #expect(urls.allSatisfy { $0.hasPrefix("https://www.lavinprognoser.se" + path) })
    }

    @Test("A region without an English page uses its Swedish bulletin")
    func swedishOnlyRegionFallsBackToSwedish() async throws {
        let date = Date(year: 2026, month: 12, day: 30, hour: 12)
        let transport = StubTransport(statusFor: { $0.url?.path().hasPrefix("/en/") == true ? 404 : 200 }) { _ in
            Data(#"{"content":{"forecast":{"id":17502,"risk":2,"areaId":24,"validFrom":"tisdag 29-12-2026 18:00","validTo":"onsdag 30-12-2026 18:00","publishedDate":"2026-12-29","location":"Skäcker - och Offerdalsfjällen ","assessmentContent":"<p>Drevsnö</p>"}}}"#.utf8)
        }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { date })
            .loadWarningsDetailed(lang: .english, regionId: 100024, daysBefore: 0)
        let warning = try #require(warnings.first)
        #expect(warnings.count == 1)
        #expect(warning.DangerLevel == .level2)
        #expect(warning.RegionName == "Skäcker- och Offerdalsfjällen")
        // VoiceOver and the web link follow the text's language, not the app's.
        #expect(warning.textLanguageCode == "sv")
        #expect(warning.VarsomUrl.absoluteString
            == "https://www.lavinprognoser.se/oversikt-alla-omraden/skacker-och-offerdal/?forecast_date=2026-12-30")
    }

    @Test func missingEnglishBulletinDoesNotRequestTheSwedishPage() async throws {
        let transport = StubTransport { _ in Data(#"{"content":{"forecast":null}}"#.utf8) }
        let warnings = try await LavinprognoserApiClient(transport: transport)
            .loadWarningsDetailed(lang: .english, regionId: 100001, daysBefore: 0)
        #expect(warnings.isEmpty)
        #expect(await transport.requests.allSatisfy { $0.url?.path().hasPrefix("/en/") == true })
    }

    @Test func everySwedishRegionHasAnAddressAndAMapShape() throws {
        let ids = Set(RegionOption.swedenRegions.map(\.id))
        #expect(Set(Country.swedishAreaSlugs.keys.map(Country.syntheticId)) == ids)
        let data = try #require(RegionGeoData.load())
        #expect(Set(data.features.filter { $0.country == "sweden" }.map(\.id)) == ids)
        // The provider's own map marker for the region, and a point
        // between the regions that Södra Jämtlandsfjällen's current border covers.
        #expect(data.containingRegion(at: Location2D(latitude: 63.824, longitude: 13.163))?.id == 100024)
        #expect(data.containingRegion(at: Location2D(latitude: 63.51, longitude: 12.4))?.id == 100003)
    }

    @Test func cancellationIsNotConvertedToMissingForecast() async {
        let client = LavinprognoserApiClient(transport: StubTransport { _ in throw CancellationError() })
        await #expect(throws: CancellationError.self) { try await client.loadWarningsDetailed(regionId: 100001, daysBefore: 2) }
    }

    @Test("A missing active bulletin is an empty forecast, not a failed request", arguments: [200, 404])
    func noActiveBulletin(status: Int) async throws {
        let transport = StubTransport(status: status) { _ in
            Data(#"{"content":{"forecast":null,"missingForecast":{"title":"Missing forecast"}}}"#.utf8)
        }
        let warnings = try await LavinprognoserApiClient(transport: transport)
            .loadWarningsDetailed(regionId: 100003, daysBefore: 3)
        #expect(warnings.isEmpty)
    }

    @Test("A seasonal notice outside the daily window produces an unavailable forecast")
    func seasonalNoticeIsNotAServiceError() async throws {
        // Shape of Södra Jämtlandsfjällen's active response on 29 November 2026.
        let now = try #require(ISO8601DateFormatter().date(from: "2026-11-29T12:00:00Z"))
        let transport = StubTransport { _ in
            Data(#"{"content":{"forecast":{"id":17311,"risk":0,"areaId":3,"validFrom":"Thursday 22/10-2026 08:00","validTo":"Tuesday 15/12-2026 18:00","publishedDate":"2026-11-24","location":"Södra Jämtlandsfjällen","assessmentContent":"No rating of avalanche danger level"}}}"#.utf8)
        }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { now })
            .loadWarningsDetailed(regionId: 100003, daysBefore: 3)
        #expect(warnings.isEmpty)
    }

    @Test func negativeHistoryDoesNotCreateInvalidRange() async {
        let transport = StubTransport { _ in throw TestFailure.offline }
        let client = LavinprognoserApiClient(transport: transport)
        await #expect(throws: TestFailure.offline) {
            try await client.loadWarningsDetailed(regionId: 100001, daysBefore: -3)
        }
        #expect(await transport.requests.count == 2)
    }

    @Test func activeForecastFailureIsNotHiddenBySuccessfulHistory() async {
        let date = ForecastSelection.calendar(regionID: 100001).date(from: DateComponents(year: 2026, month: 2, day: 21, hour: 19))!
        let transport = StubTransport { request in
            guard request.url?.query != nil else { throw TestFailure.offline }
            return Data(#"{"content":{"forecast":{"id":123,"risk":3,"areaId":1,"validFrom":"Friday 20/02-2026 18:00","validTo":"Saturday 21/02-2026 18:00","publishedDate":"2026-02-20","location":"Abisko"}}}"#.utf8)
        }
        let client = LavinprognoserApiClient(transport: transport, now: { date })
        await #expect(throws: TestFailure.offline) {
            try await client.loadWarningsDetailed(regionId: 100001, daysBefore: 2)
        }
    }

    @Test func eveningForecastIncludesTomorrowAndDeduplicatesCurrentDay() async throws {
        let date = ForecastSelection.calendar(regionID: 100001).date(from: DateComponents(year: 2026, month: 2, day: 21, hour: 19))!
        let transport = StubTransport { request in
            let tomorrow = request.url?.query == nil
            let id = tomorrow ? 124 : 123
            let from = tomorrow ? "Saturday 21/02-2026 18:00" : "Friday 20/02-2026 18:00"
            let to = tomorrow ? "Sunday 22/02-2026 18:00" : "Saturday 21/02-2026 18:00"
            return try JSONSerialization.data(withJSONObject: ["content": ["forecast": [
                "id": id, "risk": 3, "areaId": 1, "validFrom": from, "validTo": to,
                "publishedDate": "2026-02-21", "location": "Abisko"
            ]]])
        }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { date })
            .loadWarningsDetailed(regionId: 100001, daysBefore: 2)
        #expect(warnings.count == 2)
        #expect(ForecastSelection.warning(in: warnings.map(\.summary), day: .today, at: date)?.RegId == 100125)
        #expect(ForecastSelection.warning(in: warnings.map(\.summary), day: .tomorrow, at: date)?.RegId == 100125)
    }

    /// Days without a bulletin, such as before the archive starts, have a null forecast.
    @Test func dayWithoutBulletinIsNotFoundButChangedResponseIsAnError() async {
        let date = Date(year: 2015, month: 2, day: 1, hour: 12)
        let missing = LavinprognoserApiClient(transport: StubTransport { _ in
            Data(#"{"content":{"forecast":null,"missingForecast":{"title":"Missing forecast"}}}"#.utf8)
        })
        await #expect(throws: LavinprognoserApiClient.LavinError.notFound) {
            try await missing.loadWarningDetailed(lang: .english, regionId: 100001, date: date)
        }
        let changed = LavinprognoserApiClient(transport: StubTransport { _ in Data(#"{"content":{}}"#.utf8) })
        await #expect(throws: DecodingError.self) {
            try await changed.loadWarningDetailed(lang: .english, regionId: 100001, date: date)
        }
    }

    @Test func activeEndpointCannotIntroduceBulletinsOutsideTheRequestedWindow() async throws {
        let date = ForecastSelection.calendar(regionID: 100001).date(from: DateComponents(year: 2026, month: 2, day: 21, hour: 12))!
        let transport = StubTransport { request in
            let active = request.url?.query == nil
            let from = active ? "Thursday 29/10-2026 18:00" : "Friday 20/02-2026 18:00"
            let to = active ? "Friday 30/10-2026 18:00" : "Saturday 21/02-2026 18:00"
            return try JSONSerialization.data(withJSONObject: ["content": ["forecast": [
                "id": active ? 124 : 123, "risk": 3, "areaId": 1, "validFrom": from, "validTo": to,
                "publishedDate": active ? "2026-10-29" : "2026-02-20", "location": "Abisko"
            ]]])
        }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { date })
            .loadWarningsDetailed(regionId: 100001, daysBefore: 2)
        #expect(warnings.map(\.RegId) == [100124])
    }

    // MARK: - Split regions

    /// Södra Jämtlandsfjällen's pages in the last days of December 2026: one
    /// bulletin until the 28th, separate western and eastern bulletins after that.
    private struct SplitRegion: Sendable {
        /// Forecast day on each part's undated page. They differ for a while
        /// around the 18:00 changeover.
        var activeWest = 30
        var activeEast = 30

        func body(for request: URLRequest) throws -> Data {
            let url = try #require(request.url)
            let english = url.path().hasPrefix("/en/")
            let day = url.query.flatMap { Int($0.suffix(2)) }
            let content: [String: Any]
            if url.path().contains("-vast") {
                content = ["forecast": forecast(day: day ?? activeWest, risk: 2, area: 12, english: english)]
            } else if url.path().contains("-ost") {
                content = ["forecast": forecast(day: day ?? activeEast, risk: 1, area: 14, english: english)]
            } else if let day, day <= 28 {
                content = ["forecast": forecast(day: day, risk: 3, area: 3, english: english), "subForecastPageLinks": []]
            } else {
                let base = english ? "/en/current-avalanche-bulletins" : "/oversikt-alla-omraden"
                // The provider's English names repeat the region, with uneven spaces.
                content = ["forecast": NSNull(), "subForecastPageLinks": [
                    link(12, english ? "Södra Jämtlandsfjällen West" : "Västra delområdet", "Åre, Storulvån, Sylarna", 2,
                         base + "/sodra_jamtlandsfjallen/sodra-jamtlandsfjallen-vast/?forecast_date=2026-03-19"),
                    link(14, english ? "Södra Jämtlandsfjällen  East" : "Östra delområdet", "Bydalen, Oviksfjällen", 1,
                         base + "/sodra_jamtlandsfjallen/sodra-jamtlandsfjallen--ost/"),
                ]]
            }
            return try JSONSerialization.data(withJSONObject: ["content": content])
        }

        private func link(_ id: Int, _ name: String, _ areas: String, _ risk: Int, _ url: String) -> [String: Any] {
            ["areaId": id, "areaName": name, "areas": areas, "risk": risk, "url": url]
        }

        private func forecast(day: Int, risk: Int, area: Int, english: Bool) -> [String: Any] {
            let from = String(format: "%02d", day - 1), to = String(format: "%02d", day)
            let weekdays = english
                ? [27: "Sunday", 28: "Monday", 29: "Tuesday", 30: "Wednesday"]
                : [27: "söndag", 28: "måndag", 29: "tisdag", 30: "onsdag"]
            return ["id": 17_000 + day * 10 + area, "risk": risk, "areaId": area,
                    "riskLabel": english ? "Level \(risk)" : "Nivå \(risk)",
                    "validFrom": "\(weekdays[day - 1] ?? "") \(from)/12-2026 18:00",
                    "validTo": "\(weekdays[day] ?? "") \(to)/12-2026 18:00",
                    "publishedDate": "2026-12-\(from)", "location": "S Jämtland", "assessmentContent": "<p>Text \(area)</p>"]
        }
    }

    private static let splitEvening = ForecastSelection.calendar(regionID: 100003)
        .date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 19))!

    @Test("A split region has one warning per day with each part's own bulletin")
    func splitRegionKeepsEveryPart() async throws {
        let transport = StubTransport { try SplitRegion().body(for: $0) }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { Self.splitEvening })
            .loadWarningsDetailed(lang: .english, regionId: 100003, daysBefore: 1)
        #expect(warnings.map(\.forecastDateIdentifier) == ["2026-12-28", "2026-12-29", "2026-12-30"])
        #expect(warnings.map { $0.Parts?.count } == [nil, 2, 2])
        #expect(Set(warnings.map(\.RegId)).count == 3)

        let tomorrow = try #require(warnings.last)
        #expect(tomorrow.RegionName == "Södra Jämtlandsfjällen")
        #expect(tomorrow.DangerLevel == .level2)
        #expect(tomorrow.MainText == "West: 2, Level 2. East: 1, Level 1. West: Text 12 East: Text 14")
        #expect(tomorrow.summary.partLevels == ["West 2", "East 1"])

        let parts = tomorrow.forecasts
        #expect(parts.map(\.DangerLevel) == [.level2, .level1])
        #expect(parts.map(\.MainText) == ["Text 12", "Text 14"])
        #expect(parts.map { $0.Part?.name } == ["West", "East"])
        // The IDs find each part's border on the map.
        #expect(parts.map { $0.Part?.id } == [100012, 100014])
        #expect(RegionGeoData.load()?.parts[100003]?.map(\.id) == [100012, 100014])
        #expect(parts.map { $0.Part?.places } == ["Åre, Storulvån, Sylarna", "Bydalen, Oviksfjällen"])
        #expect(parts.allSatisfy { $0.RegionName == "Södra Jämtlandsfjällen" })
        // The link's old date is replaced by the bulletin's.
        #expect(parts.first?.Part?.url?.absoluteString == "https://www.lavinprognoser.se/en/current-avalanche-bulletins"
            + "/sodra_jamtlandsfjallen/sodra-jamtlandsfjallen-vast/?forecast_date=2026-12-30")
        let requested = await transport.requests.compactMap { $0.url?.absoluteString }
        #expect(!requested.contains { $0.contains("2026-03-19") })
    }

    @Test func swedishPartNamesHaveAShortForm() async throws {
        let warning = try await LavinprognoserApiClient(
            transport: StubTransport { try SplitRegion().body(for: $0) }, now: { Self.splitEvening })
            .loadWarningDetailed(lang: .norwegian, regionId: 100003, date: Self.splitEvening)
        #expect(warning.forecastDateIdentifier == "2026-12-29")
        #expect(warning.forecasts.map { $0.Part?.name } == ["Västra delområdet", "Östra delområdet"])
        #expect(warning.summary.partLevels == ["Västra 2", "Östra 1"])
        #expect(warning.textLanguageCode == "sv")
    }

    @Test("Around the changeover, a part that isn't published yet is listed as not assessed")
    func partsOnDifferentDaysStaySeparate() async throws {
        let transport = StubTransport { try SplitRegion(activeWest: 30, activeEast: 29).body(for: $0) }
        let warnings = try await LavinprognoserApiClient(transport: transport, now: { Self.splitEvening })
            .loadWarningsDetailed(lang: .english, regionId: 100003, daysBefore: 0)
        #expect(warnings.map(\.forecastDateIdentifier) == ["2026-12-29", "2026-12-30"])
        // Today is complete on its own page, although the active page lacks the west.
        #expect(warnings.first?.forecasts.map(\.DangerLevel) == [.level2, .level1])
        #expect(warnings.last?.forecasts.map(\.DangerLevel) == [.level2, .unknown])
        #expect(warnings.last?.MainText == "West: 2, Level 2. East: Not assessed. West: Text 12")
    }

    @Test("A part that fails to load fails the refresh, so the saved forecast is kept")
    func failedPartIsNeverLeftOut() async {
        let transport = StubTransport { request in
            if request.url?.path().contains("-ost") == true { throw TestFailure.offline }
            return try SplitRegion().body(for: request)
        }
        await #expect(throws: TestFailure.offline) {
            try await LavinprognoserApiClient(transport: transport, now: { Self.splitEvening })
                .loadWarningsDetailed(lang: .english, regionId: 100003, daysBefore: 0)
        }
    }

    @Test func missingEnglishPartUsesTheSwedishBulletins() async throws {
        let transport = StubTransport(statusFor: { request in
            let path = request.url?.path() ?? ""
            return path.hasPrefix("/en/") && path.contains("-ost") ? 404 : 200
        }) { try SplitRegion().body(for: $0) }
        let warning = try await LavinprognoserApiClient(transport: transport, now: { Self.splitEvening })
            .loadWarningDetailed(lang: .english, regionId: 100003, date: Self.splitEvening)
        #expect(warning.forecasts.map { $0.Part?.name } == ["Västra delområdet", "Östra delområdet"])
        #expect(warning.forecasts.allSatisfy { $0.textLanguageCode == "sv" })
    }

    @Test func splitRegionSurvivesTheCache() async throws {
        let directory = TemporaryDirectory()
        let cache = CacheService(directory: directory.url)
        let warnings = try await LavinprognoserApiClient(
            transport: StubTransport { try SplitRegion().body(for: $0) }, now: { Self.splitEvening })
            .loadWarningsDetailed(lang: .english, regionId: 100003, daysBefore: 1)
        await cache.saveWarningsDetailed(warnings, regionId: 100003)
        let saved = try #require(await cache.loadWarningsDetailed(regionId: 100003)?.data)
        #expect(saved.map { $0.Parts?.map(\.MainText) } == warnings.map { $0.Parts?.map(\.MainText) })
        #expect(saved.last?.Parts?.map(\.Part) == warnings.last?.Parts?.map(\.Part))
    }

    /// Links come from the provider's data; requests must stay on its host.
    @Test(arguments: ["https://example.com/a/", "//example.com/a/", "a/b/", ""])
    func partLinksCannotLeaveTheProvidersHost(path: String) {
        let url = LavinprognoserApiClient.url(path: path, file: "index.json", query: nil)
        #expect(url == nil || url?.host() == "www.lavinprognoser.se")
    }
}
