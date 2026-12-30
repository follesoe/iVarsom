import SwiftUI

/// A reading layout for share images.
struct ForecastSummaryCard: View {
    let warning: AvalancheWarningDetailed
    var showsRegionName = true
    /// The part of a split region that the bulletin covers.
    var part: ForecastPart? = nil
    /// Whether the person is in that part.
    var isCurrentPosition = false
    var translatedTexts: [String: String] = [:]
    var translatedLanguageCode: String? = nil
    @ScaledMetric(relativeTo: .title) private var symbolSize = 44.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Above the level, so that the two cards of a split region are told
            // apart before their levels are read.
            if let part {
                ForecastPartHeading(
                    part: part, regionID: warning.RegionId, textLanguageCode: warning.textLanguageCode,
                    isCurrentPosition: isCurrentPosition)
                    .padding([.horizontal, .top])
            }
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        dangerSymbol
                        Text(warning.DangerLevel.localizedName).font(.headline)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        dangerSymbol
                        Text(warning.DangerLevel.localizedName).font(.headline)
                    }
                }
                DangerChangeLabels(changes: warning.dangerChanges)
                    .font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .foregroundStyle(warning.DangerLevel == .level5 ? .white : .black)
            .background(warning.DangerLevel.color)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(warning.dangerAccessibilityLabel)

            VStack(alignment: .leading, spacing: 12) {
                if showsRegionName {
                    Text(warning.RegionName)
                        .font(.headline)
                        .speechLocale(for: warning.RegionId)
                }
                Text(warning.formattedForecastDate(.init(date: .complete, time: .omitted)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(translatedTexts[warning.MainText] ?? warning.MainText)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .speechLocale(translatedLanguageCode ?? warning.textLanguageCode)
            }
            .padding([.horizontal, .bottom])
            #if os(iOS)
            .textSelection(.enabled)
            #endif
        }
        .background(.background.secondary)
    }

    private var dangerSymbol: some View {
        HStack(spacing: 12) {
            DangerIcon(dangerLevel: warning.DangerLevel)
                .frame(width: symbolSize, height: symbolSize)
            Text(warning.DangerLevel.description)
                .font(.largeTitle.weight(.heavy))
        }
    }
}

/// When the danger rises or falls during the day.
struct DangerChangeLabels: View {
    let changes: [DangerChange]

    var body: some View {
        ForEach(changes, id: \.self) { change in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: change.symbolName)
                Text(change.localizedDescription)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The name of a part of a split region, and the places in it.
struct ForecastPartHeading: View {
    let part: ForecastPart
    let regionID: Int
    let textLanguageCode: String
    var isCurrentPosition = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(part.name)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                    .speechLocale(textLanguageCode)
                if isCurrentPosition {
                    Image(systemName: "location.fill")
                        .font(.subheadline)
                        .accessibilityLabel(Text("Current position"))
                        .accessibilityRemoveTraits(.isImage)
                }
            }
            if let places = part.places {
                Text(places)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .speechLocale(for: regionID)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
