import WidgetKit
import SwiftUI

struct WarningEntry: TimelineEntry {
    let date: Date
    let currentWarning: AvalancheWarningSimple
    let warnings: [AvalancheWarningSimple]
    let configuration: SelectRegion
    var relevance: TimelineEntryRelevance?
    let hasError: Bool
    let errorMessage: String?
    var downloadedAt: Date? = nil
    var isCached = false

    var accessibilitySummary: String {
        if hasError { return "\(currentWarning.RegionName). \(errorMessage ?? String(localized: "No warning available"))" }
        return currentWarning.accessibilitySummary(downloadedAt: downloadedAt, isCached: isCached)
    }
}

func getWidgetURL(entry: WarningEntry) -> URL? {
#if os(watchOS)
    return URL(string: "no.follesoe.iVarsom.watchkitapp://region?id=\(entry.currentWarning.RegionId)")
#else
    return URL(string: "no.follesoe.iVarsom://region?id=\(entry.currentWarning.RegionId)")
#endif
}

struct LocationIconText: View {
    var text: String
    var config: SelectRegion
    var body: some View {
        Text(config.region?.id == "1" ?
            "\(Image(systemName: "location.fill")) \(text)" :
            "\(text)")
    }
}

struct SmallWarningWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    @Environment(\.showsWidgetContainerBackground) var showsWidgetContainerBackground
    @Environment(\.colorScheme) private var colorScheme
    var entry: WarningEntry

    var textColor: Color {
        // In vibrant mode (Lock Screen, StandBy night), use primary color
        if widgetRenderingMode == .vibrant {
            return .primary
        }
        // In StandBy day mode or CarPlay (no background), use primary for visibility
        if !showsWidgetContainerBackground {
            return .primary
        }
        // Normal mode with background - use contrast colors
        return entry.currentWarning.DangerLevel == .level5 ? .white : .black
    }

    var useTintableIcon: Bool {
        widgetRenderingMode != .fullColor || !showsWidgetContainerBackground
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                let symbolSize = min(54, geometry.size.height)
                HStack {
                    DangerIcon(dangerLevel: entry.currentWarning.DangerLevel,
                               useTintable: useTintableIcon)
                        .frame(width: symbolSize, height: symbolSize)
                        .overlay(alignment: .bottomTrailing) {
                            if entry.currentWarning.hasActiveEmergencyWarning {
                                EmergencyWarningIcon(colorScheme: colorScheme, size: 18)
                            }
                        }
                    Spacer()
                    Text(entry.currentWarning.DangerLevel.description)
                        .font(.system(size: symbolSize, weight: .heavy))
                        .foregroundStyle(textColor)
                }
                .frame(height: geometry.size.height)
            }
            .frame(minHeight: 32, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    if entry.isCached { Image(systemName: "clock.arrow.circlepath") }
                    LocationIconText(text: entry.currentWarning.formattedForecastDate(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), config: entry.configuration)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.caption2)
                Text(entry.currentWarning.RegionName)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                if let parts = entry.currentWarning.partsText {
                    parts
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(textColor)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
        }
        .padding(12)
        .containerBackground(for: .widget) {
            DangerGradient(dangerLevel: entry.currentWarning.DangerLevel)
        }
        .widgetURL(getWidgetURL(entry: entry))
    }
}

struct MediumWarningWidgetView: View {
    var entry: WarningEntry

    private var hasEmergency: Bool {
        entry.currentWarning.hasActiveEmergencyWarning
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                WarningSummary(
                    warning: entry.currentWarning,
                    mainTextFont: .system(size: 13),
                    regionNameFont: hasEmergency && geometry.size.height < 160 ? .system(size: 16) : .title3,
                    mainTextLineLimit: hasEmergency ? 3 : 4,
                    includeLocationIcon: entry.configuration.region?.regionId == 1,
                    compact: true)
                    .frame(maxHeight: .infinity)
                ForecastDownloadLabel(entry: entry)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(2)
                if entry.currentWarning.hasActiveEmergencyWarning,
                   let emergencyWarning = entry.currentWarning.EmergencyWarning {
                    EmergencyWarningBanner(message: emergencyWarning,
                                           textLanguageCode: entry.currentWarning.textLanguageCode,
                                           font: .system(size: 11),
                                           verticalPadding: 4)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
            }
            .padding(.bottom, 8)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .containerBackground(for: .widget) {
            DangerGradient(dangerLevel: entry.currentWarning.DangerLevel)
        }
        .widgetURL(getWidgetURL(entry: entry))
    }
}

struct StandardWarningWidgetView: View {
    var entry: WarningEntry
    var mainTextFont: Font

