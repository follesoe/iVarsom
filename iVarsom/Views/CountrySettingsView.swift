import SwiftUI

struct CountrySettingsView: View {
    @Bindable var preferences: CountryPreferences
    /// A region to use in examples of what to say to Siri.
    var siriExampleRegion: String? = nil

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
            #if os(iOS)
                if let siriExampleRegion {
                    Section {
                        NavigationLink {
                            ForecastSiriGuide(region: siriExampleRegion)
                        } label: {
                            Label("Siri & Shortcuts", systemImage: "waveform")
                        }
                    }
                }
            #endif
        }
        .navigationTitle("Settings")
    }
}
