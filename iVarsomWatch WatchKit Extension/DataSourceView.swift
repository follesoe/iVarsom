import SwiftUI

struct DataSourceView: View {
    var countries: [Country] = Country.allCases

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(countries) { country in Text(country.attribution) }
        }
        .font(.footnote)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}
