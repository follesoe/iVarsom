import Foundation
import Testing

@testable import Skredvarsel

struct LavinprognoserMapperTests {
    private func forecast(validTo: String = "Saturday 21/02-2026 18:00", published: String = "2026-02-20") throws
        -> LavinprognoserResponse.LavinForecast
    {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": 123, "risk": 3, "areaId": 1,
            "validFrom": "Friday 20/02-2026 18:00", "validTo": validTo, "publishedDate": published,
            "location": "Abisko", "assessmentContent": "<p>Wind &amp; snow</p><!-- hidden --><script>hidden</script>",
        ])
        return try JSONDecoder().decode(LavinprognoserResponse.LavinForecast.self, from: data)
    }

    @Test(arguments: ["Saturday 21/02-2026 18:00", "lördag 21/02-2026 18:00", "lørdag 21/02-2026 18:00"])
    func localizedForecastDatesHaveSameDisplayDay(validTo: String) throws {
        let warning = LavinprognoserMapper(date: Fixtures.date, languageKey: 2)
            .warning(from: try forecast(validTo: validTo), regionId: 100001)
        #expect(Calendar.current.isDate(warning.ValidFrom, inSameDayAs: Date(year: 2026, month: 2, day: 21)))
        #expect(warning.MainText == "Wind & snow")
        #expect(warning.LangKey == 2)
    }

    @Test func overviewNamesLoseTheProvidersExtraSpaces() throws {
        let overview = try JSONDecoder().decode(LavinprognoserResponse.OverviewResponse.self, from: Data(
            #"{"content":{"areaPageLinksArea":{"areaPageLinks":[{"areaName":"Skäcker-  och Offerdalsfjällen","areaId":24,"risk":2,"url":"/"},{"areaName":"Abisko- och Riksgränsenfjällen","areaId":2,"risk":0,"url":"/"}]}}}"#.utf8))
        let regions = LavinprognoserMapper(date: Fixtures.date, languageKey: 3).regions(from: overview)
        #expect(regions.map(\.Name) == ["Skäcker- och Offerdalsfjällen", "Abisko- och Riksgränsenfjällen"])
        #expect(regions.map(\.id) == [100024, 100002])
    }

    @Test("The overview uses the parts' levels when a region has none of its own")
    func overviewShowsHighestLevelOfASplitRegion() throws {
        let overview = try JSONDecoder().decode(LavinprognoserResponse.OverviewResponse.self, from: Data(#"""
            {"content":{"areaPageLinksArea":{"areaPageLinks":[
            {"areaName":"Västra Härjedalsfjällen","areaId":7,"risk":0,"riskText":"Not assessed","url":"/","areaSubPageLinks":[
            {"areaName":"Västra Härjedalsfjällen Northwest","areaId":22,"risk":1,"riskText":"Low","url":"/","areaSubPageLinks":[]},
            {"areaName":"Västra Härjedalsfjällen  South","areaId":23,"risk":3,"riskText":"Considerable","url":"/","areaSubPageLinks":[]}]},
            {"areaName":"Kebnekaisefjällen","areaId":8,"risk":0,"riskText":"Not assessed","url":"/","areaSubPageLinks":[]},
            {"areaName":"Västra Vindelfjällen","areaId":1,"risk":2,"riskText":"Moderate","url":"/","areaSubPageLinks":null}]}}}
            """#.utf8))
        let warnings = LavinprognoserMapper(date: Fixtures.date, languageKey: 2).regions(from: overview)
            .compactMap(\.AvalancheWarningList.first)
        #expect(warnings.map(\.DangerLevel) == [.level3, .unknown, .level2])
        #expect(warnings.map(\.partLevels) == [["Northwest 1", "South 3"], nil, nil])
        #expect(warnings[0].Parts?.map { $0.Part?.id } == [100022, 100023])
        #expect(warnings.map(\.MainText) == ["Northwest: 1, Low. South: 3, Considerable.", "Not assessed", "Moderate"])
    }

    /// The provider spells the region differently in the English part names.
    @Test func abiskosEnglishPartNamesAreShort() throws {
        let overview = try JSONDecoder().decode(LavinprognoserResponse.OverviewResponse.self, from: Data(#"""
            {"content":{"areaPageLinksArea":{"areaPageLinks":[
            {"areaName":"Abisko/Riksgränsfjällen","areaId":2,"risk":0,"url":"/","areaSubPageLinks":[
            {"areaName":"Abisko/Riksgränsen West","areaId":15,"risk":3,"url":"/"},
            {"areaName":"Abisko-Riksgränsen East","areaId":16,"risk":2,"url":"/"}]}]}}}
            """#.utf8))
        let warning = LavinprognoserMapper(date: Fixtures.date, languageKey: 2).regions(from: overview)
            .first?.AvalancheWarningList.first
        #expect(warning?.partLevels == ["West 3", "East 2"])
    }

    @Test func invalidDatesUseInjectedClock() throws {
        let date = Date(year: 2026, month: 2, day: 21, hour: 12)
        let warning = LavinprognoserMapper(date: date, languageKey: 3)
            .warning(from: try forecast(validTo: "invalid", published: "invalid"), regionId: 100001)
        #expect(warning.PublishTime == date)
        #expect(warning.ValidFrom == Calendar.current.date(byAdding: .day, value: 1, to: date))
    }

    @Test func actualValidityIsPreservedSeparatelyFromDisplayDay() throws {
        let warning = LavinprognoserMapper(date: Fixtures.date, languageKey: 3)
            .warning(from: try forecast(), regionId: 100001)
        let expected = try #require(ISO8601DateFormatter().date(from: "2026-02-20T17:00:00Z"))
        #expect(warning.BulletinValidFrom == expected)
        #expect(warning.summary.validityStart == expected)
        #expect(warning.ValidFrom == warning.ValidTo)
    }
}