    var body: some View {
        VStack(spacing: 0) {
            WarningSummary(
                warning: entry.currentWarning,
                mainTextFont: mainTextFont,
                includeLocationIcon: entry.configuration.region?.regionId == 1)
                .frame(maxHeight: .infinity)
            ForecastDownloadLabel(entry: entry)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
            if entry.currentWarning.hasActiveEmergencyWarning,
               let emergencyWarning = entry.currentWarning.EmergencyWarning {
                EmergencyWarningBanner(message: emergencyWarning,
                                       textLanguageCode: entry.currentWarning.textLanguageCode,
                                       font: .caption,
                                       verticalPadding: 6)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
            WidgetDayStrip(entry: entry)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .layoutPriority(1)
        }
        .padding(.bottom, 12)
        .containerBackground(for: .widget) {
            DangerGradient(dangerLevel: entry.currentWarning.DangerLevel)
        }
        .widgetURL(getWidgetURL(entry: entry))
    }
}

/// Danger levels for each published day, highlighting the current forecast.
struct WidgetDayStrip: View {
    var entry: WarningEntry

    var body: some View {
        HStack {
            ForEach(entry.warnings.suffix(5)) { warning in
                DayCell(
                    dangerLevel: warning.DangerLevel,
                    date: warning.ValidFrom,
                    isSelected: warning.RegId == entry.currentWarning.RegId,
                    regionID: warning.RegionId)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 12)
    }
}

struct LargeWarningWidgetView: View {
    var entry: WarningEntry

    var body: some View {
        StandardWarningWidgetView(
            entry: entry,
            mainTextFont: .system(size: 15))
    }
}

struct ExtraLargeWarningWidgetView: View {
    var entry: WarningEntry

    var body: some View {
        StandardWarningWidgetView(
            entry: entry,
            mainTextFont: .system(size: 18))
    }
}

struct InlineWidgetView: View {
    var entry: WarningEntry

    var body: some View {
        ViewThatFits {
            Text("\(entry.isCached ? "↻ " : "")\(entry.currentWarning.RegionName): \(entry.currentWarning.DangerLevelName)")
            Text("\(entry.isCached ? "↻ " : "")\(entry.currentWarning.DangerLevel.description): \(entry.currentWarning.RegionName)")
                .lineLimit(1)
        }
        .widgetURL(getWidgetURL(entry: entry))
    }
}

struct CircleWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    var entry: WarningEntry

    var body: some View {
        Gauge(value: entry.currentWarning.DangerLevelNumeric, in: 1...5) {
        } currentValueLabel: {
            DangerIcon(dangerLevel: entry.currentWarning.DangerLevel,
                       useTintable: widgetRenderingMode != .fullColor)
            .padding(2)
        } minimumValueLabel: {
            Text("1").foregroundColor(DangerLevel.level1.color)
        } maximumValueLabel: {
            Text("5").foregroundColor(DangerLevel.level4.color)
        }
        #if os(watchOS)
        .widgetLabel {
            Text(entry.currentWarning.RegionName)
        }
        .gaugeStyle(CircularGaugeStyle(tint: Gradient(colors: [
            DangerLevel.level1.color,
            DangerLevel.level2.color,
            DangerLevel.level3.color,
            DangerLevel.level4.color,
            DangerLevel.level4.color])))
        #else
        .gaugeStyle(.accessoryCircular)
        #endif
        .widgetURL(getWidgetURL(entry: entry))
        .containerBackground(for: .widget) {}
    }
}

struct RectangleWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    @Environment(\.widgetContentMargins) var widgetContentMargins

