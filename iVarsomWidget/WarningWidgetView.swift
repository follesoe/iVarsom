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

extension WarningEntry {
    /// For a widget that waits for its first forecast. The system hides the text but
    /// not the color, so it must not have a danger level or name a region.
    static func placeholder(now: Date) -> WarningEntry {
        let warning = AvalancheWarningSimple(
            RegId: 0, RegionId: 0, RegionName: String(localized: "Region"), RegionTypeName: "A",
            ValidFrom: now, ValidTo: now, NextWarningTime: now, PublishTime: now, DangerLevel: .unknown,
            MainText: String(localized: "Not assessed"), LangKey: 2)
        return WarningEntry(
            date: now, currentWarning: warning, warnings: [], configuration: SelectRegion(),
            hasError: false, errorMessage: nil)
    }

    /// For the widget gallery when no forecast has been downloaded. The text says
    /// that it is an example.
    static func example(now: Date) -> WarningEntry {
        let region = RegionOption.defaultOption
        let calendar = ForecastSelection.calendar(regionID: region.id)
        let today = calendar.startOfDay(for: now)
        let levels: [DangerLevel] = [.level2, .level2, .level3, .level3, .level2, .level1]
        let warnings = levels.enumerated().map { index, level in
            let day = calendar.date(byAdding: .day, value: index - 3, to: today)!
            return AvalancheWarningSimple(
                RegId: index + 1, RegionId: region.id, RegionName: region.name, RegionTypeName: "A",
                ValidFrom: day, ValidTo: calendar.date(byAdding: .day, value: 1, to: day)!,
                NextWarningTime: day, PublishTime: day, DangerLevel: level,
                MainText: index == 3 ? String(localized: "This is an example. Choose a region to see its forecast.") : "",
                LangKey: 2)
        }
        return WarningEntry(
            date: now, currentWarning: warnings[3], warnings: warnings, configuration: SelectRegion(),
            hasError: false, errorMessage: nil)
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
            "\(Image(systemName: "location.fill"))\u{00A0}\(text)" :
            "\(text)")
    }
}

struct InlineWidgetView: View {
    var entry: WarningEntry

    var body: some View {
        let level = entry.currentWarning.DangerLevel
        let saved = entry.isCached ? "↻ " : ""
        ViewThatFits {
            Text(verbatim: "\(saved)\(level.description) \(level.localizedName) · \(entry.currentWarning.RegionName)")
            Text(verbatim: "\(saved)\(level.description) · \(entry.currentWarning.RegionName)")
                .lineLimit(1)
        }
    }
}

struct CircleWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    var entry: WarningEntry

    var body: some View {
        let level = entry.currentWarning.DangerLevel
        Gauge(value: entry.currentWarning.DangerLevelNumeric, in: 1...5) {
            DangerIcon(dangerLevel: level, useTintable: widgetRenderingMode != .fullColor)
        } currentValueLabel: {
            Text(level.description)
                .fontWeight(.heavy)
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
    }
}

struct RectangleWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    @Environment(\.widgetContentMargins) var widgetContentMargins

    var entry: WarningEntry
    var body: some View {
        // The timeline owns the date window; this compact view shows four days.
        let filteredWarnings = Array(entry.warnings.suffix(4))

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
        .padding(widgetContentMargins)
    }
}

#if os(watchOS)
struct CornerWidgetView: View {
    @Environment(\.widgetRenderingMode) var widgetRenderingMode
    var entry: WarningEntry

    var body: some View {
        HStack(spacing: 1) {
            Text(entry.currentWarning.DangerLevel.description)
                .font(.system(size: 24, weight: .heavy))
            DangerIcon(dangerLevel: entry.currentWarning.DangerLevel,
                       useTintable: widgetRenderingMode != .fullColor)
                .frame(width: 18)
        }
        .widgetLabel {
            Text(entry.currentWarning.RegionName)
                .widgetAccentable()
        }
    }
}
#endif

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
        .containerBackground(for: .widget) { background }
        .widgetURL(getWidgetURL(entry: entry))
    }

    /// The widget's only opaque background, which the system removes in StandBy and
    /// in the tinted and clear Home Screen looks. The views draw nothing opaque of
    /// their own there: it would cover the text on it.
    @ViewBuilder
    var background: some View {
        let level = entry.currentWarning.DangerLevel
        if entry.hasError {
            Color.gray.opacity(0.15)
        } else {
            switch family {
            #if os(iOS)
            case .systemSmall, .systemMedium:
                DangerBackground(dangerLevel: level, regionID: entry.currentWarning.RegionId, skylineHeight: 48)
            #endif
            case .accessoryInline, .accessoryCircular:
                Color.clear
            #if os(watchOS)
            case .accessoryCorner:
                Color.clear
            #endif
            default:
                DangerGradient(dangerLevel: level)
            }
        }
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
            if [.systemLarge, .systemExtraLarge].contains(family) || isExtraLargePortrait {
                return entry.extendedAccessibilitySummary
            }
        #endif
        return entry.accessibilitySummary
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        #if os(iOS)
        case .systemSmall:
            SmallWarningWidgetView(entry: entry)
        case .systemMedium:
            MediumWarningWidgetView(entry: entry)
        case .systemLarge:
            LargeWarningWidgetView(entry: entry)
        case .systemExtraLarge:
            ExtraLargeWarningWidgetView(entry: entry)
        #endif
        case .accessoryCircular:
            CircleWidgetView(entry: entry)
        case .accessoryInline:
            InlineWidgetView(entry: entry)
        #if os(watchOS)
        case .accessoryCorner:
            CornerWidgetView(entry: entry)
        #endif
        default:
            #if os(iOS)
            if isExtraLargePortrait {
                LargeWarningWidgetView(entry: entry, isTall: true)
            } else {
                RectangleWidgetView(entry: entry)
            }
            #else
            RectangleWidgetView(entry: entry)
            #endif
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
    }
}
