import Foundation
import SwiftUI
import Testing
import UIKit

@testable import Skredvarsel

@MainActor
struct PresentationTests {
    @Test func widgetAccessibilityRetainsForecastEmergencyAndFreshness() {
        var warning = Fixtures.warning().summary
        warning.MainText = "Avoid steep slopes with wind-drifted snow."
        warning.EmergencyWarning = "Large natural avalanches are expected."
        let label = warning.accessibilitySummary(downloadedAt: Fixtures.date, isCached: true)
        #expect(label.contains(warning.RegionName))
        #expect(label.contains(warning.DangerLevel.localizedName))
        #expect(label.contains(warning.MainText))
        #expect(label.contains(warning.EmergencyWarning!))
        #expect(label.contains(String(localized: "Saved forecast")))
        #expect(label.contains(String(localized: "Downloaded")))
        #expect(label.contains(Fixtures.date.formatted(date: .abbreviated, time: .shortened)))
    }

    @Test(arguments: [nil, "", "Not given", "Ikke gitt"] as [String?])
    func widgetAccessibilitySkipsInactiveEmergencyText(emergency: String?) {
        var warning = Fixtures.warning().summary
        let withoutEmergency = warning.accessibilitySummary(downloadedAt: nil, isCached: false)
        warning.EmergencyWarning = emergency
        #expect(warning.accessibilitySummary(downloadedAt: nil, isCached: false) == withoutEmergency)
        #expect(withoutEmergency.contains(warning.MainText))
        #expect(!withoutEmergency.contains(String(localized: "Saved forecast")))
    }

    private func translation(to language: String) -> WarningTranslationModel {
        WarningTranslationModel(target: Locale.Language(identifier: language), isSupported: { _, _ in true })
    }

    @Test func translationSelectionTracksRevisionsOfSameWarning() async {
        let model = translation(to: "de")
        var warning = Fixtures.warning()
        await model.select(warning)
        model.toggle("nb")
        #expect(model.isTranslating)
        #expect(model.configuration(for: "nb") != nil)
        warning.PublishTime = warning.PublishTime.addingTimeInterval(60)
        await model.select(warning)
        #expect(!model.isTranslating)
        #expect(model.configuration(for: "nb") == nil)
        #expect(!model.isTranslated("nb"))
    }

    @Test("When only one language could be translated, the other keeps its name and can be tried again")
    func languagesAreTranslatedOneByOne() async {
        var warning = Fixtures.warning()
        warning.LangKey = 2
        warning.AvalancheDanger = "Skredfaren øker på kvelden."
        let model = translation(to: "de")
        await model.select(warning)
        model.toggle("en")
        model.finish("en", translations: [(warning.MainText, "Testwarnung")], request: model.requestID)
        model.finish("nb", translations: [], request: model.requestID)
        #expect(!model.isTranslating)
        #expect(model.isTranslated("en"))
        #expect(!model.isTranslated("nb"))

        model.toggle("nb")
        #expect(model.isTranslating)
        #expect(model.isTranslated("en"))  // Stays while the other is on its way.
        model.finish("nb", translations: [("Skredfaren øker på kvelden.", "Abends steigend.")], request: model.requestID)
        #expect(!model.isTranslating)
        #expect(model.isTranslated("nb"))
        model.toggle("nb")
        #expect(!model.isTranslated("en"))
        #expect(!model.isTranslated("nb"))
        #expect(model.texts.translations.isEmpty)
    }

    @Test("Each language in the forecast is translated, if the person is unlikely to read it", arguments: [
        ("en", ["nb"]), ("de", ["en", "nb"]), ("nb", []), ("sv", []),
    ] as [(String, Set<String>)])
    func translatableLanguages(reader: String, expected: Set<String>) async {
        var warning = Fixtures.warning()
        warning.LangKey = 2
        warning.AvalancheDanger = "Skredfaren øker på kvelden."
        warning.MountainWeather = MountainWeather(
            MeasurementTexts: [.init(SortOrder: 10, Text: "No precipitation.")], Comment: "Lokalt sterk kuling. ")
        let texts = WarningTranslationModel.sourceTexts(for: warning)
        #expect(texts["en"] == [warning.MainText, "No precipitation."])
        #expect(texts["nb"] == ["Lokalt sterk kuling.", "Skredfaren øker på kvelden."])
        let model = translation(to: reader)
        await model.select(warning)
        #expect(model.translatableLanguages == expected)
        #expect(model.isForeign("nb") == expected.contains("nb"))
    }

    @Test("Icelandic is named, but translation isn't offered since the system can't do it")
    func icelandicIsNotTranslated() async {
        var warning = Fixtures.warning(200001)
        warning.LangKey = 4
        let model = translation(to: "en")
        await model.select(warning)
        #expect(model.isForeign("is"))
        #expect(model.translatableLanguages.isEmpty)
        let unsupported = WarningTranslationModel(
            target: Locale.Language(identifier: "is"), isSupported: { _, _ in false })
        await unsupported.select(Fixtures.warning())
        #expect(unsupported.translatableLanguages.isEmpty)
    }

    @Test func translatedTextsChangeLanguageAndOthersKeepTheirs() {
        let texts = ForecastTexts(translations: ["Svake lag": "Weak layers"], languageCode: "en")
        #expect(texts("Svake lag", in: "nb") == .init(text: "Weak layers", languageCode: "en"))
        #expect(texts("Annet", in: "nb") == .init(text: "Annet", languageCode: "nb"))
    }

