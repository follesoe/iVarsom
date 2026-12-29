#if DEBUG
import WidgetKit
import SwiftUI
import Intents
import CoreLocation

@MainActor
let testWarnings = createTestWarnings()

@MainActor
let errorEntry = Provider().errorEntry(errorMessage: "Error message")

func createEntry(currentWarning: AvalancheWarningSimple,
                 allWarnings: [AvalancheWarningSimple]) -> WarningEntry {
    return WarningEntry(
        date: Date.current,
        currentWarning: currentWarning,
        warnings: allWarnings,
        configuration: SelectRegion(),
        relevance: TimelineEntryRelevance(score: 1.0),
        hasError: false,
        errorMessage: nil,
        downloadedAt: Date.current);
}

#Preview("Inline", as: .accessoryInline) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel3,
                allWarnings: [testWarningLevel3])
}

#Preview("Circular", as: .accessoryCircular) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel3,
                allWarnings: [testWarningLevel3])
}

#Preview("Rectangular", as: .accessoryRectangular) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarnings[0],
                allWarnings: testWarnings)
}

#Preview("Error State Small", as: .systemSmall) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    errorEntry
}

#Preview("Level 2 Small", as: .systemSmall) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel2,
                allWarnings: [testWarningLevel2])
}

#Preview("Level 3 Small", as: .systemSmall) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel3,
                allWarnings: [testWarningLevel3])
}

#Preview("Level 4 Medium", as: .systemMedium) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel4,
                allWarnings: [testWarningLevel4])
}

#Preview("Level 0 Medium", as: .systemMedium) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel0,
                allWarnings: [testWarningLevel0])
}

#Preview("Large", as: .systemLarge) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarnings[0],
                allWarnings: testWarnings)
}

#Preview("Extra Large", as: .systemExtraLarge) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarnings[0],
                allWarnings: testWarnings)
}

@available(iOS 27, *)
#Preview("Extra Large Portrait", as: .systemExtraLargePortrait) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarnings[0],
                allWarnings: testWarnings)
}

// MARK: - StandBy Previews

#Preview("StandBy Small", as: .systemSmall) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel3,
                allWarnings: [testWarningLevel3])
}

#Preview("StandBy Rectangular", as: .accessoryRectangular) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarnings[0],
                allWarnings: testWarnings)
}

#Preview("StandBy Circular", as: .accessoryCircular) {
    iVarsomWidget()
} timeline: {
    WidgetPreviewFixtures.longText
    WidgetPreviewFixtures.iceland
    WidgetPreviewFixtures.unavailable
    createEntry(currentWarning: testWarningLevel3,
                allWarnings: [testWarningLevel3])
}

#endif
