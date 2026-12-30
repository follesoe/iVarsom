import SwiftUI

struct RegionDetailView: View {
    var loadingState: LoadPhase
    /// When the forecasts were downloaded, if they are saved ones.
    var savedAt: Date? = nil
    var selectedRegion: RegionSummary
    var selectedWarning: AvalancheWarningDetailed?
    let warnings: [AvalancheWarningDetailed]
    /// The part of a split region to show first, and the one the person is in.
    var firstPartID: Int? = nil
    var localPartID: Int? = nil
    /// Only the levels and summaries are known; the problems are on their way.
    var isOverview = false
    var retry: () -> Void = {}

    var body: some View {
        TabView {
            if let selectedWarning = selectedWarning {
                // A split region has a summary page for each part, followed by its problems.
                ForEach(selectedWarning.forecasts(startingWith: firstPartID)) { forecast in
                    ForecastPage(
                        warning: forecast, savedAt: savedAt, isOverview: isOverview,
                        isCurrentPosition: forecast.Part.map { $0.id == localPartID } ?? false)
                        .dangerPage(forecast.DangerLevel, title: Text(selectedRegion.Name))
                    ForEach(forecast.AvalancheProblems ?? []) { problem in
                        ProblemPage(problem: problem)
                            .dangerPage(
                                problem.DangerLevelEnum,
                                title: Text(forecast.Part?.shortName ?? selectedRegion.Name))
                    }
                }
                if isOverview {
                    PendingProblemsPage(isLoading: loadingState == .loading, retry: retry)
                        .navigationTitle(selectedRegion.Name)
                }
            } else {
                Group {
                    switch loadingState {
                    case .idle, .loading:
                        LoadingIndicator(title: Text("Loading Details"))
                    case .failed:
                        Text("Service unavailable")
                    case .loaded:
                        Text("No warning available")
                    }
                }.padding()
            }

            ScrollView {
                VStack {
                    let filteredWarnings = warnings.filter { $0.id > 0 }
                    if loadingState == .loading && filteredWarnings.isEmpty {
                        VStack {
                            ProgressView();
                            Text("Loading Details")
                        }.padding()
                    } else {
                        ForEach(filteredWarnings) { warning in
                            HStack(alignment: .center) {
                                Text(formatWarningDay(date: warning.ValidFrom))
                                Spacer()
                                DangerIcon(dangerLevel: warning.DangerLevel)
                                    .frame(width: 34, height: 34)
                                    .padding(.trailing, 8)
                                Text(warning.DangerLevel.description)
                                    .font(.title2.weight(.heavy))
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(formatWarningDay(date: warning.ValidFrom)), \(String(localized: "Danger level \(warning.DangerLevel.description), \(warning.DangerLevel.localizedName)"))")
                            Divider()
                        }
                    }
                    DataSourceView(countries: [Country.from(regionId: selectedRegion.Id)])
                }
                .scenePadding()
            }
            .navigationTitle("Forecast")
        }
        .tabViewStyle(.verticalPage)
        .navigationBarTitleDisplayMode(.automatic)
    }

    func formatWarningDay(date: Date) -> String {
        ForecastSelection.dayLabel(date, regionID: selectedRegion.Id, now: .current)
    }
}

/// Each page owns its sheet, so Details opens the page it belongs to.
private struct ForecastPage: View {
    let warning: AvalancheWarningDetailed
    let savedAt: Date?
    let isOverview: Bool
    let isCurrentPosition: Bool
    @State private var showsDetails = false

    var body: some View {
        WarningSummary(selectedWarning: warning, savedAt: savedAt, isCurrentPosition: isCurrentPosition)
            .detailsButton(isPresented: $showsDetails)
            .sheet(isPresented: $showsDetails) { MainWarningTextView(selectedWarning: warning, isOverview: isOverview) }
    }
}

private struct ProblemPage: View {
    let problem: AvalancheProblem
    @State private var showsDetails = false

    var body: some View {
        AvalancheProblemView(problem: problem)
            .detailsButton(isPresented: $showsDetails)
            .sheet(isPresented: $showsDetails) { AvalancheProblemDetailsView(problem: problem) }
    }
}

private struct PendingProblemsPage: View {
    let isLoading: Bool
    let retry: () -> Void

    var body: some View {
        if isLoading {
            LoadingIndicator(title: Text("Loading avalanche problems…"))
        } else {
            VStack(spacing: 8) {
                Text("The full forecast could not be loaded.")
                    .multilineTextAlignment(.center)
                Button("Try Again", action: retry)
            }
            .scenePadding()
        }
    }
}

private extension View {
    /// Fills the page with a danger color, with the title in a color that stands out from it.
    func dangerPage(_ level: DangerLevel, title: Text) -> some View {
        // A gradient style here would fade to black, and take the danger color with it.
        containerBackground(for: .tabView) { level.color }
            .navigationTitle { title.foregroundStyle(level.contentColor) }
    }

    func detailsButton(isPresented: Binding<Bool>) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Button {
                    isPresented.wrappedValue = true
                } label: {
                    Label("Details", systemImage: "plus.magnifyingglass")
                        .labelStyle(.iconOnly)
                }
            }
        }
    }
}

#Preview("Region Detail") {
    let warningDetailed: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    return NavigationStack {
        RegionDetailView(loadingState: .loaded, selectedRegion: testRegions[1], selectedWarning: warningDetailed[0], warnings: warningDetailed)
    }
}