    @Test("Changes during the day come from the bulletin, in the region's own time")
    func dangerChangesDuringTheDay() async throws {
        // 15:00 in Norway on 9 October 2026 is 13:00 UTC.
        var source = Fixtures.warning()
        let calendar = ForecastSelection.calendar(regionID: 3003)
        source.ValidFrom = calendar.startOfDay(for: Fixtures.date)
        source.ValidTo = source.ValidFrom.addingTimeInterval(86399)
        source.DangerIncreaseTime = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: Fixtures.date)
        source.DangerDecreaseTime = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: Fixtures.date)
        let body = try Fixtures.varsomAPIJSON([source])
        #expect(String(decoding: body, as: UTF8.self).contains("T15:00:00"))
        let client = VarsomApiClient(transport: StubTransport { _ in body })
        var warning = try #require(await client.loadWarningsDetailed(
            lang: .english, regionId: 3003, from: Fixtures.date, to: Fixtures.date).first)
        #expect(warning.dangerChanges.map(\.isIncrease) == [false, true])
        #expect(warning.dangerChanges.last?.time == source.DangerIncreaseTime)
        let time = ForecastSelection.dateText(
            source.DangerIncreaseTime!, regionID: 3003, style: .init(date: .omitted, time: .shortened))
        #expect(warning.dangerChanges.last?.localizedDescription == String(localized: "Danger increasing from \(time)"))
        #expect(warning.dangerAccessibilityLabel.contains(warning.DangerLevel.localizedName))
        #expect(warning.dangerAccessibilityLabel.contains(time))

        // The widgets keep the changes, and read them.
        #expect(warning.summary.dangerChanges == warning.dangerChanges)
        #expect(warning.summary.accessibilitySummary(downloadedAt: nil, isCached: false)
            .contains(warning.dangerChanges[1].localizedDescription))

        // A time on another day would be read as today's.
        warning.DangerIncreaseTime = warning.validityEnd
        warning.DangerDecreaseTime = nil
        #expect(warning.dangerChanges.isEmpty)
        #expect(Fixtures.warning().dangerChanges.isEmpty)
    }

    @Test func travelAdviceIsShownWholeAndTranslated() {
        var warning = Fixtures.warning()
        #expect(warning.travelAdvice.isEmpty)
        warning.AvalancheAdvices = [
            AvalancheAdvice(AdviceID: 0, ImageUrl: "", Text: "For emergency preparedness : Roads can be hit. For outdoor activity : Avoid runout zones. "),
            AvalancheAdvice(AdviceID: 1, ImageUrl: "", Text: " ")
        ]
        let text = "For emergency preparedness : Roads can be hit. For outdoor activity : Avoid runout zones."
        #expect(warning.travelAdvice.map(\.text) == [text])
        #expect(WarningTranslationModel.sourceTexts(for: warning) == ["nb": [warning.MainText, text]])
    }

    @Test(arguments: ["en", "nb", "sv", "de", "es", "fr", "it", "is"])
    func changeTimesAndAdviceAreTranslated(language: String) throws {
        let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
        for key in ["Danger increasing from %@", "Danger decreasing from %@"] {
            let text = bundle.localizedString(forKey: key, value: "missing", table: nil)
            #expect(text.components(separatedBy: "%@").count == 2, "\(language): \(key)")
        }
        #expect(bundle.localizedString(forKey: "Travel advice", value: "missing", table: nil) != "missing")
    }

    @Test func translationIncludesEmergencyAndSkipsEmptyOptionalText() {
        var warning = Fixtures.warning()
        warning.EmergencyWarning = "Emergency"
        warning.AvalancheDanger = ""
        #expect(WarningTranslationModel.sourceTexts(for: warning) == ["nb": [warning.MainText, "Emergency"]])
    }

    @Test func translationCoversEveryPartOfASplitRegion() {
        var west = Fixtures.warning(1), east = Fixtures.warning(2), region = Fixtures.warning(3)
        west.MainText = "West text"
        east.MainText = ""
        region.MainText = "West: West text"
        region.Parts = [west, east]
        #expect(WarningTranslationModel.sourceTexts(for: region) == ["nb": ["West text"]])
    }

    @Test func regionNamesWithSlashesRemainSingleExportFiles() {
        var warning = Fixtures.warning(1)
        warning.RegionName = "Abisko/Riksgränsfjällen"
        #expect(SharedForecast(warning: warning).fileName
            == "abisko-riksgränsfjällen-\(warning.forecastDateIdentifier).png")
    }

    @Test func sharedPictureHasNoSeeThroughOrDarkEdges() async throws {
        let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
        for warning in warnings {
            let data = try await SharedForecast(warning: warning).exported(as: .png)
            let picture = try #require(UIImage(data: data)?.cgImage)
            #expect(picture.width == 1170 && picture.height.isMultiple(of: 3))
            let edge = try #require(picture.cropping(to: CGRect(x: 0, y: picture.height - 1, width: 1170, height: 1)))
            var pixels = [UInt8](repeating: 0, count: 1170 * 4)
            let context = try #require(CGContext(
                data: &pixels, width: 1170, height: 1, bitsPerComponent: 8, bytesPerRow: 1170 * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(edge, in: CGRect(x: 0, y: 0, width: 1170, height: 1))
            #expect(pixels.allSatisfy { $0 == 255 })
        }
    }

    @Test func sharedPictureShowsAllOfAnEmergencyMessageAndEveryPart() throws {
        func height(_ warning: AvalancheWarningDetailed) throws -> CGFloat {
            try #require(ImageRenderer(content: ShareableWarningView(warning: warning)).uiImage).size.height
        }
        var warning = Fixtures.warning(1), long = Fixtures.warning(2), region = Fixtures.warning(3)
        warning.EmergencyWarning = "Very large natural avalanches"
        long.EmergencyWarning = Array(repeating: "Very large natural avalanches.", count: 12).joined(separator: " ")
        region.Parts = [warning, long]
        #expect(try height(long) > height(warning) + 100)
        #expect(try height(region) > height(long) + 200)
    }
}
