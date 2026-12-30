import SwiftUI

/// The day's danger level on one screen, so that the first swipe reaches the
/// avalanche problems. The page behind it has the danger color.
struct WarningSummary: View {
    var selectedWarning: AvalancheWarningDetailed
    /// When the forecast was downloaded, if it is a saved one.
    var savedAt: Date? = nil
    /// Whether the person is in the part of a split region that this covers.
    var isCurrentPosition = false
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 52.0
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 46.0

    private var level: DangerLevel { selectedWarning.DangerLevel }
    private var day: String {
        ForecastSelection.dayLabel(selectedWarning.ValidFrom, regionID: selectedWarning.RegionId, now: .current)
    }

    var body: some View {
        // Uses the height beside the Details button too. Scrolls only with large text.
        ViewThatFits(in: .vertical) {
            page
            ScrollView { page.padding(.bottom, 34) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: .bottom)
        .foregroundStyle(level.contentColor, level.contentColor.opacity(0.7))
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let part = selectedWarning.Part { heading(of: part) }
            danger
            if selectedWarning.hasActiveEmergencyWarning {
                Label("Emergency warning", systemImage: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.monochrome)
                    .labelIconToTitleSpacing(4)
                    .font(.footnote.weight(.semibold))
                    .oneLineIfPossible()
            }
            if let savedAt { SavedForecastLabel(downloadedAt: savedAt, isCompact: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scenePadding(.horizontal)
    }

    private var danger: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(level.description)
                    .font(.system(size: min(numberSize, 90), weight: .heavy))
                    .fixedSize()
                    .padding(.vertical, -6)
                Spacer()
                DangerIcon(dangerLevel: level)
                    .frame(width: min(symbolSize, 76), height: min(symbolSize, 76))
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    levelName
                    Spacer()
                    Text(day).font(.footnote)
                }
                VStack(alignment: .leading, spacing: 0) {
                    levelName
                    Text(day).font(.footnote)
                }
            }
            ForEach(selectedWarning.dangerChanges, id: \.self) { change in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: change.symbolName)
                    Text(change.shortDescription)
                }
                .font(.footnote.weight(.semibold))
                .oneLineIfPossible()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day). \(selectedWarning.dangerAccessibilityLabel)")
    }

    private var levelName: some View {
        Text(level.localizedName).font(.title3.bold())
    }

    private func heading(of part: ForecastPart) -> some View {
        HStack(spacing: 4) {
            Text(part.name)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .speechLocale(selectedWarning.textLanguageCode)
            if isCurrentPosition {
                Image(systemName: "location.fill")
                    .font(.caption2)
                    .accessibilityLabel(Text("Current position"))
                    .accessibilityRemoveTraits(.isImage)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private extension View {
    /// Slightly smaller text rather than a second line, which can push the page past
    /// one screen. Large text wraps, and the page scrolls.
    func oneLineIfPossible() -> some View { modifier(OneLineIfPossible()) }
}

private struct OneLineIfPossible: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content
            .lineLimit(dynamicTypeSize > .xLarge ? nil : 1)
            .minimumScaleFactor(0.8)
    }
}

#Preview("Warning Summary") {
    let warningDetailed: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    return WarningSummary(selectedWarning: warningDetailed[0])
        .containerBackground(warningDetailed[0].DangerLevel.color.gradient, for: .navigation)
}
