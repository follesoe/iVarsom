import Foundation
import Testing

@testable import Skredvarsel

struct IcelandTests {
    // Wire shape captured from IMO's Tröllaskagi bulletin on 20 November 2026.
    // Shortened prose keeps the fixture focused on the contract and time semantics.
    static let json = #"""
    {"regionId":"TN","regionName":"Tröllaskagi, utanverður","keypoints":"Wind slabs in gullies.",
     "recentAvalanches":"A small slab was observed.","weatherForecast":"Cold and light winds.",
     "snowpack":"Persistent weak layers.","createdAt":"2026-11-19T13:19:34.111275",
     "validFrom":"2026-11-18T00:00:00","validTo":"2026-11-21T00:00:00",
     "problems":[{"type":"WindDrift","height":"All","heightMeters":0,"aspectFrom":"Nw","aspectTo":"Sw",
                  "probability":"Possible","size":2,"description":"Avoid loaded gullies."}],
     "dangers":{"2026-11-14T00:00:00":"ModerateToPoor","2026-11-18T00:00:00":"StableToModerate",
                "2026-11-19T00:00:00":"StableToModerate","2026-11-20T00:00:00":"StableToModerate",
                "2026-11-21T00:00:00":"Stable"}}
    """#

    static func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    private var now: Date { Self.date("2026-11-20T12:00:00Z") }

    private func warnings(json: String = Self.json, language: VarsomApiClient.Language = .english) throws
        -> [AvalancheWarningDetailed]
    {
        let response = try JSONDecoder().decode(IcelandResponse.Detail.self, from: Data(json.utf8))
        return try IcelandMapper(language: language).warnings(
            from: response, regionID: 200002,
            from: Self.date("2026-11-10T12:00:00Z"), to: Self.date("2026-11-25T12:00:00Z"))
    }

    @Test func onlyDaysCoveredByThePublishedRevisionHaveDetails() throws {
        let values = try warnings()
        #expect(values.map(\.forecastDateIdentifier) == ["2026-11-19", "2026-11-20", "2026-11-21"])
        #expect(Set(values.map(\.RegId)).count == 3)
        #expect(values[0].PublishTime.timeIntervalSince(Self.date("2026-11-19T13:19:34Z")) > 0.11)
        #expect(values.last?.validityEnd == Self.date("2026-11-22T00:00:00Z"))
        #expect(values.first?.MountainWeather?.Comment == "Cold and light winds.")
        #expect(values.first?.snowpackNotes.map(\.text) == ["Persistent weak layers.", "A small slab was observed."])
    }

    @Test func widgetChangesAtIcelandicMidnightAndExpiresAfterLastDay() throws {
        let values = try warnings().map(\.summary)
        #expect(ForecastSelection.warning(in: values, day: .today, at: now)?.DangerLevel == .level2)
        #expect(ForecastSelection.warning(in: values, day: .tomorrow, at: now)?.DangerLevel == .level1)
        #expect(ForecastSelection.warning(in: values, day: .today, at: Self.date("2026-11-21T00:00:00Z"))?.DangerLevel == .level1)
        #expect(ForecastSelection.warning(in: values, day: .today, at: Self.date("2026-11-22T00:00:00Z")) == nil)
        #expect(ForecastSelection.warning(in: values, day: .today, at: Self.date("2026-11-19T12:00:00Z")) == nil)
        #expect(ForecastSelection.calendar(regionID: 200002).timeZone.secondsFromGMT(for: Self.date("2026-07-01T12:00:00Z")) == 0)
    }

    @Test func noForecastDoesNotInventABulletinOrFillMissingDays() throws {
        let json = Self.json.replacingOccurrences(of: "StableToModerate", with: "NoForecast")
        let values = try warnings(json: json)
        #expect(values.map(\.forecastDateIdentifier) == ["2026-11-21"])
        #expect(try warnings(json: json.replacingOccurrences(of: "\"Stable\"", with: "\"NoForecast\"")).isEmpty)
    }

    @Test(arguments: ["2026-11-20T00:15:00Z", "2026-11-20T12:00:00Z"])
    func multiDayBulletinDoesNotTriggerOverduePublicationRetries(downloadTime: String) throws {
        let downloadedAt = Self.date(downloadTime)
        let next = ForecastRefreshPolicy.nextRefresh(warnings: try warnings().map(\.summary), downloadedAt: downloadedAt)
        #expect(next == downloadedAt.addingTimeInterval(4 * 60 * 60))
    }

    @Test func refreshStillHonorsDailyExpiryAndRetriesAnExpiredBulletin() throws {
        let values = try warnings().map(\.summary)
        #expect(ForecastRefreshPolicy.nextRefresh(warnings: values, downloadedAt: Self.date("2026-11-20T23:30:00Z"))
            == Self.date("2026-11-21T00:00:00Z"))
        #expect(ForecastRefreshPolicy.nextRefresh(warnings: values, downloadedAt: Self.date("2026-11-22T12:00:00Z"))
            == Self.date("2026-11-22T13:00:00Z"))
    }

    @Test func missingPublicationDeadlineSurvivesTheFormattedDiskCache() async throws {
        let directory = TemporaryDirectory()
        let cache = CacheService(directory: directory.url)
        await cache.saveWarningsDetailed(try warnings(), regionId: 200002)
        let restored = try #require(await cache.loadWarningsDetailed(regionId: 200002)?.data)
        #expect(restored.count == 3)
        #expect(ForecastRefreshPolicy.nextRefresh(warnings: restored.map(\.summary), downloadedAt: now)
            == now.addingTimeInterval(4 * 60 * 60))
    }

    @Test(arguments: [VarsomApiClient.Language.english, .icelandic])
    func watchProblemDetailIncludesProviderDescriptionOnlyOnce(language: VarsomApiClient.Language) throws {
        let problem = try #require(warnings(language: language).first?.AvalancheProblems?.first)
        // These are the two consecutive text fields rendered by the Watch detail.
        let text = [problem.TriggerSenitivityPropagationDestuctiveSizeText, problem.AvalCauseName].joined(separator: "\n")
        #expect(text.components(separatedBy: "Avoid loaded gullies.").count - 1 == 1)
    }

    @Test func mapsAllDangerLevelsAndRejectsUnknownValues() throws {
        for (offset, value) in ["Stable", "StableToModerate", "ModerateToPoor", "Poor", "Unstable"].enumerated() {
            #expect(try IcelandMapper.dangerLevel(value)?.rawValue == String(offset + 1))
        }
        #expect(throws: (any Error).self) { try IcelandMapper.dangerLevel("ChangedContract") }
        #expect(throws: (any Error).self) { try IcelandMapper.date("not a timestamp") }
    }

    @Test func aspectRangesWrapClockwiseAndKeepBothEndpoints() throws {
        #expect(try IcelandMapper.aspects(from: "Nw", to: "Sw") == "11111101")
        #expect(try IcelandMapper.aspects(from: "Nw", to: "Ne") == "11000001")
        #expect(try IcelandMapper.aspects(from: "S", to: "S") == "00001000")
        #expect(throws: (any Error).self) { try IcelandMapper.aspects(from: "?", to: "S") }
    }

    @Test func allElevationProblemsAndIcelandicTextArePreserved() throws {
        let value = try #require(warnings(language: .icelandic).first)
        let problem = try #require(value.AvalancheProblems?.first)
        #expect(problem.ExposedHeightFill == 5)
        #expect(problem.ValidExpositions == "11111101")
        #expect(problem.AvalancheProblemTypeName == "Skafsnjór")
        #expect(problem.TriggerSenitivityPropagationDestuctiveSizeText.contains("Stærð 2 af 5"))
        #expect(problem.TriggerSenitivityPropagationDestuctiveSizeText.contains("Avoid loaded gullies."))
        #expect(value.textLanguageCode == "is")
        #expect(value.VarsomUrl.absoluteString == "https://www.vedur.is/snjoflod/svaedi/TN/")
    }

    @Test(arguments: ["Above", "Below"]) func numericElevationIsNotTreelineBased(height: String) throws {
        let json = Self.json.replacingOccurrences(of: "\"All\"", with: "\"\(height)\"")
            .replacingOccurrences(of: "\"heightMeters\":0", with: "\"heightMeters\":750")
        let problem = try #require(warnings(json: json).first?.AvalancheProblems?.first)
        #expect(problem.ExposedHeight1 == 750)
        #expect(problem.ExposedHeight2 == 750)
        #expect(problem.ExposedHeightFill == (height == "Above" ? 1 : 2))
    }

    @Test(arguments: [VarsomApiClient.Language.english, .norwegian, .icelandic])
    func requestLanguageHeadersAndDownloadTime(language: VarsomApiClient.Language) async throws {
        let transport = StubTransport { _ in Data(Self.json.utf8) }
        let date = now
        let client = IcelandApiClient(transport: transport, now: { date })
        let values = try await client.loadWarningsDetailed(lang: language, regionId: 200002, from: date, to: date)
        let request = try #require(await transport.requests.first)
        #expect(request.url?.host() == "www.vedur.is")
        #expect(request.url?.query == (language == .icelandic ? "lang=is" : "lang=en"))
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Skredvarsel/") == true)
        #expect(values.count == 1)
        #expect(values.first?.DownloadedAt == date)
        #expect(values.first?.LangKey == (language == .icelandic ? 4 : 2))
    }

    @Test func emptyResponseIsNoForecastButErrorsFailRefresh() async throws {
        let date = now
        let empty = IcelandApiClient(transport: StubTransport { _ in Data("{}".utf8) })
        #expect(try await empty.loadWarningsDetailed(lang: .english, regionId: 200002, from: date, to: date).isEmpty)
        for body in ["{\"dangers\":{}}", Self.json.replacingOccurrences(of: "\"TN\"", with: "\"SV\"")] {
            let client = IcelandApiClient(transport: StubTransport { _ in Data(body.utf8) })
            await #expect(throws: (any Error).self) {
                try await client.loadWarningsDetailed(lang: .english, regionId: 200002, from: date, to: date)
            }
        }
        let client = IcelandApiClient(transport: StubTransport(status: 503) { _ in Data(Self.json.utf8) })
        await #expect(throws: (any Error).self) {
            try await client.loadWarningsDetailed(lang: .english, regionId: 200002, from: date, to: date)
        }
    }

    /// Answer each region's request with its own bulletin, except the given codes.
    private func client(failing codes: Set<String>, error: (any Error)? = nil) -> IcelandApiClient {
        let date = now
        return IcelandApiClient(transport: StubTransport { request in
            let code = request.url!.lastPathComponent
            guard codes.contains(code) else {
                return Data(Self.json.replacingOccurrences(of: "\"TN\"", with: "\"\(code)\"").utf8)
            }
            if let error { throw error }
            return Data(Self.json.replacingOccurrences(of: "WindDrift", with: "ChangedContract")
                .replacingOccurrences(of: "\"TN\"", with: "\"\(code)\"").utf8)
        }, now: { date })
    }

    @Test func oneInvalidRegionKeepsTheOtherFour() async throws {
        let result = try await client(failing: ["SV"]).loadRegions(lang: .english)
        #expect(result.regions.map(\.id) == [200001, 200002, 200005, 200003])
        #expect(result.regions.allSatisfy { !$0.AvalancheWarningList.isEmpty })
        #expect(result.failedRegionIDs == [200004])
        #expect(try await client(failing: []).loadRegions(lang: .english).failedRegionIDs.isEmpty)
    }

    @Test func regionCatalogFailsWhenEveryRegionFailsOrIsCancelled() async {
        let all = Set(Country.icelandRegionCodes.values)
        await #expect(throws: IcelandApiClient.APIError.self) { try await client(failing: all).loadRegions(lang: .english) }
        await #expect(throws: CancellationError.self) {
            try await client(failing: ["SV"], error: URLError(.cancelled)).loadRegions(lang: .english)
        }
    }

    @MainActor @Test func failedRegionUsesOnlyUnexpiredSavedDaysAndStaysListed() async throws {
        let directory = TemporaryDirectory()
        let cache = CacheService(directory: directory.url)
        let today = ForecastSelection.calendar(regionID: 200004).startOfDay(for: now)
        func region(_ id: Int, days: [Int], danger: DangerLevel) -> RegionSummary {
            var region = Fixtures.region(id)
            region.AvalancheWarningList = days.map {
                Fixtures.warning(id, date: today.addingTimeInterval(Double($0) * 86400), danger: danger).summary
            }
            return region
        }
        let savedAt = now.addingTimeInterval(-6 * 3600)
        await cache.saveRegions([region(200004, days: [-1, 0], danger: .level4),
                                 region(200001, days: [0], danger: .level4)], country: .iceland, downloadedAt: savedAt)
        let iceland = StubIcelandClient(), date = now
        iceland.regions = .success([region(200001, days: [0], danger: .level2)])
        iceland.failedRegionIDs = [200004, 200005]
        let repository = WarningRepository(norway: StubNorwayClient(), sweden: StubSwedenClient(), iceland: iceland,
                                           cache: cache, language: { .english }, now: { date })

        let catalog = try await repository.loadRegions()
        #expect(!catalog.isEntirelyFresh)
        #expect(catalog.iceland.map(\.id) == [200004, 200001, 200005])
        // The restored region's age counts for the country, also in the next saved copy.
        #expect(catalog.savedAt(.iceland) == savedAt)
        #expect(catalog.savedAt(.norway) == nil)
        #expect(await cache.loadRegions(country: .iceland)?.cachedAt == savedAt)
        // The saved day still in effect remains; yesterday's level does not.
        #expect(catalog.iceland[0].AvalancheWarningList.map(\.ValidFrom) == [today])
        #expect(catalog.iceland[0].AvalancheWarningList.map(\.DangerLevel) == [.level4])
        #expect(catalog.iceland[1].AvalancheWarningList.map(\.DangerLevel) == [.level2])
        // Never saved: listed by its official name, without a danger level.
        #expect(catalog.iceland[2].Name == "Eyjafjörður, innanverður")
        #expect(catalog.iceland[2].AvalancheWarningList.isEmpty)
        // The merged catalog is saved, so a later total failure keeps every region.
        iceland.regions = .failure(TestFailure.offline)
        #expect(try await repository.loadRegions().iceland.map(\.id) == [200004, 200001, 200005])

        iceland.regions = .success([region(200001, days: [0], danger: .level2)])
        iceland.failedRegionIDs = []
        #expect(try await repository.loadRegions().isEntirelyFresh)
    }

    @Test func bundledPolygonsMatchEveryIcelandRegion() throws {
        let data = try #require(RegionGeoData.load())
        let iceland = data.features.filter { $0.country == "iceland" }
        #expect(Set(iceland.map(\.id)) == Set(RegionOption.icelandRegions.map(\.id)))
        #expect(iceland.flatMap(\.polygons).reduce(0) { $0 + $1.count } == 6434)
        for feature in iceland {
            #expect(feature.polygons.count == 1)
            let ring = try #require(feature.polygons.first)
            #expect(ring.first?.latitude == ring.last?.latitude)
            #expect(ring.first?.longitude == ring.last?.longitude)
        }
        let region = try #require(data.mapRegion(for: Set(iceland.map(\.id))))
        #expect(region.center.longitude < -13)
        #expect(data.findNearestRegion(at: Location2D(latitude: 66.15, longitude: -18.9))?.id == 200002)
    }

    @MainActor @Test func savedShortcutKeepsIcelandicBulletinLanguage() async throws {
        let iceland = StubIcelandClient()
        let directory = TemporaryDirectory()
        let query = AvalancheForecastEntity.Query(store: SharedForecastStore(directory: directory.url),
                                                  now: { Fixtures.date }) { language in
            WarningRepository(iceland: iceland, cache: nil, language: { language })
        }
        let day = AvalancheForecastEntity.dayFormat(regionID: 200002).format(Fixtures.date)
        let id = "200002|iceland-is|200002|\(day)"
        #expect(try await query.entities(for: [id]).map(\.id) == [id])
        #expect(iceland.requestedLanguages == [.icelandic])
    }

    @MainActor @Test func repositoryRoutesIcelandAndKeepsOtherCountriesWhenItFails() async throws {
        let norway = StubNorwayClient(), sweden = StubSwedenClient(), iceland = StubIcelandClient()
        iceland.regions = .success([Fixtures.region(200002)])
        let repository = WarningRepository(norway: norway, sweden: sweden, iceland: iceland,
                                          cache: nil, language: { .icelandic })
        #expect(try await repository.loadRegions().iceland.map(\.id) == [200002])
        let request = WarningRequest(regionID: 200002, date: now, daysBefore: 3, daysAfter: 2)
        #expect(try await repository.loadWarnings(request).warnings.first?.RegionId == 200002)
        #expect(try await repository.loadSummaries(request).first?.RegionId == 200002)
        #expect(try await repository.loadWarnings(on: now, regionID: 200002).first?.RegionId == 200002)
        #expect(iceland.requestedLanguages.allSatisfy { $0 == .icelandic })
        #expect(iceland.requestedRegionIDs == [200002, 200002, 200002])
        iceland.regions = .failure(TestFailure.offline)
        let catalog = try await repository.loadRegions()
        #expect(!catalog.norway.isEmpty && !catalog.sweden.isEmpty && catalog.iceland.isEmpty)
        #expect(!catalog.isEntirelyFresh)
    }
}
