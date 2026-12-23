import AppIntents
import SwiftUI

struct SkredvarselShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetAvalancheWarningIntent(),
            phrases: [
                "Get avalanche warning in \(.applicationName)",
                "Avalanche warning from \(.applicationName)",
                "Get avalanche warning for \(\.$region) in \(.applicationName)",
                "What is the avalanche danger in \(\.$region) with \(.applicationName)",
                "Check \(\.$region) in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Check warning"),
            systemImageName: "mountain.2"
        )
        // One parameter per phrase, and only regions or enums: Siri phrases can't
        // contain dates. Shortcuts offers the date intent's full date parameter.
        AppShortcut(
            intent: GetAvalancheWarningIntent(day: .tomorrow),
            phrases: ["What is the avalanche danger tomorrow in \(\.$region) with \(.applicationName)"],
            shortTitle: "Tomorrow's Forecast",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: GetFavoriteForecastsIntent(),
            phrases: [
                "Get avalanche warnings for my favorites in \(.applicationName)",
                "What is the avalanche danger in my favorites with \(.applicationName)",
            ],
            shortTitle: "Favorite Forecasts",
            systemImageName: "star"
        )
        AppShortcut(
            intent: GetAvalancheWarningForDateIntent(pastDay: .yesterday),
            phrases: ["What was the avalanche danger in \(\.$region) yesterday with \(.applicationName)"],
            shortTitle: "Yesterday's Forecast",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: GetAvalancheWarningForDateIntent(),
            phrases: [
                "What was the avalanche danger \(\.$pastDay) with \(.applicationName)",
                "Get an earlier avalanche warning for \(\.$region) in \(.applicationName)",
            ],
            shortTitle: "Earlier Forecast",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: OpenRegionIntent(region: RegionConfigOptionAppEntity(RegionOption.currentPositionOption)),
            phrases: ["Open my local forecast in \(.applicationName)"],
            shortTitle: "Open local forecast",
            systemImageName: "location.circle")
        AppShortcut(
            intent: GetAvalancheWarningIntent(region: RegionConfigOptionAppEntity(RegionOption.currentPositionOption)),
            phrases: ["Read my local forecast in \(.applicationName)"],
            shortTitle: "Read local forecast",
            systemImageName: "location.fill")
        AppShortcut(
            intent: GetFavoriteForecastsIntent(day: .tomorrow),
            phrases: ["Get tomorrow's forecast for my favorites in \(.applicationName)"],
            shortTitle: "Favorites tomorrow",
            systemImageName: "star.circle")
        AppShortcut(
            intent: OpenRegionIntent(),
            phrases: ["Open \(\.$target) in \(.applicationName)"],
            shortTitle: "Open avalanche forecast",
            systemImageName: "map")
    }
}

/// Refresh the dynamic phrase vocabulary after activation and when the
/// favorite order, enabled countries or location permission change.
struct ForecastShortcutUpdates: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale
    let model: RegionBrowserModel

    private struct Vocabulary: Equatable {
        let favorites: [Int]
        let countries: Set<Country>
        let authorized: Bool
        let locale: Locale
    }

    func body(content: Content) -> some View {
        let vocabulary = Vocabulary(
            favorites: model.favorites.ids, countries: model.countryPreferences.selected,
            authorized: model.location.isAuthorized, locale: locale)
        content.task(id: phase == .active ? vocabulary : nil) {
            guard phase == .active else { return }
            // A location callback and an iCloud sync often arrive together.
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            SkredvarselShortcuts.updateAppShortcutParameters()
        }
    }
}

// Keep the original intents usable on OS 26. Only the tool conformances
// require 27.3. Watch and widgets still use the same action identifiers.
#if os(iOS)
@available(iOS 27.3, *)
extension GetAvalancheWarningIntent: ToolIntent {}
@available(iOS 27.3, *)
extension GetFavoriteForecastsIntent: ToolIntent {}
@available(iOS 27.3, *)
extension GetAvalancheWarningForDateIntent: ToolIntent {}
@available(iOS 27.3, *)
extension OpenRegionIntent: ToolIntent {}
#endif
