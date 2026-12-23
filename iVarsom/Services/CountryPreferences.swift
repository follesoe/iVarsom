import Foundation
import Observation

/// Browsing preferences are local to the device and shared with its widget
/// extensions. Saved region IDs are always resolvable, even after hiding a country.
@Observable
@MainActor
final class CountryPreferences {
    static let shared = CountryPreferences()
    nonisolated static let key = "selectedForecastCountries"
    private let defaults: UserDefaults
    private(set) var selected: Set<Country>

    init(defaults: UserDefaults = FavoritesService.sharedDefaults) {
        self.defaults = defaults
        selected = Self.savedCountries(defaults: defaults)
    }

    nonisolated static func savedCountries(defaults: UserDefaults = FavoritesService.sharedDefaults) -> Set<Country> {
        guard let values = defaults.stringArray(forKey: key) else { return Set(Country.allCases) }
        let countries = Set(values.compactMap(Country.init(rawValue:)))
        // Recover from corrupt/obsolete preferences instead of leaving empty pickers.
        return countries.isEmpty ? Set(Country.allCases) : countries
    }

    func set(_ country: Country, enabled: Bool) {
        if enabled { selected.insert(country) }
        else if selected.count > 1 { selected.remove(country) }
        defaults.set(Country.allCases.filter(selected.contains).map(\.rawValue), forKey: Self.key)
    }
}
