import SwiftUI

/// A reading layout for the app and share images. Widgets use the bounded
/// summary below.
struct ForecastSummaryCard: View {
    let warning: any AvalancheWarningProtocol
    var showsRegionName = true
    var translatedTexts: [String: String] = [:]
    var translatedLanguageCode: String? = nil
    @ScaledMetric(relativeTo: .title) private var symbolSize = 44.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .foregroundStyle(warning.DangerLevel == .level5 ? .white : .black)
            .background(warning.DangerLevel.color)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Danger level \(warning.DangerLevel.description), \(warning.DangerLevel.localizedName)"))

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

struct WarningSummary: View {
    var warning: any AvalancheWarningProtocol
    var mainTextFont: Font = .body
    var regionNameFont: Font = .title3
    var mainTextLineLimit: Int = .max
    var includeLocationIcon: Bool = false
    var compact: Bool = false
    var translatedTexts: [String: String] = [:]
    var translatedLanguageCode: String? = nil
    
    var textColor: Color {
        return warning.DangerLevel == .level5 ? .white : .black
    }
    
    var body: some View {        
        let warningDate = warning.formattedForecastDate(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        HStack(spacing: 8) {
            GeometryReader { geometry in
                WarningSymbolLevel(
                    dangerLevel: warning.DangerLevel,
                    size: min(compact ? 44 : 54, max(24, (geometry.size.height - 12) / 2.4)))
            }
            .frame(width: compact ? 64 : 80)
            .speechLocale(warning.textLanguageCode)
            VStack(alignment: .leading, spacing: 3) {
                Text(includeLocationIcon ?
                     "\(Image(systemName: "location.fill")) \(warningDate)" :
                        "\(warningDate)")
                    .textCase(.uppercase)
                    .font(.caption2)
                    .foregroundColor(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(2)
                Text(warning.RegionName)
                    .font(regionNameFont)
                    .fontWeight(.bold)
                    .foregroundColor(textColor)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)
                    .speechLocale(for: warning.RegionId)
                Text(translatedTexts[warning.MainText] ?? warning.MainText)
                    .font(mainTextFont)
                    .foregroundColor(textColor)
                    .lineLimit(mainTextLineLimit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .speechLocale(translatedLanguageCode ?? warning.textLanguageCode)
            }
            .padding(.vertical, 8)
            DangerScale(dangerLevel: warning.DangerLevel)
                .frame(width: 8)
        }
        .background(DangerGradient(dangerLevel: warning.DangerLevel))
    }
}

struct WarningSummary_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            WarningSummary(warning: testWarningLevel0)
                .previewLayout(.fixed(width: 340, height: 180))
            
            WarningSummary(warning: testWarningLevel1, includeLocationIcon: true)
                .previewLayout(.fixed(width: 340, height: 180))
            
            WarningSummary(warning: testWarningLevel2)
                .previewLayout(.fixed(width: 340, height: 180))
            
            WarningSummary(warning: testWarningLevel3)
                .previewLayout(.fixed(width: 340, height: 180))
            
            WarningSummary(warning: testWarningLevel4)
                .previewLayout(.fixed(width: 340, height: 180))
        }
    }
}
