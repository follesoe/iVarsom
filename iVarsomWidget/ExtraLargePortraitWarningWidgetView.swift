#if os(iOS)
    import SwiftUI
    import WidgetKit

    /// The tall extra-large widget (iOS 27): today's forecast followed by the coming
    /// days' forecast text, which other sizes have no room for.
    struct ExtraLargePortraitWarningWidgetView: View {
        @Environment(\.widgetRenderingMode) private var widgetRenderingMode
        @Environment(\.showsWidgetContainerBackground) private var showsWidgetContainerBackground
        var entry: WarningEntry

        /// The forecast rows have no background of their own: like the small
        /// widget, use the primary color when vibrant or without the container
        /// background, and contrast with the danger color otherwise.
        private var textColor: Color {
            if widgetRenderingMode == .vibrant || !showsWidgetContainerBackground { return .primary }
            return entry.currentWarning.DangerLevel == .level5 ? .white : .black
        }

        var body: some View {
            VStack(spacing: 0) {
                WarningSummary(
                    warning: entry.currentWarning,
                    mainTextFont: .system(size: 17),
                    mainTextLineLimit: 8,
                    includeLocationIcon: entry.configuration.region?.regionId == 1)
                    .frame(maxHeight: .infinity)
                ForecastDownloadLabel(entry: entry)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(2)
                if entry.currentWarning.hasActiveEmergencyWarning,
                    let emergencyWarning = entry.currentWarning.EmergencyWarning
                {
                    EmergencyWarningBanner(
                        message: emergencyWarning,
                        textLanguageCode: entry.currentWarning.textLanguageCode,
                        font: .caption,
                        verticalPadding: 6)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
                VStack(spacing: 4) {
                    ForEach(entry.upcomingWarnings) { warning in
                        UpcomingForecastRow(warning: warning, now: entry.date, textColor: textColor)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .padding(.vertical, 8)
                WidgetDayStrip(entry: entry)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
            .padding(.bottom, 12)
            .containerBackground(for: .widget) {
                DangerGradient(dangerLevel: entry.currentWarning.DangerLevel)
            }
            .widgetURL(getWidgetURL(entry: entry))
        }
    }

    private struct UpcomingForecastRow: View {
        let warning: AvalancheWarningSimple
        let now: Date
        let textColor: Color

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                WarningLevelCell(dangerLevel: warning.DangerLevel)
                    .frame(width: 36, height: 36)
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ForecastSelection.dayLabel(warning.ValidFrom, regionID: warning.RegionId, now: now))
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .lineLimit(1)
                    Text(warning.MainText)
                        .font(.system(size: 14))
                        .lineLimit(3)
                }
                .foregroundStyle(textColor)
                Spacer(minLength: 0)
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }

    extension WarningEntry {
        /// The next two published forecasts after the current one.
        var upcomingWarnings: [AvalancheWarningSimple] {
            Array(warnings.filter { $0.ValidFrom > currentWarning.ValidFrom }.prefix(2))
        }

        /// The summary plus the coming days, matching the tall widget's content.
        var extendedAccessibilitySummary: String {
            guard !hasError else { return accessibilitySummary }
            let upcoming = upcomingWarnings.map { warning in
                let day = ForecastSelection.dayLabel(warning.ValidFrom, regionID: warning.RegionId, now: date)
                let level = String(
                    localized: "Danger level \(warning.DangerLevel.description), \(warning.DangerLevel.localizedName)")
                return "\(day): \(level). \(warning.MainText)"
            }
            return ([accessibilitySummary] + upcoming).joined(separator: " ")
        }
    }
#endif
