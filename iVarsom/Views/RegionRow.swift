import SwiftUI

/// A region and its levels, one line high. The days stand once, in the section's
/// header, so each level has to be in its own day's column.
struct RegionRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var region: RegionSummary
    /// The days in the header above.
    var days: [Date]

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: RegionDayMetrics.spacing))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(region.Name)
                    .font(.body)
                // The badge shows the highest level in a split region, or the
                // level where the person is.
                if let parts = region.AvalancheWarningList.first?.partsText {
                    parts
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if dynamicTypeSize.isAccessibilitySize {
                // Too little room for columns: every level gets its own day.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { labeledLevels }.fixedSize()
                    VStack(alignment: .leading, spacing: 8) { labeledLevels }
                }
            } else {
                RegionDayColumns(days: days) { day in
                    if let warning = warning(on: day) {
                        DangerBadge(dangerLevel: warning.DangerLevel, width: RegionDayMetrics.width, height: 26)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(region.spokenName), \(region.spokenLevels)")
    }

    private var labeledLevels: some View {
        ForEach(region.AvalancheWarningList) { warning in
            HStack(spacing: 8) {
                DangerBadge(dangerLevel: warning.DangerLevel, width: RegionDayMetrics.width, height: 26)
                Text(warning.formattedForecastDate(.dateTime.weekday(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func warning(on day: Date) -> AvalancheWarningSimple? {
        let calendar = ForecastSelection.calendar(regionID: region.id)
        return region.AvalancheWarningList.first { calendar.isDate($0.ValidFrom, inSameDayAs: day) }
    }
}

private enum RegionDayMetrics {
    static let width = 34.0
    static let spacing = 8.0
}

/// Columns of equal width for the days, in a section's header and in its rows.
struct RegionDayColumns<Content: View>: View {
    let days: [Date]
    @ViewBuilder var content: (Date) -> Content
    @ScaledMetric(relativeTo: .subheadline) private var width = RegionDayMetrics.width

    var body: some View {
        HStack(spacing: RegionDayMetrics.spacing) {
            ForEach(days, id: \.self) { day in
                ZStack { content(day) }
                    .frame(width: width)
            }
        }
    }
}

extension Collection<RegionSummary> {
    /// Every day that any of the regions has a forecast for, in order.
    var forecastDays: [Date] {
        guard let first else { return [] }
        let calendar = ForecastSelection.calendar(regionID: first.id)
        return Set(flatMap(\.AvalancheWarningList).map { calendar.startOfDay(for: $0.ValidFrom) }).sorted()
    }
}

#Preview("Region Rows") {
    List {
        Section {
            ForEach(testARegions.prefix(4)) { RegionRow(region: $0, days: testARegions.forecastDays) }
        }
    }
}

#Preview("Narrow Row — Largest Text") {
    RegionRow(region: testARegions[0], days: testARegions.forecastDays)
        .frame(width: 220)
        .environment(\.dynamicTypeSize, .accessibility5)
        .padding()
}
