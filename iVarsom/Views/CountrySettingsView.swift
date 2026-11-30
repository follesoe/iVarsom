import SwiftUI

struct CountrySettingsView: View {
    @Bindable var preferences: CountryPreferences

    var body: some View {
        Form {
            Section {
                ForEach(Country.allCases) { country in
                    Toggle(country.name, isOn: Binding(
                        get: { preferences.selected.contains(country) },
                        set: { preferences.set(country, enabled: $0) }))
                        .disabled(preferences.selected.count == 1 && preferences.selected.contains(country))
                }
            } header: {
                Text("Countries")
            } footer: {
                Text("Choose the countries shown in region lists, maps and widget choices. Keep at least one selected. Saved widgets, shortcuts and favorites are kept. Current location works across all supported countries.")
            }
        }
        .navigationTitle("Settings")
    }
}
