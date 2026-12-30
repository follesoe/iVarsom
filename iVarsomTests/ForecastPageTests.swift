import Foundation
import SwiftUI
import Testing

@testable import Skredvarsel

/// What the forecast page says about problems, weather and days.
struct ForecastPageTests {
    @Test("Elevations in words, from the provider's symbol and heights", arguments: [
        (1, 500, 500, ExposedElevations.above(500)), (1, 0, 600, .above(600)), (2, 800, 0, .below(800)),
        (2, 1500, 900, .below(1500)), (3, 1200, 400, .aboveAndBelow(upper: 1200, lower: 400)),
        (4, 1200, 700, .between(lower: 700, upper: 1200)), (4, 700, 1200, .between(lower: 700, upper: 1200)),
        (1, 0, 0, .aboveTreeline), (2, 0, 0, .belowTreeline), (3, 0, 0, .aboveAndBelowTreeline),
        (4, 0, 0, .nearTreeline), (5, 0, 0, .all), (0, 0, 0, .aboveTreeline),
    ] as [(Int, Int, Int, ExposedElevations)])
    func elevations(fill: Int, height1: Int, height2: Int, expected: ExposedElevations) {
        #expect(ExposedElevations(fill: fill, height1: height1, height2: height2) == expected)
    }

    @Test func elevationBandsAreOrderedAndStayVisible() {
        #expect(ExposedElevations.above(1000).bands == [0.5...1])
        #expect(ExposedElevations.below(1000).bands == [0...0.5])
        #expect(ExposedElevations.between(lower: 500, upper: 1000).bands == [0.25...0.5])
        #expect(ExposedElevations.aboveAndBelow(upper: 1000, lower: 500).bands == [0...0.25, 0.5...1])
        #expect(ExposedElevations.aboveAndBelow(upper: 500, lower: 500).bands == [0...1])
        #expect(ExposedElevations.above(2400).bands == [0.92...1])
        #expect(ExposedElevations.below(50).bands == [0...0.08])
        #expect(ExposedElevations.above(500).descriptions == [String(localized: "Above \("500") meters")])
    }

    @Test("Aspects start where the exposed arc does, also when it crosses north", arguments: [
        ("11000111", [5, 6, 7, 0, 1]), ("11110001", [7, 0, 1, 2, 3]), ("00111110", [2, 3, 4, 5, 6]),
        ("11111111", [0, 1, 2, 3, 4, 5, 6, 7]), ("00000000", []),
    ] as [(String, [Int])])
    func aspectOrder(sectors: String, expected: [Int]) {
        #expect(ExposedAspects.order(sectors.map { $0 == "1" }) == expected)
    }

    @Test func aspectsInWords() {
        #expect(ExposedAspects.shortText([]) == String(localized: "No aspects exposed"))
        #expect(ExposedAspects.shortText(Array(repeating: true, count: 8)) == String(localized: "All aspects"))
        let label = ExposedAspects.accessibilityLabel([true, false, false, false, false, false, false, true])
        #expect(label.contains("\(String(localized: "NorthWest")), \(String(localized: "North"))"))
    }

    @MainActor
    @Test("The kind of avalanche is a line of its own", arguments: [
        ("Wind drifted snow (slab avalanches)", "Wind drifted snow", "Slab avalanches"),
        ("Glide avalanches", "Glide avalanches", nil), ("(slab)", "(slab)", nil), ("Snow ()", "Snow ()", nil),
    ] as [(String, String, String?)])
    func problemName(name: String, title: String, kind: String?) {
        let split = AvalancheProblem.splitName(name)
        #expect(split.title == title)
        #expect(split.kind == kind)
    }

    @Test func weatherLinesFollowTheProvidersOrder() throws {
        let json = #"{"Comment": null, "MeasurementTexts": [{"SortOrder": 30, "Text": "Breeze."}, {"SortOrder": 20, "Text": " "}, {"SortOrder": 10, "Text": "5 mm."}]}"#
        let weather = try JSONDecoder().decode(MountainWeather.self, from: Data(json.utf8))
        #expect(weather.measurements.map(\.Text) == ["5 mm.", "Breeze."])
        #expect(weather.Comment == nil)
    }

