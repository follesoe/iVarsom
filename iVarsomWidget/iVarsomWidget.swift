import WidgetKit
import SwiftUI

struct iVarsomWidget: Widget {
    let kind: String = "iVarsomWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectRegion.self,
            provider: Provider()) { entry in
                WarningWidgetView(entry: entry)
                    .environment(\.accessibilityBridgeDisabled, true)
        }
        .configurationDisplayName("Avalanche forecast")
        .description("Current or tomorrow's published forecast for Norway and Sweden.")
        .contentMarginsDisabled()
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        #if os(watchOS)
            return [.accessoryInline, .accessoryCircular, .accessoryCorner, .accessoryRectangular]
        #else
            var families: [WidgetFamily] = [
                .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
                .accessoryInline, .accessoryCircular, .accessoryRectangular,
            ]
            if #available(iOS 27, *) { families.insert(.systemExtraLargePortrait, at: 4) }
            return families
        #endif
    }
}

@main
struct AvalancheWidgetBundle: WidgetBundle {
    var body: some Widget {
        iVarsomWidget()
        #if !targetEnvironment(macCatalyst)
        OpenForecastControl()
        #endif
    }
}
