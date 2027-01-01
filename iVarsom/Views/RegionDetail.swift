import AppIntents
import SwiftUI
import Translation

/// A region's forecast for the chosen day.
struct RegionDetail: View {
    let selectedRegion: RegionSummary
    @Binding var selectedWarningID: Int?
    let warnings: [AvalancheWarningDetailed]
    /// When the forecasts were downloaded, if they are saved ones.
    var savedAt: Date? = nil
    /// The part of a split region to show first, and the one the person is in.
    var firstPartID: Int? = nil
    var localPartID: Int? = nil
    /// Set while only the levels and summaries are known.
    var pendingDetails: PendingDetails? = nil
    var retry: () -> Void = {}
    /// Adds a small map that leads to the large one.
    var showOnMap: (() -> Void)? = nil
    @State private var translation = WarningTranslationModel()
    @State private var division: ColumnDivision?
    @State private var headerHeight: CGFloat = 0
    @State private var underBar = UnderBar.nothing
    @ScaledMetric(relativeTo: .body) private var minimumColumnWidth = 340.0

    enum PendingDetails: Equatable { case loading, failed }
    /// The part of the page that has been scrolled under the navigation bar.
    private enum UnderBar { case nothing, header, cards }

    private var selectedWarning: AvalancheWarningDetailed? {
        warnings.first { $0.id == selectedWarningID }
    }

    var body: some View {
        let columnWidth = minimumColumnWidth
        ScrollView {
            if let selectedWarning {
                VStack(spacing: 0) {
                    ForecastHeader(warning: selectedWarning, localPartID: localPartID)
                        .padding(.horizontal)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    // Side by side when wide (iPad, Mac, iPhone Duo's inner display
                    // with the sidebar hidden), with the gap on the fold in book pose.
                    ForecastColumnsLayout(division: division, minimumColumnWidth: columnWidth) {
                        summary(of: selectedWarning)
                        problems(of: selectedWarning)
                        assessment(of: selectedWarning)
                        weather(of: selectedWarning)
                        // Nothing to push down when the full forecast arrives.
                        if pendingDetails != .loading { details(of: selectedWarning) }
                    }
                }
                .padding(.bottom)
                .background(alignment: .top) {
                    ForecastBackdrop(
                        dangerLevel: selectedWarning.DangerLevel, regionID: selectedRegion.id,
                        headerHeight: headerHeight)
                }
            }
        }
        .appEntityIdentifier(EntityIdentifier(for: RegionConfigOptionAppEntity.self, identifier: String(selectedRegion.id)))
        .onGeometryChange(for: ColumnDivision?.self) { proxy in
            proxy.verticalDivision(minimumInset: columnWidth)
        } action: { division = $0 }
        .onScrollGeometryChange(for: UnderBar.self) { geometry in
            let distance = geometry.contentOffset.y + geometry.contentInsets.top
            return distance <= 1 ? .nothing : distance < headerHeight ? .header : .cards
        } action: { underBar = $1 }
        .modifier(TranslationTasks(translation: translation))
        .task(id: selectedWarning.map(WarningIdentity.init)) { await translation.select(selectedWarning) }
        .navigationBarTitleDisplayMode(.inline)
        // Black on the lighter danger colors and white on the darkest, whatever the
        // appearance: the bar takes its color from the header below it.
        .toolbarColorScheme(barColorScheme, for: .navigationBar)
        #if targetEnvironment(macCatalyst)
            // An active window on the Mac draws nothing behind the bar, whatever the scroll
            // edge effect, so the cards would show through the title and buttons.
            .toolbarBackground(barBackground, for: .navigationBar)
            .toolbarBackgroundVisibility(underBar == .nothing ? .automatic : .visible, for: .navigationBar)
        #endif
    }

    #if targetEnvironment(macCatalyst)
        /// Continues the header's color until the header is gone.
        private var barBackground: AnyShapeStyle {
            guard underBar != .cards, let level = selectedWarning?.DangerLevel else { return AnyShapeStyle(.bar) }
            return AnyShapeStyle(level.color)
        }
    #endif

    private var barColorScheme: ColorScheme? {
        guard underBar != .cards, let level = selectedWarning?.DangerLevel, level != .unknown else { return nil }
        return level == .level5 ? .dark : .light
    }