    var entry: WarningEntry
    var body: some View {
        // The timeline owns the date window; this compact view shows four days.
        let filteredWarnings = Array(entry.warnings.suffix(4))

        let todayWarning = filteredWarnings.first(where: {
            $0.RegId == entry.currentWarning.RegId
        })

        VStack(alignment: .leading, spacing: 0) {
            if (entry.hasError){
                Text("Error")
                    .font(.caption2)
                Text(entry.errorMessage ?? entry.currentWarning.MainText)
                    .font(.system(size: 14))
            } else {
                HStack(spacing: 3) {
                    if entry.isCached { Image(systemName: "clock.arrow.circlepath") }
                    LocationIconText(text: entry.currentWarning.RegionName, config: entry.configuration)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.system(size: 11, weight: .bold))
                .widgetAccentable()
                HStack(spacing: 0) {
                    ForEach(filteredWarnings) { warning in
                        let isToday = warning.RegId == entry.currentWarning.RegId
                        VStack(spacing: 0) {
                            Text(warning.formattedForecastDate(.dateTime.weekday(.abbreviated)).uppercased())
                                .font(.system(size: 9))
                                .fontWeight(isToday ? .heavy : .regular)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            DangerIcon(dangerLevel: warning.DangerLevel, useTintable: widgetRenderingMode != .fullColor)
                                .padding(2)
                            Text(warning.DangerLevel.description)
                                .font(.system(size: 11))
                                .fontWeight(isToday ? .heavy : .regular)
                        }
                        .frame(maxWidth: .infinity)
                        if (warning.RegId != filteredWarnings.last?.RegId) {
                            Divider()
                        }
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            if let level = todayWarning?.DangerLevel {
                DangerGradient(dangerLevel: level)
            } else {
                DangerGradient(dangerLevel: DangerLevel.unknown)
            }
        }
        .padding(widgetContentMargins)
        .widgetURL(getWidgetURL(entry: entry))
    }
}

struct CornerWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    var entry: WarningEntry

    var body: some View {
        ZStack {
            DangerIcon(dangerLevel: entry.currentWarning.DangerLevel,
                       useTintable: widgetRenderingMode != .fullColor)
        }.widgetLabel {
            Text(entry.currentWarning.RegionName)
                .widgetAccentable()
        }
        .containerBackground(for: .widget) {}
    }
}

struct WarningWidgetView: View {
    @Environment(\.widgetFamily) var family: WidgetFamily
    var entry: WarningEntry

    var body: some View {
        WarningWidgetContent(family: family, entry: entry)
    }
}

/// Keep the fixed-canvas content independent of WidgetKit's read-only
/// environment so the exact shipped views can also be rendered in tests.
struct WarningWidgetContent: View {
    let family: WidgetFamily
    let entry: WarningEntry

    var body: some View {
        Group {
            if entry.hasError {
                UnavailableForecastWidgetView(family: family, entry: entry)
            } else {
                content
            }
        }
        // A widget has a fixed canvas. Keep Dynamic Type useful without letting
        // its metadata consume the entire canvas at accessibility sizes.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .widgetURL(getWidgetURL(entry: entry))
    }

    /// The tall extra-large family (iOS 27); checked outside the switch because
    /// its case is newer than the deployment target.
    private var isExtraLargePortrait: Bool {
        #if os(iOS)
            if #available(iOS 27, *) { return family == .systemExtraLargePortrait }
        #endif
        return false
    }

    private var accessibilityLabel: String {
        #if os(iOS)
            if isExtraLargePortrait { return entry.extendedAccessibilitySummary }
        #endif
        return entry.accessibilitySummary
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
            if isExtraLargePortrait {
                ExtraLargePortraitWarningWidgetView(entry: entry)
            } else {
                familyContent
            }
        #else
            familyContent
        #endif
    }

    @ViewBuilder
    private var familyContent: some View {
        switch family {
        case .systemSmall:
            SmallWarningWidgetView(entry: entry)
        case .systemMedium:
            MediumWarningWidgetView(entry: entry)
        case .systemLarge:
            LargeWarningWidgetView(entry: entry)
        #if os(iOS)
        case .systemExtraLarge:
            ExtraLargeWarningWidgetView(entry: entry)
        #endif
        case .accessoryCircular:
            CircleWidgetView(entry: entry)
        case .accessoryInline:
            InlineWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangleWidgetView(entry: entry)
#if os(watchOS)
        case .accessoryCorner:
            CornerWidgetView(entry: entry)
#endif
        default:
            SmallWarningWidgetView(entry: entry)
        }
    }
}

struct ForecastDownloadLabel: View {
    let entry: WarningEntry

    var body: some View {
        if let downloadedAt = entry.downloadedAt {
            HStack(spacing: 4) {
                if entry.isCached { Image(systemName: "clock.arrow.circlepath") }
                Text(entry.isCached ? "Saved forecast" : "Downloaded")
                Text(downloadedAt, format: .dateTime.day().month(.abbreviated).hour().minute())
            }
            .font(.caption2)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(entry.currentWarning.DangerLevel == .level5 ? .white : .black)
            .padding(.horizontal, 12)
            .padding(.bottom, 3)
        }
    }
}

private struct UnavailableForecastWidgetView: View {
    let family: WidgetFamily
    let entry: WarningEntry

    private var message: String {
        entry.errorMessage ?? String(localized: "No warning available")
    }

    private var isCompact: Bool {
        #if os(watchOS)
        return family == .accessoryCircular || family == .accessoryCorner
        #else
        return family == .accessoryCircular
        #endif
    }

    var body: some View {
        Group {
            if family == .accessoryInline {
                Text("\(message) · \(entry.currentWarning.RegionName)")
                    .lineLimit(1)
            } else if isCompact {
                Image(systemName: "exclamationmark.triangle")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.currentWarning.RegionName)
                        .font(family == .accessoryRectangular ? .system(size: 11, weight: .bold) : .headline)
                        .lineLimit(family == .accessoryRectangular ? 1 : 2)
                        .minimumScaleFactor(0.8)
                        .layoutPriority(1)
                    Text(entry.configuration.day == .tomorrow ? "Tomorrow" : "Current forecast")
                        .font(family == .accessoryRectangular ? .system(size: 9) : .caption)
                        .lineLimit(1)
                    Text(message)
                        .font(family == .accessoryRectangular ? .system(size: 11) : .caption)
                        .lineLimit(family == .accessoryRectangular ? 2 : 6)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(family == .accessoryRectangular ? 4 : 12)
            }
        }
        .containerBackground(for: .widget) { Color.gray.opacity(0.15) }
    }
}
