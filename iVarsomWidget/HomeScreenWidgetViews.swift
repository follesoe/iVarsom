#if os(iOS)
    import SwiftUI
    import WidgetKit

    extension EnvironmentValues {
        /// Whether colors are shown as they are. The tinted and clear Home Screen looks
        /// keep only how opaque each pixel is, so that a filled shape hides what is on it.
        fileprivate var showsDangerColors: Bool { widgetRenderingMode == .fullColor }

        /// Whether the widget's own background is behind the content. StandBy, CarPlay
        /// and the tinted and clear looks remove it.
        fileprivate var isOnDangerColor: Bool { showsDangerColors && showsWidgetContainerBackground }
    }

    /// The day's danger level, with the region and date.
    struct SmallWarningWidgetView: View {
        let entry: WarningEntry

        var body: some View {
            ViewThatFits(in: .vertical) {
                content(showsChanges: true)
                content(showsChanges: false)
                content(showsChanges: false).dynamicTypeSize(.large)
                content(showsChanges: false).dynamicTypeSize(.xSmall)
            }
            .padding(12)
            .modifier(OnDangerColor(level: entry.currentWarning.DangerLevel))
        }

        private func content(showsChanges: Bool) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geometry in
                    let size = min(60, geometry.size.height)
                    HStack(spacing: 4) {
                        WidgetLevelNumber(level: entry.currentWarning.DangerLevel, size: size)
                        Spacer(minLength: 0)
                        // The larger sizes have room for the message itself.
                        if entry.currentWarning.hasActiveEmergencyWarning {
                            Image(systemName: "exclamationmark.circle.fill").font(.title3)
                        }
                        WidgetDangerIcon(level: entry.currentWarning.DangerLevel, size: size * 0.9)
                    }
                    .frame(height: size)
                }
                .frame(minHeight: 34, idealHeight: 34, maxHeight: .infinity)
                WidgetForecastTitle(entry: entry, nameFont: .headline, showsChanges: showsChanges)
            }
        }
    }

    /// The level and as much of the forecast text as there is room for.
    struct MediumWarningWidgetView: View {
        let entry: WarningEntry

        var body: some View {
            ViewThatFits(in: .vertical) {
                content(textHeight: 32, showsDownload: true)
                content(textHeight: 14, showsDownload: false)
                content(textHeight: nil, showsDownload: false)
                content(textHeight: nil, showsDownload: false).dynamicTypeSize(.large)
                content(textHeight: nil, showsDownload: false).dynamicTypeSize(.xSmall)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .modifier(OnDangerColor(level: entry.currentWarning.DangerLevel))
        }

        /// The text fills what is left over, but at least `textHeight`.
        private func content(textHeight: CGFloat?, showsDownload: Bool) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                WidgetForecastHeader(entry: entry, numberSize: 58, nameFont: .headline)
                WidgetEmergencyMessage(entry: entry, font: .caption2, backdrop: entry.currentWarning.DangerLevel)
                if let textHeight {
                    Text(entry.currentWarning.MainText)
                        .font(.footnote)
                        .frame(
                            maxWidth: .infinity, minHeight: textHeight, idealHeight: textHeight, maxHeight: .infinity,
                            alignment: .topLeading)
                } else {
                    Spacer(minLength: 0)
                }
                if showsDownload { ForecastDownloadLabel(entry: entry) }
            }
        }
    }

    /// The level above a sheet with the text and the days. Also the tall extra-large
    /// widget (iOS 27).
    struct LargeWarningWidgetView: View {
        let entry: WarningEntry
        var isTall = false

        var body: some View {
            GeometryReader { geometry in
                let scale = min(1, geometry.size.width / 340)
                VStack(spacing: 0) {
                    WidgetForecastHeader(
                        entry: entry, numberSize: (isTall ? 96 : 76) * scale,
                        nameFont: isTall ? .title2.bold() : .title3.bold())
                        .padding(.horizontal, 16)
                        .padding(.top, isTall ? 18 : 10)
                        .padding(.bottom, isTall ? 30 : 14)
                        .modifier(OnDangerColor(level: entry.currentWarning.DangerLevel))
                        .background(alignment: .bottom) {
                            WidgetSkyline(entry: entry, height: isTall ? 110 : 76, sheetEdge: .bottom)
                        }
                    WidgetForecastDetails(entry: entry, textFont: isTall ? .body : .subheadline, barStep: isTall ? 13 : 8)
                        .modifier(WidgetSheet(edge: .top))
                }
            }
        }
    }

    /// The level beside a sheet with the text and the days.
    struct ExtraLargeWarningWidgetView: View {
        let entry: WarningEntry

        var body: some View {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            WidgetLevelNumber(level: entry.currentWarning.DangerLevel, size: 104)
                            Spacer(minLength: 0)
                            WidgetDangerIcon(level: entry.currentWarning.DangerLevel, size: 80)
                        }
                        Spacer(minLength: 0)
                        WidgetForecastTitle(entry: entry, nameFont: .title2.bold())
                    }
                    .padding(16)
                    .frame(width: geometry.size.width * 0.36, height: geometry.size.height)
                    .modifier(OnDangerColor(level: entry.currentWarning.DangerLevel))
                    .background(alignment: .bottom) {
                        WidgetSkyline(entry: entry, height: geometry.size.height * 0.45, sheetEdge: .trailing)
                    }
                    WidgetForecastDetails(entry: entry, textFont: .callout, barStep: 9)
                        .modifier(WidgetSheet(edge: .leading))
                }
            }
        }
    }

    // MARK: - Parts

    /// Text on the danger color, or on whatever the system puts behind the widget.
    private struct OnDangerColor: ViewModifier {
        @Environment(\.isOnDangerColor) private var isOnDangerColor
        let level: DangerLevel

        func body(content: Content) -> some View {
            content.foregroundStyle(isOnDangerColor ? level.contentColor : Color.primary)
        }
    }

    /// Text of less importance. It needs more contrast on the wallpaper than on the sheet.
    private struct WidgetSecondaryText: ViewModifier {
        @Environment(\.showsDangerColors) private var showsDangerColors
        var isProminent = false

        func body(content: Content) -> some View {
            content.foregroundStyle(Color.primary.opacity(isProminent ? 1 : showsDangerColors ? 0.6 : 0.8))
        }
    }

    /// The surface for text and days below or beside the level. Without a danger color
    /// to stand out from, a fill would hide its own content.
    private struct WidgetSheet: ViewModifier {
        @Environment(\.isOnDangerColor) private var isOnDangerColor
        let edge: Edge
        static let cornerRadius = 18.0

        func body(content: Content) -> some View {
            content
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if isOnDangerColor {
                        UnevenRoundedRectangle(
                            topLeadingRadius: Self.cornerRadius,
                            bottomLeadingRadius: edge == .leading ? Self.cornerRadius : 0,
                            topTrailingRadius: edge == .top ? Self.cornerRadius : 0)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    }
                }
        }
    }

    /// The region's skyline, continuing behind the rounded corners of the sheet next to it.
    private struct WidgetSkyline: View {
        @Environment(\.isOnDangerColor) private var isOnDangerColor
        let entry: WarningEntry
        let height: CGFloat
        let sheetEdge: Edge.Set

        var body: some View {
            if isOnDangerColor {
                MountainSkyline(dangerLevel: entry.currentWarning.DangerLevel, regionID: entry.currentWarning.RegionId)
                    .frame(height: height)
                    .padding(sheetEdge, -WidgetSheet.cornerRadius)
            }
        }
    }

    private struct WidgetLevelNumber: View {
        let level: DangerLevel
        let size: CGFloat

        var body: some View {
            Text(level.description)
                .font(.system(size: size, weight: .heavy))
                .fixedSize()
                // A digit has more room above it than its size suggests.
                .padding(.vertical, -size * 0.12)
                .widgetAccentable()
        }
    }

    private struct WidgetDangerIcon: View {
        @Environment(\.isOnDangerColor) private var isOnDangerColor
        let level: DangerLevel
        let size: CGFloat

        var body: some View {
            if level != .unknown {
                DangerIcon(dangerLevel: level, useTintable: !isOnDangerColor)
                    .frame(width: size, height: size)
                    .widgetAccentable()
            }
        }
    }

    /// The level's name, the region, the date and changes during the day.
    private struct WidgetForecastTitle: View {
        let entry: WarningEntry
        let nameFont: Font
        var showsChanges = true

        private var warning: AvalancheWarningSimple { entry.currentWarning }

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                Text(warning.DangerLevel.localizedName)
                    .font(nameFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                LocationIconText(text: warning.RegionName, config: entry.configuration)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let parts = warning.partsText {
                    parts
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if showsChanges {
                    ForEach(warning.dangerChanges, id: \.self) { change in
                        Text("\(Image(systemName: change.symbolName)) \(change.shortDescription)")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                }
                HStack(spacing: 3) {
                    if entry.isCached { Image(systemName: "clock.arrow.circlepath") }
                    Text(warning.formattedForecastDate(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.caption2)
                .textCase(.uppercase)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct WidgetForecastHeader: View {
        let entry: WarningEntry
        let numberSize: CGFloat
        let nameFont: Font

        var body: some View {
            HStack(spacing: 12) {
                WidgetLevelNumber(level: entry.currentWarning.DangerLevel, size: numberSize)
                WidgetForecastTitle(entry: entry, nameFont: nameFont)
                    .frame(maxWidth: .infinity, alignment: .leading)
                WidgetDangerIcon(level: entry.currentWarning.DangerLevel, size: numberSize * 0.85)
            }
            .layoutPriority(1)
        }
    }

    /// The forecast text, the next days' texts if there is room, and every day's level.
    private struct WidgetForecastDetails: View {
        let entry: WarningEntry
        let textFont: Font
        let barStep: CGFloat

        var body: some View {
            ViewThatFits(in: .vertical) {
                content(upcomingDays: 2, lines: nil)
                content(upcomingDays: 2, lines: 3)
                content(upcomingDays: 2, lines: 2)
                content(upcomingDays: 1, lines: nil)
                content(upcomingDays: 1, lines: 3)
                content(upcomingDays: 1, lines: 1)
                content(upcomingDays: 0, lines: nil)
                shortened(showsDays: true)
                shortened(showsDays: false)
            }
        }

        private func content(upcomingDays: Int, lines: Int?) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                WidgetEmergencyMessage(entry: entry, font: .footnote)
                mainText.fixedSize(horizontal: false, vertical: true)
                ForEach(entry.upcomingWarnings.prefix(upcomingDays)) { warning in
                    UpcomingForecastRow(warning: warning, now: entry.date, lines: lines)
                }
                Spacer(minLength: 0)
                footer(showsDays: true)
            }
        }

        /// Cuts the text off, rather than the emergency message or the days.
        private func shortened(showsDays: Bool) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                WidgetEmergencyMessage(entry: entry, font: .footnote)
                mainText.frame(idealHeight: 40, maxHeight: .infinity, alignment: .topLeading)
                footer(showsDays: showsDays)
            }
        }

        private var mainText: some View {
            Text(entry.currentWarning.MainText)
                .font(textFont)
                .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func footer(showsDays: Bool) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                if showsDays, entry.warnings.count > 1 { WidgetDayBars(entry: entry, step: barStep) }
                ForecastDownloadLabel(entry: entry)
                    .modifier(WidgetSecondaryText())
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
        }
    }

    private struct UpcomingForecastRow: View {
        @Environment(\.showsDangerColors) private var showsDangerColors
        let warning: AvalancheWarningSimple
        let now: Date
        let lines: Int?

        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                Text(warning.DangerLevel.description)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(showsDangerColors ? warning.DangerLevel.contentColor : Color.primary)
                    .frame(width: 32, height: 32)
                    .background { WidgetLevelShape(level: warning.DangerLevel, cornerRadius: 8) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "\(day) · \(warning.DangerLevel.localizedName)")
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if !warning.MainText.isEmpty {
                        Text(warning.MainText)
                            .font(.footnote)
                            .modifier(WidgetSecondaryText())
                            .lineLimit(lines)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
        }

        private var day: String {
            ForecastSelection.dayLabel(warning.ValidFrom, regionID: warning.RegionId, now: now)
        }
    }

    /// Each published day's level as a bar, like the days on the app's forecast page.
    private struct WidgetDayBars: View {
        @Environment(\.showsDangerColors) private var showsDangerColors
        let entry: WarningEntry
        /// How much taller a bar is for each level.
        let step: CGFloat

        var body: some View {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(entry.warnings.suffix(6)) { warning in
                    let isCurrent = warning.RegId == entry.currentWarning.RegId
                    VStack(spacing: 3) {
                        Text(warning.DangerLevel.description)
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundStyle(showsDangerColors ? warning.DangerLevel.contentColor : Color.primary)
                            .padding(.top, 3)
                            .frame(maxWidth: .infinity)
                            .frame(height: height(warning.DangerLevel), alignment: .top)
                            .background {
                                WidgetLevelShape(level: warning.DangerLevel, cornerRadius: 8, isSelected: isCurrent)
                            }
                        Text(warning.formattedForecastDate(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 12, weight: isCurrent ? .bold : .regular))
                            .modifier(WidgetSecondaryText(isProminent: isCurrent))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
        }

        private func height(_ level: DangerLevel) -> CGFloat {
            16 + step * max(1, Double(level.rawValue) ?? 0)
        }
    }

    /// A filled shape in the danger color. Where colors are removed it lets the
    /// background through, so that the number on it stays visible.
    private struct WidgetLevelShape: View {
        @Environment(\.showsDangerColors) private var showsDangerColors
        let level: DangerLevel
        let cornerRadius: CGFloat
        var isSelected = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: cornerRadius)
            shape
                .fill(showsDangerColors ? AnyShapeStyle(level.color.gradient) : AnyShapeStyle(Color.primary.opacity(0.18)))
                .overlay {
                    if isSelected { shape.strokeBorder(Color.primary, lineWidth: 2.5) }
                }
        }
    }

    /// The whole message: the forecast text gives way to it.
    private struct WidgetEmergencyMessage: View {
        @Environment(\.showsDangerColors) private var showsDangerColors
        @Environment(\.isOnDangerColor) private var isOnDangerColor
        let entry: WarningEntry
        let font: Font
        /// The danger color behind the message, when it is not on the sheet.
        var backdrop: DangerLevel? = nil

        private var colors: (text: Color, fill: Color) {
            guard showsDangerColors else { return (.primary, .primary.opacity(0.18)) }
            guard let backdrop, isOnDangerColor else { return (Color(uiColor: .systemBackground), .primary) }
            return (backdrop == .level5 ? .black : .white, backdrop.contentColor)
        }

        var body: some View {
            if entry.currentWarning.hasActiveEmergencyWarning, let message = entry.currentWarning.EmergencyWarning {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(message)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(font.weight(.semibold))
                .minimumScaleFactor(0.7)
                .foregroundStyle(colors.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(colors.fill, in: .rect(cornerRadius: 10))
                .layoutPriority(1)
            }
        }
    }

    private struct ForecastDownloadLabel: View {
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
            }
        }
    }

    extension WarningEntry {
        /// The next two published forecasts after the current one.
        var upcomingWarnings: [AvalancheWarningSimple] {
            Array(warnings.filter { $0.ValidFrom > currentWarning.ValidFrom }.prefix(2))
        }

        /// The summary plus the coming days, for the sizes that can show them.
        var extendedAccessibilitySummary: String {
            guard !hasError else { return accessibilitySummary }
            let upcoming = upcomingWarnings.map { warning in
                let day = ForecastSelection.dayLabel(warning.ValidFrom, regionID: warning.RegionId, now: date)
                return "\(day): \(warning.dangerAccessibilityLabel). \(warning.MainText)"
            }
            return ([accessibilitySummary] + upcoming).joined(separator: " ")
        }
    }
#endif
