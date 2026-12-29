import SwiftUI

struct RegionDetailView: View {
    var loadingState: LoadPhase
    var selectedRegion: RegionSummary
    var selectedWarning: AvalancheWarningDetailed?
    let warnings: [AvalancheWarningDetailed]
    /// The part of a split region to show first, and the one the person is in.
    var firstPartID: Int? = nil
    var localPartID: Int? = nil

    var body: some View {
        TabView {
            if let selectedWarning = selectedWarning {
                // A split region has a summary page for each part, followed by its problems.
                ForEach(selectedWarning.forecasts(startingWith: firstPartID)) { forecast in
                    ForecastPage(warning: forecast, isCurrentPosition: forecast.Part.map { $0.id == localPartID } ?? false)
                        .containerBackground(.black, for: .tabView)
                        .navigationTitle(selectedRegion.Name)
                    ForEach(forecast.AvalancheProblems ?? []) { problem in
                        ProblemPage(problem: problem)
                            .containerBackground(problem.DangerLevelEnum.color.gradient, for: .tabView)
                            .navigationTitle(forecast.Part.map { Text($0.shortName) } ?? Text("Avalanche problem"))
                    }
                }
            } else {
                Group {
                    switch loadingState {
                    case .idle, .loading:
                        VStack {
                            ProgressView()
                            Text("Loading Details")
                        }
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
                    if (loadingState == .loading) {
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
    let isCurrentPosition: Bool
    @State private var showsDetails = false

    var body: some View {
        WarningSummary(selectedWarning: warning, isCurrentPosition: isCurrentPosition)
            .detailsButton(isPresented: $showsDetails)
            .sheet(isPresented: $showsDetails) { MainWarningTextView(selectedWarning: warning) }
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

private extension View {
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