    /// The days, emergency warning and summary.
    private func summary(of warning: AvalancheWarningDetailed) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Above the text, whose length differs from day to day, so that the
            // days stay in place while someone steps through them.
            if warnings.count > 1 {
                ForecastWeekStrip(warnings: warnings, selectedWarningID: $selectedWarningID, pendingDays: pendingDays)
            }
            forecastAge(of: warning)
                .padding(.horizontal, 16)
            ForEach(forecasts(of: warning), id: \.Part?.id) { forecast in
                if let part = forecast.Part { partHeading(part, of: forecast) }
                if forecast.hasActiveEmergencyWarning, let message = forecast.EmergencyWarning {
                    let shown = translation.texts(message, in: forecast.textLanguageCode)
                    EmergencyWarningBanner(
                        message: shown.text, textLanguageCode: shown.languageCode, font: .body,
                        verticalPadding: 14, leadingPadding: 16)
                        .clipShape(.rect(cornerRadius: ForecastCardStyle.cornerRadius))
                }
                if forecast.MainText.trimmedText != nil {
                    SummaryCard(forecast: forecast, translation: translation)
                }
            }
        }
    }

    /// The avalanche problems, right after the summary.
    private func problems(of warning: AvalancheWarningDetailed) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pendingDetails { PendingDetailsCard(state: pendingDetails, retry: retry) }
            ForEach(forecasts(of: warning), id: \.Part?.id) { forecast in
                if let part = forecast.Part, forecast.AvalancheProblems?.isEmpty == false {
                    partHeading(part, of: forecast)
                }
                ForEach(forecast.AvalancheProblems ?? []) { problem in
                    ForecastProblemCard(
                        problem: problem, textLanguageCode: forecast.textLanguageCode, texts: translation.texts)
                }
            }
        }
    }

    /// The danger assessment and travel advice. Only Norway supplies them, and only
    /// Sweden splits regions, so there are no parts to tell apart.
    private func assessment(of warning: AvalancheWarningDetailed) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let assessment = warning.AvalancheDanger?.trimmedText {
                AssessmentCard(assessment: assessment, forecast: warning, translation: translation)
            }
            if !warning.travelAdvice.isEmpty {
                TravelAdviceCard(forecast: warning, texts: translation.texts)
            }
        }
    }

    /// A stack even when empty, so that the parts keep their places in the columns.
    private func weather(of warning: AvalancheWarningDetailed) -> some View {
        VStack(spacing: 0) {
            if let weather = warning.MountainWeather,
                !weather.measurements.isEmpty || weather.Comment?.trimmedText != nil
            {
                MountainWeatherCard(weather: weather, forecast: warning, translation: translation)
            }
        }
    }

    /// The snowpack, where the region is and the source: a card each, so that they
    /// can fill both columns.
    @ViewBuilder
    private func details(of warning: AvalancheWarningDetailed) -> some View {
        ForEach(forecasts(of: warning), id: \.Part?.id) { forecast in
            if !forecast.snowpackNotes.isEmpty {
                SnowpackCard(forecast: forecast, translation: translation)
            }
        }
        if let showOnMap {
            RegionMapCard(region: selectedRegion, warning: warning.summary, showOnMap: showOnMap)
                .fillsForecastColumn()
        }
        ForecastSourceCard(warning: warning)
    }

    /// One for each part when the provider has split the region. Identified by
    /// part, which is the same every day.
    private func forecasts(of warning: AvalancheWarningDetailed) -> [AvalancheWarningDetailed] {
        warning.forecasts(startingWith: firstPartID)
    }

    /// The region list starts today, so the days before are still on their way.
    /// Only Norway supplies all of them.
    private var pendingDays: Int {
        pendingDetails == .loading && Country.from(regionId: selectedRegion.id) == .norway
            ? -WarningDateRange.defaultDaysBefore : 0
    }

    private func partHeading(_ part: ForecastPart, of forecast: AvalancheWarningDetailed) -> some View {
        HStack(alignment: .top) {
            ForecastPartHeading(
                part: part, regionID: forecast.RegionId, textLanguageCode: forecast.textLanguageCode,
                isCurrentPosition: part.id == localPartID)
                .frame(maxWidth: .infinity, alignment: .leading)
            DangerBadge(dangerLevel: forecast.DangerLevel, width: 32, height: 32)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// When the forecast was published or, for a saved one, downloaded. A line of
    /// its own in either case, so that nothing moves when a new forecast arrives.
    @ViewBuilder
    private func forecastAge(of warning: AvalancheWarningDetailed) -> some View {
        if let savedAt {
            SavedForecastLabel(downloadedAt: savedAt)
        } else if warning.DangerLevel != .unknown {
            let isKnown = warning.hasPublishTime(isOverview: pendingDetails != nil)
            Text("Published: \(warning.PublishTime.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .opacity(isKnown ? 1 : 0)
                .accessibilityHidden(!isKnown)
        }
    }
}

/// Takes the place of the problems until they arrive.
private struct PendingDetailsCard: View {
    let state: RegionDetail.PendingDetails
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            switch state {
            case .loading:
                ProgressView()
                Text("Loading avalanche problems…")
                    .foregroundStyle(.secondary)
            case .failed:
                Text("The full forecast could not be loaded.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Try Again", action: retry)
                    .fontWeight(.semibold)
            }
        }
        .font(.subheadline)
        .forecastCard()
    }
}

/// One session for each language that a forecast can be translated from.
private struct TranslationTasks: ViewModifier {
    let translation: WarningTranslationModel

    func body(content: Content) -> some View {
        content.background {
            ForEach(WarningTranslationModel.sourceLanguages, id: \.self) { language in
                Color.clear.translationTask(translation.configuration(for: language)) { session in
                    await translation.translate(language, using: session)
                }
            }
        }
    }
}

#Preview("Region Detail") {
    @Previewable @State var selected: Int?
    let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    NavigationStack {
        RegionDetail(selectedRegion: testRegions[1], selectedWarningID: $selected, warnings: warnings)
            .navigationTitle(testRegions[1].Name)
    }
    .onAppear { selected = warnings[0].id }
}
