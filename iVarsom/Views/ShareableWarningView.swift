import SwiftUI

/// The forecast as a picture to share. It leaves the app, so it says where and when the
/// forecast is for and who made it, and looks the same whatever the sender's settings are.
struct ShareableWarningView: View {
    let warning: AvalancheWarningDetailed

    var body: some View {
        WholePointHeight {
            VStack(spacing: 0) {
                // A split region shows every part, as the forecast page does.
                ForEach(warning.forecasts) { forecast in
                    ShareableForecastHeader(
                        forecast: forecast, showsRegion: forecast.id == warning.forecasts.first?.id)
                    VStack(spacing: 10) { cards(forecast) }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                }
                footer
            }
        }
        .frame(width: 390)
        .background(.white)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        .environment(\.accessibilityBridgeDisabled, true)
    }

    @ViewBuilder
    private func cards(_ forecast: AvalancheWarningDetailed) -> some View {
        if forecast.hasActiveEmergencyWarning, let message = forecast.EmergencyWarning {
            EmergencyWarningBanner(
                message: message, textLanguageCode: forecast.textLanguageCode, font: .headline,
                verticalPadding: 14, leadingPadding: 16)
                .fixedSize(horizontal: false, vertical: true)
                .clipShape(.rect(cornerRadius: ForecastCardStyle.cornerRadius))
        }
        if let summary = forecast.MainText.trimmedText {
            ForecastCard(title: "Summary", systemImage: "doc.text") {
                // Not ForecastText: text that can be selected can't be drawn in a picture.
                Text(summary.replacingOccurrences(of: "  ", with: " "))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if let problems = forecast.AvalancheProblems, !problems.isEmpty {
            ForecastCard(title: "Avalanche problems", systemImage: "exclamationmark.triangle") {
                VStack(spacing: 14) {
                    ForEach(problems) { ShareableProblemRow(problem: $0) }
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Country.from(regionId: warning.RegionId).attribution)
            if warning.DangerLevel != .unknown {
                Text("Published: \(warning.PublishTime.formatted(date: .long, time: .shortened))")
            }
            if let host = warning.VarsomUrl.host() {
                Text(verbatim: host.replacing("www.", with: ""))
                    .fontWeight(.semibold)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 30)
        .padding(.bottom, 18)
    }
}

/// The danger level, with the region and day that the forecast page has in its title and
/// week strip.
private struct ShareableForecastHeader: View {
    let forecast: AvalancheWarningDetailed
    /// The parts of a split region share the name and day above the first.
    let showsRegion: Bool

    private var level: DangerLevel { forecast.DangerLevel }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if showsRegion {
                Text(forecast.RegionName)
                    .font(.title2.bold())
                Text(forecast.formattedForecastDate(.dateTime.weekday(.wide).day().month(.wide).year()).firstUppercased)
                    .font(.subheadline)
            }
            if let part = forecast.Part {
                Text(part.name)
                    .font(.headline)
                    .padding(.top, showsRegion ? 8 : 0)
                if let places = part.places {
                    Text(places)
                        .font(.subheadline)
                }
            }
            HStack(spacing: 14) {
                Text(level.description)
                    .font(.system(size: 92, weight: .heavy))
                    .fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    Text(level.localizedName)
                        .font(.title.bold())
                    ForEach(forecast.dangerChanges, id: \.self) { change in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: change.symbolName)
                            Text(change.shortDescription)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if level != .unknown {
                    DangerIcon(dangerLevel: level)
                        .frame(width: 76)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(level.contentColor)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 30)
        .background { DangerBackground(dangerLevel: level, regionID: forecast.RegionId, skylineHeight: 80) }
    }
}

/// What the problem is and where in the terrain it is found.
private struct ShareableProblemRow: View {
    let problem: AvalancheProblem

    private var terrain: [String] {
        [ExposedAspects.shortText(problem.ValidExpositionsBool)] + problem.exposedElevations.descriptions
    }

    var body: some View {
        let (title, kind) = AvalancheProblem.splitName(problem.AvalancheProblemTypeName)
        HStack(spacing: 12) {
            if !problem.AvalancheProblemTypeImage.isEmpty {
                Image(problem.AvalancheProblemTypeImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                    .clipShape(.rect(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                if let kind { Text(kind) }
                ViewThatFits(in: .horizontal) {
                    Text(terrain.joined(separator: " · "))
                    VStack(alignment: .leading, spacing: 2) { ForEach(terrain, id: \.self) { Text($0) } }
                }
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if problem.DangerLevelEnum != .unknown {
                DangerBadge(dangerLevel: problem.DangerLevelEnum, width: 32, height: 32)
            }
        }
    }
}

/// The level on its color, for the share sheet, which names the region and level beside it.
struct ShareableForecastThumbnail: View {
    let warning: AvalancheWarningDetailed

    var body: some View {
        Text(warning.DangerLevel.description)
            .font(.system(size: 64, weight: .heavy))
            .foregroundStyle(warning.DangerLevel.contentColor)
            .padding(.bottom, 8)
            .frame(width: 100, height: 100)
            .background {
                DangerBackground(dangerLevel: warning.DangerLevel, regionID: warning.RegionId, skylineHeight: 34)
            }
            .environment(\.colorScheme, .light)
    }
}

/// Rounds the height up, since part of a pixel becomes a dark line at the bottom of a picture.
private struct WholePointHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
    }
}

#Preview("Shared picture") {
    let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    ScrollView { ShareableWarningView(warning: warnings[0]) }
}
