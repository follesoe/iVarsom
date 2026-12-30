import AppIntents
import SwiftUI

/// Resolve examples from the same table as the installed App Shortcuts.
struct ForecastSiriGuide: View {
    let region: String

    var body: some View {
        List {
            Section("Try saying") {
                example("Check ${region} in ${applicationName}", icon: "mountain.2")
                example("What is the avalanche danger tomorrow in ${region} with ${applicationName}", icon: "calendar")
                example("Read my local forecast in ${applicationName}", icon: "location")
                example("Get avalanche warnings for my favorites in ${applicationName}", icon: "star")
            }
            Section {
                Text("For a shorter voice command, save a forecast for your region in Shortcuts and give it a name you can say to Siri.")
                ShortcutsLink()
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Siri & Shortcuts")
    }

    private func example(_ key: String, icon: String) -> some View {
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Avalanche Forecast"
        let phrase = Bundle.main.localizedString(forKey: key, value: nil, table: "AppShortcuts")
            .replacingOccurrences(of: "${applicationName}", with: app)
            .replacingOccurrences(of: "${region}", with: region.replacingOccurrences(of: "\u{200B}", with: ""))
        return Label { Text(verbatim: phrase) } icon: { Image(systemName: icon).foregroundStyle(.tint) }
    }
}
