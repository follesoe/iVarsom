import SwiftUI

struct SelectRegionListView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var preferences: CountryPreferences = .shared
    var addFavorite: (Int) async -> Void

    var body: some View {
        List {
            options([RegionOption.currentPositionOption])
            ForEach(Country.allCases.filter(preferences.selected.contains)) { country in
                Section(country.name) {
                    options(RegionOption.regions.filter { Country.from(regionId: $0.id) == country })
                }
            }
        }
    }

    private func options(_ values: [RegionOption]) -> some View {
        ForEach(values) { option in
            Button(option.name) {
                Task {
                    await addFavorite(option.id)
                    dismiss()
                }
            }
        }
    }
}

#Preview("Select Region List") {
    SelectRegionListView { _ in }
}
