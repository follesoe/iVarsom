import SwiftUI

struct ShareableWarningView: View {
    let warning: AvalancheWarningDetailed
    var includeProblems: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A split region shows every part, as the forecast page does.
            ForEach(warning.forecasts) { forecast in
                VStack(spacing: 0) {
                    ForecastSummaryCard(warning: forecast, part: forecast.Part)
                    if forecast.hasActiveEmergencyWarning,
                       let emergencyWarning = forecast.EmergencyWarning {
                        EmergencyWarningBanner(message: emergencyWarning, textLanguageCode: forecast.textLanguageCode)
                    }
                }
                .cornerRadius(10)
                .padding(includeProblems ? [.horizontal, .top] : .all)

                if includeProblems, let problems = forecast.AvalancheProblems, !problems.isEmpty {
                    VStack(alignment: .leading) {
                        ForEach(problems) { problem in
                            AvalancheProblemView(problem: problem, textLanguageCode: forecast.textLanguageCode)
                                .padding()
                        }
                    }
                }
            }
        }
        .frame(width: 390)
        .fixedSize(horizontal: false, vertical: true)
        .if(!includeProblems) { $0.background(.clear) }
        .if(includeProblems) { $0.background(.white) }
        .environment(\.accessibilityBridgeDisabled, true)
    }
}

private extension View {
    @ViewBuilder
    func `if`(_ condition: Bool, transform: (Self) -> some View) -> some View {
        if condition { transform(self) } else { self }
    }
}
