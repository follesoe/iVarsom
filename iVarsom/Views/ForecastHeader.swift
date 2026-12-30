import SwiftUI

/// The day's danger level at the top of the forecast page.
struct ForecastHeader: View {
    let warning: AvalancheWarningDetailed
    /// The part of a split region that the person is in.
    var localPartID: Int? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 104.0
    @ScaledMetric(relativeTo: .largeTitle) private var symbolWidth = 76.0

    private var level: DangerLevel { warning.DangerLevel }
    private var parts: AvalancheWarningSimple { warning.summary.forecast(inPart: localPartID) }
    private var dateText: String {
        ForecastSelection.dayTitle(warning.ValidFrom, regionID: warning.RegionId, now: .current)
    }

    private var spokenText: String {
        [warning.RegionName, dateText, warning.dangerAccessibilityLabel, parts.partsAccessibilityLabel]
            .compactMap(\.self).joined(separator: ". ")
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        number
                        Spacer()
                        symbol
                    }
                    texts
                }
            } else {
                HStack(spacing: 14) {
                    number
                    texts
                    symbol
                }
            }
        }
        .foregroundStyle(level.contentColor)
        .padding(.top, 24)
        .padding(.bottom, 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
        .accessibilityAddTraits(.isHeader)
    }

    private var number: some View {
        Text(level.description)
            .font(.system(size: min(numberSize, 150), weight: .heavy))
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(warning.DangerLevelNumeric)))
            .fixedSize()
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(level.localizedName)
                .font(.title.bold())
                .minimumScaleFactor(0.8)
            Text(dateText)
                .font(.subheadline)
            // A split region's level is the highest of these.
            if let partsText = parts.partsText {
                partsText.font(.subheadline.weight(.semibold))
            }
            ForEach(warning.dangerChanges, id: \.self) { change in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: change.symbolName)
                    Text(change.shortDescription)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var symbol: some View {
        if level != .unknown {
            DangerIcon(dangerLevel: level)
                .frame(width: min(symbolWidth, 110))
        }
    }
}

/// The danger level's color behind the header. It continues below the navigation
/// bar and when the page is pulled down, and fades out behind the first card.
struct ForecastBackdrop: View {
    let dangerLevel: DangerLevel
    let regionID: Int
    let headerHeight: CGFloat
    private let overshoot = 700.0
    private let fade = 100.0

    var body: some View {
        DangerBackground(dangerLevel: dangerLevel, regionID: regionID, skylineHeight: 190)
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: fade)
                }
            }
            .frame(height: overshoot + headerHeight + 80)
            .offset(y: -overshoot)
            .allowsHitTesting(false)
    }
}

/// The week's danger levels as bars, so that the trend shows at a glance. Choosing
/// a bar shows that day's forecast.
struct ForecastWeekStrip: View {
    let warnings: [AvalancheWarningDetailed]
    @Binding var selectedWarningID: Int?
    /// Earlier days that are still loading, so that the bars don't move when they
    /// arrive.
    var pendingDays = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var barStep = 13.0
    @ScaledMetric(relativeTo: .subheadline) private var minimumBarWidth = 32.0
    @State private var choices = 0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bars
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { bars }
                    .onChange(of: selectedWarningID, initial: true) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.background.secondary, in: .rect(cornerRadius: ForecastCardStyle.cornerRadius))
        .sensoryFeedback(.selection, trigger: choices)
    }

    private var bars: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<pendingDays, id: \.self) { _ in
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(.quaternary)
                        .frame(height: barHeight(.level1))
                    Text(verbatim: " ").font(.caption)
                }
                .frame(minWidth: minimumBarWidth, maxWidth: 72)
                .accessibilityHidden(true)
            }
            ForEach(warnings) { warning in
                Button { select(warning) } label: { bar(warning) }
                    .buttonStyle(.plain)
                    .id(warning.id)
            }
        }
    }

    private func select(_ warning: AvalancheWarningDetailed) {
        guard warning.id != selectedWarningID else { return }
        choices += 1
        withAnimation(reduceMotion ? nil : .snappy) { selectedWarningID = warning.id }
    }

    private func barHeight(_ level: DangerLevel) -> CGFloat {
        // Not assessed is the lowest, but has room for its question mark.
        barStep * (1.4 + max(0.7, Double(level.rawValue) ?? 0))
    }

    private func bar(_ warning: AvalancheWarningDetailed) -> some View {
        let isSelected = warning.id == selectedWarningID
        let shape = RoundedRectangle(cornerRadius: 9)
        return VStack(spacing: 5) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption)
                .opacity(warning.hasActiveEmergencyWarning ? 1 : 0)
            shape
                .fill(warning.DangerLevel.color.gradient)
                .frame(height: barHeight(warning.DangerLevel))
                .overlay(alignment: .top) {
                    Text(warning.DangerLevel.description)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(warning.DangerLevel.contentColor)
                        .padding(.top, 5)
                }
                .overlay {
                    if isSelected { shape.strokeBorder(.primary, lineWidth: 2.5) }
                }
            Text(warning.formattedForecastDate(.dateTime.weekday(.abbreviated)))
                .font(.caption.weight(isSelected ? .bold : .regular))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
        }
        .frame(minWidth: minimumBarWidth, maxWidth: 72)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(warning.formattedForecastDate(.dateTime.weekday(.wide).day().month(.wide))), \(warning.dangerAccessibilityLabel)")
        .accessibilityValue(warning.hasActiveEmergencyWarning ? String(localized: "Emergency warning") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Header") {
    @Previewable @State var selected: Int?
    let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    ScrollView {
        VStack {
            ForecastHeader(warning: warnings.first { $0.id == selected } ?? warnings[0])
            ForecastWeekStrip(warnings: warnings, selectedWarningID: $selected)
        }
        .padding(.horizontal)
        .background(alignment: .top) {
            ForecastBackdrop(dangerLevel: warnings[0].DangerLevel, regionID: 3003, headerHeight: 190)
        }
    }
}
