import SwiftUI

enum ForecastCardStyle {
    static let cornerRadius = 22.0
}

extension View {
    /// The rounded background of the cards on the forecast page.
    func forecastCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.background.secondary, in: .rect(cornerRadius: ForecastCardStyle.cornerRadius))
    }
}

/// A card with a small heading, such as "Travel advice".
struct ForecastCard<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .forecastCard()
    }
}

/// A text from the provider, read aloud in the language it is shown in.
struct ForecastText: View {
    let shown: ForecastTexts.Shown

    init(_ shown: ForecastTexts.Shown) { self.shown = shown }

    var body: some View {
        // Provider texts often have two spaces between sentences.
        Text(shown.text.replacingOccurrences(of: "  ", with: " "))
            .fixedSize(horizontal: false, vertical: true)
            .speechLocale(shown.languageCode)
            #if os(iOS)
                .textSelection(.enabled)
            #endif
    }
}

/// Names the language of a text that the person may not read, and offers to
/// translate the forecast.
struct ForecastLanguageRow: View {
    let languageCode: String
    let translation: WarningTranslationModel

    private var isTranslated: Bool { translation.isTranslated(languageCode) }
    private var languageName: String {
        // "Norwegian" rather than "Norwegian Bokmål": some forecasts are in Nynorsk.
        let code = languageCode == "nb" ? "no" : languageCode
        return (Locale.current.localizedString(forLanguageCode: code) ?? code).firstUppercased
    }

    var body: some View {
        if translation.isForeign(languageCode) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    label
                    Spacer()
                    action
                }
                VStack(alignment: .leading, spacing: 8) {
                    label
                    action
                }
            }
            .font(.footnote)
        }
    }

    private var label: some View {
        Label {
            isTranslated ? Text("Machine translated") : Text(languageName)
        } icon: {
            Image(systemName: "globe")
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var action: some View {
        if translation.isTranslating {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Translating...").foregroundStyle(.secondary)
            }
        } else if isTranslated || translation.translatableLanguages.contains(languageCode) {
            Button(isTranslated ? "Show Original" : "Translate") { translation.toggle(languageCode) }
                .fontWeight(.semibold)
        }
    }
}

/// The name of a part of a split region, and the places in it.
struct ForecastPartHeading: View {
    let part: ForecastPart
    let regionID: Int
    let textLanguageCode: String
    var isCurrentPosition = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(part.name)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                    .speechLocale(textLanguageCode)
                if isCurrentPosition {
                    Image(systemName: "location.fill")
                        .font(.subheadline)
                        .accessibilityLabel(Text("Current position"))
                        .accessibilityRemoveTraits(.isImage)
                }
            }
            if let places = part.places {
                Text(places)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .speechLocale(for: regionID)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The forecast in short.
struct SummaryCard: View {
    let forecast: AvalancheWarningDetailed
    let translation: WarningTranslationModel

    var body: some View {
        ForecastCard(title: "Summary", systemImage: "doc.text") {
            ForecastLanguageRow(languageCode: forecast.textLanguageCode, translation: translation)
            ForecastText(translation.texts(forecast.MainText, in: forecast.textLanguageCode))
        }
    }
}

/// The provider's advice for travel in avalanche terrain that day.
struct TravelAdviceCard: View {
    let forecast: AvalancheWarningDetailed
    let texts: ForecastTexts

    var body: some View {
        ForecastCard(title: "Travel advice", systemImage: "figure.skiing.crosscountry") {
            ForEach(forecast.travelAdvice) { advice in
                ForecastText(texts(advice.text, in: forecast.textLanguageCode))
                    .fontWeight(.medium)
            }
        }
    }
}

struct MountainWeatherCard: View {
    let weather: MountainWeather
    let forecast: AvalancheWarningDetailed
    let translation: WarningTranslationModel
    @ScaledMetric(relativeTo: .subheadline) private var symbolWidth = 22.0

    var body: some View {
        ForecastCard(title: "Mountain weather", systemImage: "wind.snow") {
            ForEach(weather.measurements, id: \.SortOrder) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: line.symbolName)
                        .foregroundStyle(.secondary)
                        .frame(width: symbolWidth)
                        .accessibilityHidden(true)
                    ForecastText(translation.texts(line.Text, in: forecast.textLanguageCode))
                }
            }
            .font(.subheadline)
            if let comment = weather.Comment?.trimmedText {
                ForecastLanguageRow(languageCode: forecast.detailsLanguageCode, translation: translation)
                ForecastText(translation.texts(comment, in: forecast.detailsLanguageCode))
                    .font(.subheadline)
            }
        }
    }
}

/// The forecaster's own assessment, which goes further than the summary.
struct AssessmentCard: View {
    let assessment: String
    let forecast: AvalancheWarningDetailed
    let translation: WarningTranslationModel

    var body: some View {
        ForecastCard(title: "Avalanche risk assessment", systemImage: "text.alignleft") {
            ForecastLanguageRow(languageCode: forecast.detailsLanguageCode, translation: translation)
            ForecastText(translation.texts(assessment, in: forecast.detailsLanguageCode))
        }
    }
}

/// The snowpack, weak layers and what has been observed lately.
struct SnowpackCard: View {
    let forecast: AvalancheWarningDetailed
    let translation: WarningTranslationModel

    var body: some View {
        ForecastCard(title: "Snowpack", systemImage: "square.3.layers.3d") {
            ForecastLanguageRow(languageCode: forecast.detailsLanguageCode, translation: translation)
            ForEach(forecast.snowpackNotes, id: \.text) { note in
                VStack(alignment: .leading, spacing: 4) {
                    if let heading = note.heading {
                        Text(heading)
                            .font(.subheadline.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForecastText(translation.texts(note.text, in: forecast.detailsLanguageCode))
                }
            }
        }
    }
}

/// Who made the forecast, and the way to their own page.
struct ForecastSourceCard: View {
    let warning: AvalancheWarningDetailed

    private var country: Country { Country.from(regionId: warning.RegionId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Link(destination: warning.VarsomUrl) {
                HStack(alignment: .firstTextBaseline) {
                    Text(country.forecastLinkTitle)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.up.right")
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .contentShape(.rect)
            }
            Text(country.attribution)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .forecastCard()
    }
}
