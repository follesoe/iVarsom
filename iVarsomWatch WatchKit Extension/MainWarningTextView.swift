import SwiftUI

struct MainWarningTextView: View {
    var selectedWarning: AvalancheWarningDetailed
    var isOverview = false

    var body: some View {
        ScrollView {
            let pubTime = selectedWarning.PublishTime.formatted(date: .abbreviated, time: .shortened)
            VStack(alignment: .leading, spacing: 16) {
                if let part = selectedWarning.Part {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(part.name)
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                            .speechLocale(selectedWarning.textLanguageCode)
                        // The summary page has no room for them.
                        if let places = part.places {
                            Text(places)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .speechLocale(for: selectedWarning.RegionId)
                        }
                    }
                }
                if selectedWarning.hasActiveEmergencyWarning, let emergencyWarning = selectedWarning.EmergencyWarning {
                    HStack {
                        Image(systemName: "exclamationmark.circle.fill")
                            .accessibilityHidden(true)
                        Text(emergencyWarning)
                            .fontWeight(.bold)
                            .speechLocale(selectedWarning.textLanguageCode)
                    }
                }
                Text(selectedWarning.MainText)
                    .speechLocale(selectedWarning.textLanguageCode)
                // Right after the summary, as on varsom.no. Not always in its language.
                if let danger = selectedWarning.AvalancheDanger?.trimmedText {
                    heading("Avalanche risk assessment")
                    Text(danger).speechLocale(selectedWarning.detailsLanguageCode)
                }
                if !selectedWarning.travelAdvice.isEmpty {
                    heading("Travel advice")
                    ForEach(selectedWarning.travelAdvice) { Text($0.text) }
                        .speechLocale(selectedWarning.textLanguageCode)
                }
                if let weather = selectedWarning.MountainWeather,
                    !weather.measurements.isEmpty || weather.Comment?.trimmedText != nil
                {
                    heading("Mountain weather")
                    ForEach(weather.measurements, id: \.SortOrder) { Text($0.Text) }
                        .speechLocale(selectedWarning.textLanguageCode)
                    if let comment = weather.Comment?.trimmedText {
                        Text(comment).speechLocale(selectedWarning.detailsLanguageCode)
                    }
                }
                if !selectedWarning.snowpackNotes.isEmpty {
                    heading("Snowpack")
                    ForEach(selectedWarning.snowpackNotes, id: \.text) { note in
                        VStack(alignment: .leading, spacing: 2) {
                            if let heading = note.heading {
                                Text(heading)
                                    .font(.footnote.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                            }
                            Text(note.text).speechLocale(selectedWarning.detailsLanguageCode)
                        }
                    }
                }
                if selectedWarning.hasPublishTime(isOverview: isOverview) {
                    Text("Published: \(pubTime)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let downloaded = selectedWarning.DownloadedAt {
                    Text("Downloaded: \(downloaded.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scenePadding()
        }
    }

    /// Kept outside `speechLocale()`, which would also show it in the forecast's language.
    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Main Warning Text View") {
    let warningDetailed: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    return MainWarningTextView(selectedWarning: warningDetailed[0])
}
