import AppIntents
import SwiftUI
import Translation

struct RegionDetail: View {
    let selectedRegion: RegionSummary
    @Binding var selectedWarningID: Int?
    let warnings: [AvalancheWarningDetailed]
    /// The part of a split region to show first, and the one the person is in.
    var firstPartID: Int? = nil
    var localPartID: Int? = nil
    @State private var translation = WarningTranslationModel()
    @State private var division: ColumnDivision?
    @AppStorage("showRegionSiriTip") private var showSiriTip = true
    @ScaledMetric(relativeTo: .body) private var minimumColumnWidth = 340.0

    private var selectedWarning: AvalancheWarningDetailed? {
        warnings.first { $0.id == selectedWarningID }
    }

    var body: some View {
        let columnWidth = minimumColumnWidth
        ScrollView {
            // Side by side when wide (iPad, Mac, iPhone Duo's inner display with
            // the sidebar hidden), with the gap on the fold in book pose.
            ForecastColumnsLayout(division: division, minimumColumnWidth: columnWidth) {
                readingColumn
                problemsColumn
            }
        }
        .appEntityIdentifier(EntityIdentifier(for: RegionConfigOptionAppEntity.self, identifier: String(selectedRegion.id)))
        .onGeometryChange(for: ColumnDivision?.self) { proxy in
            proxy.verticalDivision(minimumInset: columnWidth)
        } action: { division = $0 }
        .translationTask(translation.configuration) { session in
            await translation.translate(using: session)
        }
        .onChange(of: selectedWarning.map(WarningIdentity.init), initial: true) { _, _ in
            translation.select(selectedWarning)
        }
        .navigationTitle(selectedRegion.Name)
        .navigationBarTitleDisplayMode(.large)
    }

    /// The summary, emergency warning and day picker.
    private var readingColumn: some View {
        VStack(alignment: .leading) {
            if let selectedWarning = selectedWarning {
                if translation.isAvailable {
                    translateButton
                        .padding(.horizontal)
                        .padding(.top, 8)
                }

                // One card per part when the provider has split the region.
                // Identified by part, which is the same every day, so that an open
                // sheet keeps its part when a new position changes the order.
                ForEach(selectedWarning.forecasts(startingWith: firstPartID), id: \.Part?.id) { forecast in
                    RegionForecastCard(
                        warning: forecast, isCurrentPosition: isCurrentPosition(forecast), translation: translation)
                }
            }

            if warnings.count > 1 {
                WarningDayPicker(warnings: warnings, selectedWarningID: $selectedWarningID)
                    .padding()
            }
            #if !targetEnvironment(macCatalyst)
            if showSiriTip, let option = RegionOption.allOptions.first(where: { $0.id == selectedRegion.id }) {
                SiriTipView(intent: GetAvalancheWarningIntent(region: RegionConfigOptionAppEntity(option)),
                            isVisible: $showSiriTip)
                    .id(option.id)
                    .padding(.horizontal)
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The avalanche problems and the link to the full bulletin.
    private var problemsColumn: some View {
        VStack(alignment: .leading) {
            if let selectedWarning = selectedWarning {
                if selectedWarning.forecasts.contains(where: { $0.AvalancheProblems != nil }) {
                    VStack(alignment: .leading) {
                        Text("Avalanche problems").font(.headline)
                            .padding(.horizontal)
                        ForEach(selectedWarning.forecasts(startingWith: firstPartID)) { forecast in
                            if let problems = forecast.AvalancheProblems, !problems.isEmpty {
                                if let part = forecast.Part {
                                    ForecastPartHeading(
                                        part: part, regionID: forecast.RegionId,
                                        textLanguageCode: forecast.textLanguageCode,
                                        isCurrentPosition: isCurrentPosition(forecast))
                                        .padding([.horizontal, .top])
                                }
                                ForEach(problems) { problem in
                                    AvalancheProblemView(
                                        problem: problem,
                                        textLanguageCode: translation.isTranslated
                                            ? translation.languageCode : forecast.textLanguageCode,
                                        translatedTexts: translation.texts
                                    )
                                    .padding()
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 600)
                }
                Link(Country.from(regionId: selectedWarning.RegionId).forecastLinkTitle,
                     destination: selectedWarning.VarsomUrl)
                    .padding()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isCurrentPosition(_ forecast: AvalancheWarningDetailed) -> Bool {
        forecast.Part.map { $0.id == localPartID } ?? false
    }

    private var translateButton: some View {
        HStack {
            if translation.isTranslating {
                ProgressView()
                    .controlSize(.small)
                Text(NSLocalizedString("Translating...", comment: "Translation in progress indicator"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    translation.toggle()
                } label: {
                    Label(
                        translation.isTranslated
                            ? NSLocalizedString("Show Original", comment: "Button to show original untranslated text")
                            : NSLocalizedString("Translate", comment: "Button to translate warning text"),
                        systemImage: "translate"
                    )
                    .font(.subheadline)
                }
            }
            Spacer()
            if translation.isTranslated {
                Text(
                    NSLocalizedString(
                        "Machine translated from English",
                        comment: "Indicator that text was machine translated from English")
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

}

/// A bulletin's summary and emergency warning. Tapping it opens the full text.
private struct RegionForecastCard: View {
    let warning: AvalancheWarningDetailed
    let isCurrentPosition: Bool
    let translation: WarningTranslationModel
    @State private var showWarningText = false

    private var translatedLanguageCode: String? { translation.isTranslated ? translation.languageCode : nil }

    var body: some View {
        VStack(spacing: 0) {
            ForecastSummaryCard(
                warning: warning,
                showsRegionName: false,
                part: warning.Part,
                isCurrentPosition: isCurrentPosition,
                translatedTexts: translation.texts,
                translatedLanguageCode: translatedLanguageCode)
            if warning.hasActiveEmergencyWarning, let emergencyWarning = warning.EmergencyWarning {
                EmergencyWarningBanner(
                    message: emergencyWarning,
                    textLanguageCode: translatedLanguageCode ?? warning.textLanguageCode,
                    translatedTexts: translation.texts)
            }
        }
        .frame(maxWidth: 600)
        .cornerRadius(10)
        .padding()
        .sheet(isPresented: $showWarningText) {
            MainWarningTextView(
                selectedWarning: warning,
                isShowingSheet: $showWarningText,
                translatedTexts: translation.texts,
                translatedLanguageCode: translatedLanguageCode)
        }
        .onTapGesture { showWarningText = true }
        .accessibilityAction(named: Text("Details")) { showWarningText = true }
    }
}

#Preview("Region Detail") {
    let warningDetailed: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    return NavigationStack {
        RegionDetail(
            selectedRegion: testRegions[1],
            selectedWarningID: .constant(warningDetailed[0].id),
            warnings: warningDetailed)
    }
}
