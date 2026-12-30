import Foundation
import Observation
import Translation

struct WarningIdentity: Hashable {
    let regionID: Int
    let registrationID: Int
    let publishedAt: Date
    /// The level shown before the full forecast has arrived has less to translate.
    let isComplete: Bool

    init(_ warning: AvalancheWarningDetailed) {
        regionID = warning.RegionId
        registrationID = warning.RegId
        publishedAt = warning.PublishTime
        isComplete = warning.AvalancheProblems != nil || warning.Parts != nil
    }
}

/// The provider's texts as the page shows them: in the original language, or
/// translated if the person asked for it.
struct ForecastTexts: Equatable {
    struct Shown: Equatable {
        let text: String
        let languageCode: String
    }

    var translations: [String: String] = [:]
    var languageCode = "en"

    func callAsFunction(_ text: String, in language: String) -> Shown {
        translations[text].map { Shown(text: $0, languageCode: languageCode) }
            ?? Shown(text: text, languageCode: language)
    }
}

/// Translates a forecast's texts on the device. One forecast can have texts in two
/// languages: in Norway the summary comes in English, the details in Norwegian.
@Observable
@MainActor
final class WarningTranslationModel {
    /// The languages that forecasts are written in, other than Icelandic, which the
    /// system can't translate.
    static let sourceLanguages = ["en", "nb", "sv"]

    private(set) var texts: ForecastTexts
    private(set) var isTranslating = false
    /// Languages in the forecast that the person may not read and the system can
    /// translate for them.
    private(set) var translatableLanguages: Set<String> = []
    /// Languages whose texts are translated. One can fail while the other succeeds.
    private var translatedLanguages: Set<String> = []
    private var configurations: [String: TranslationSession.Configuration] = [:]
    private var warning: AvalancheWarningDetailed?
    private let target: Locale.Language
    private let isSupported: @Sendable (_ source: Locale.Language, _ target: Locale.Language) async -> Bool
    @ObservationIgnored private(set) var requestID = UUID()
    @ObservationIgnored private var pending: Set<String> = []

    init(
        target: Locale.Language = Locale(identifier: Locale.preferredLanguages.first ?? "en").language,
        isSupported: @escaping @Sendable (Locale.Language, Locale.Language) async -> Bool = {
            await LanguageAvailability().status(from: $0, to: $1) != .unsupported
        }
    ) {
        self.target = target
        self.isSupported = isSupported
        texts = ForecastTexts(languageCode: target.languageCode?.identifier ?? "en")
    }

    func isTranslated(_ language: String) -> Bool { translatedLanguages.contains(language) }

    /// Whether to name a text's language, because it isn't one the person is likely
    /// to read. Scandinavians read each other's languages and get English as is.
    func isForeign(_ language: String) -> Bool {
        let scandinavian: Set<String> = ["nb", "nn", "no", "sv", "da"]
        let reader = texts.languageCode
        if reader == language { return false }
        if scandinavian.contains(reader) { return !scandinavian.contains(language) && language != "en" }
        return true
    }

    func select(_ warning: AvalancheWarningDetailed?) async {
        if self.warning.map(WarningIdentity.init) != warning.map(WarningIdentity.init) {
            self.warning = warning
            translatableLanguages = []
            reset()
        }
        guard let warning else { return }
        var translatable: Set<String> = []
        for language in Self.sourceTexts(for: warning).keys where isForeign(language) {
            guard Self.sourceLanguages.contains(language) else { continue }
            if await isSupported(Locale.Language(identifier: language), target) { translatable.insert(language) }
        }
        guard !Task.isCancelled else { return }
        translatableLanguages = translatable
    }

    /// Shows the original texts if those in this language are translated. Otherwise
    /// translates every language that isn't yet.
    func toggle(_ language: String) {
        let missing = translatableLanguages.subtracting(translatedLanguages)
        if isTranslated(language) || isTranslating {
            reset()
        } else if !missing.isEmpty {
            requestID = UUID()
            pending = missing
            isTranslating = true
            for language in pending {
                if configurations[language] == nil {
                    configurations[language] = .init(source: Locale.Language(identifier: language), target: target)
                } else {
                    configurations[language]?.invalidate()
                }
            }
        }
    }

    func configuration(for language: String) -> TranslationSession.Configuration? { configurations[language] }

    func translate(_ language: String, using session: sending TranslationSession) async {
        guard let warning else { return }
        let request = requestID
        do {
            var requests: [TranslationSession.Request] = []
            for text in Self.sourceTexts(for: warning)[language] ?? [] { requests.append(.init(sourceText: text)) }
            let responses = try await session.translations(from: requests)
            finish(language, translations: responses.map { ($0.sourceText, $0.targetText) }, request: request)
        } catch {
            // Leave the original text visible if translation is unavailable.
            finish(language, translations: [], request: request)
        }
    }

    func finish(_ language: String, translations: [(String, String)], request: UUID) {
        guard requestID == request else { return }
        for (source, translation) in translations { texts.translations[source] = translation }
        if !translations.isEmpty { translatedLanguages.insert(language) }
        pending.remove(language)
        if pending.isEmpty { isTranslating = false }
    }

    /// The forecast's texts by the language they are written in.
    nonisolated static func sourceTexts(for warning: AvalancheWarningDetailed) -> [String: [String]] {
        var texts: [String: [String]] = [:]
        func add(_ text: String?, _ language: String) {
            guard let text, text.trimmedText != nil, texts[language]?.contains(text) != true else { return }
            texts[language, default: []].append(text)
        }
        for forecast in warning.forecasts {
            let language = forecast.textLanguageCode, details = forecast.detailsLanguageCode
            add(forecast.MainText, language)
            if forecast.hasActiveEmergencyWarning { add(forecast.EmergencyWarning, language) }
            forecast.travelAdvice.forEach { add($0.text, language) }
            for problem in forecast.AvalancheProblems ?? [] {
                add(problem.AvalancheProblemTypeName, language)
                add(problem.TriggerSenitivityPropagationDestuctiveSizeText, language)
            }
            forecast.MountainWeather?.measurements.forEach { add($0.Text, language) }
            add(forecast.MountainWeather?.Comment?.trimmedText, details)
            add(forecast.AvalancheDanger?.trimmedText, details)
            forecast.snowpackNotes.forEach { add($0.text, details) }
        }
        return texts
    }

    private func reset() {
        requestID = UUID()
        pending = []
        configurations = [:]
        texts.translations = [:]
        translatedLanguages = []
        isTranslating = false
    }
}