    @Test("Weather in another format doesn't hide the forecast", arguments: [
        #""Sunny""#, "[]", #"{"MeasurementTexts": "none"}"#, #"{"MeasurementTexts": [{"SortOrder": null}], "Comment": 4}"#,
    ])
    func unexpectedWeather(weather: String) throws {
        let warning = String(decoding: try Fixtures.json(Fixtures.warning()), as: UTF8.self)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .varsomDate
        let decoded = try decoder.decode(
            AvalancheWarningDetailed.self, from: Data((#"{"MountainWeather": \#(weather), "# + warning.dropFirst()).utf8))
        #expect(decoded.DangerLevel == .level3)
        #expect(decoded.MountainWeather?.measurements.isEmpty == true)
    }

    @Test func snowpackNotesSkipEmptyTexts() {
        var warning = Fixtures.warning()
        #expect(warning.snowpackNotes.isEmpty)
        warning.SnowSurface = "Dry snow.\n"
        warning.CurrentWeaklayers = " "
        warning.LatestAvalancheActivity = "One slab."
        #expect(warning.snowpackNotes.map(\.text) == ["Dry snow.", "One slab."])
        #expect(warning.snowpackNotes.map(\.heading) == [nil, String(localized: "Recent avalanches")])
    }

    @Test("Norwegian details stay Norwegian when the summary is in English")
    func detailsLanguage() {
        var warning = Fixtures.warning()
        warning.LangKey = 2
        #expect(warning.textLanguageCode == "en")
        #expect(warning.detailsLanguageCode == "nb")
        warning = Fixtures.warning(200001)
        warning.LangKey = 2
        #expect(warning.detailsLanguageCode == "en")
    }

    @Test func dayTitleNamesTheDaysAroundToday() {
        let day = Fixtures.date
        func title(_ offset: Double) -> String {
            ForecastSelection.dayTitle(day.addingTimeInterval(offset * 86400), regionID: 3003, now: day)
        }
        let today = ForecastSelection.dayLabel(day, regionID: 3003, now: day)
        #expect(title(0).hasPrefix("\(today), "))
        let later = ForecastSelection.dateText(day.addingTimeInterval(3 * 86400), regionID: 3003, style: .dateTime.weekday(.wide))
        #expect(title(3).lowercased().contains(later.lowercased()))
    }

    @Test("The level from the list keeps its parts and days")
    func overviewForecast() {
        let source = Fixtures.splitWarning().summary
        let warning = AvalancheWarningDetailed(overview: source)
        #expect(warning.summary == source)
        #expect(warning.AvalancheProblems == nil)
    }

    @Test("Only Sweden's region list lacks the publication time", arguments: [
        (3003, true), (200001, true), (100003, false), (100014, false),
    ])
    func publishTimeInOverview(regionID: Int, isKnown: Bool) {
        let warning = Fixtures.warning(regionID)
        #expect(warning.hasPublishTime(isOverview: true) == isKnown)
        #expect(warning.hasPublishTime(isOverview: false))
    }

    @Test("The list's day columns cover every region's days once, in order")
    func listDays() {
        let regions = [Fixtures.region(3003, days: [1, 0], danger: .level2),
                       Fixtures.region(3006, days: [0, 2], danger: .level3), Fixtures.region(3011)]
        let calendar = ForecastSelection.calendar(regionID: 3003)
        #expect(regions.forecastDays == [0, 1, 2].map {
            calendar.startOfDay(for: Fixtures.date.addingTimeInterval($0 * 86400))
        })
        #expect([RegionSummary]().forecastDays.isEmpty)
        #expect([Fixtures.region()].forecastDays.isEmpty)
    }

    @Test func listNamesEveryDayWithItsLevel() {
        let region = Fixtures.region(3003, days: [0, 1], danger: .level3)
        let days = region.spokenLevels.components(separatedBy: ", ")
        #expect(days.count == 2)
        #expect(Set(days).count == 2)
        #expect(days.allSatisfy { $0.hasSuffix(DangerLevel.level3.localizedName) })
        #expect(region.spokenName == region.Name)
    }

    @Test(arguments: ["en", "nb", "sv", "de", "es", "fr", "it", "is"])
    func directionLettersDiffer(language: String) throws {
        let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
        let letters = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"].map {
            bundle.localizedString(forKey: $0, value: "missing", table: nil)
        }
        #expect(Set(letters).count == 8, "\(language): \(letters)")
        #expect(!letters.contains("missing"))
    }
}
