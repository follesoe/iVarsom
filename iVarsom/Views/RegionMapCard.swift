import MapKit
import SwiftUI

/// Where the region is, in the chosen day's danger colors. For wide windows, where
/// it stands beside the forecast's longer texts.
struct RegionMapCard: View {
    let region: RegionSummary
    let warning: AvalancheWarningSimple
    let showOnMap: () -> Void
    private let geoData = RegionGeoData.shared

    /// The region with some of its surroundings.
    private var bounds: MKCoordinateRegion? {
        geoData?.mapRegion(for: [region.id]).map { bounds in
            MKCoordinateRegion(
                center: bounds.center,
                span: MKCoordinateSpan(
                    latitudeDelta: bounds.span.latitudeDelta * 1.3, longitudeDelta: bounds.span.longitudeDelta * 1.3))
        }
    }

    var body: some View {
        if let geoData, let bounds {
            Button(action: showOnMap) {
                Map(initialPosition: .region(bounds), interactionModes: []) {
                    ForEach(geoData.mapAreas(for: region, warning: warning)) { area in
                        ForEach(Array(area.polygons.enumerated()), id: \.offset) { _, polygon in
                            MapPolygon(coordinates: polygon)
                                .foregroundStyle(area.mapColor.opacity(0.5))
                                .stroke(area.mapColor, lineWidth: 2)
                        }
                    }
                    UserAnnotation()
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                .allowsHitTesting(false)
                .frame(minHeight: 260, idealHeight: 260, maxHeight: 460)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .padding(9)
                        .glassEffect(.regular, in: .circle)
                        .padding(10)
                }
                .clipShape(.rect(cornerRadius: ForecastCardStyle.cornerRadius))
                .contentShape(.rect(cornerRadius: ForecastCardStyle.cornerRadius))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Show on Map")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, showOnMap)
        }
    }
}

#Preview("Region Map") {
    RegionMapCard(
        region: testARegions[4], warning: testARegions[4].AvalancheWarningList[0], showOnMap: {})
        .padding()
}
