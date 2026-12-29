import CoreLocation
import MapKit
import SwiftUI

struct AvalancheWatchMapView: View {
    let regions: [RegionSummary]
    var selectArea: (ForecastMapArea) -> Void
    var locate: () async -> Location2D?
    @State private var geoData: RegionGeoData?
    @State private var mapCamera = RegionMapCamera()
    @State private var showAnnotations = false
    @State private var zoomedIn = false
    private let annotationThreshold: Double = 8
    private let zoomedInThreshold: Double = 5

    var body: some View {
        MapReader { proxy in
            Map(position: $mapCamera.position) {
                if let geoData = geoData {
                    ForEach(regions, id: \.Id) { region in
                        let areas = geoData.mapAreas(for: region, at: .current)
                        // The parts of a split region don't always cover all of it.
                        if areas.count > 1, let border = geoData.polygon(for: region.Id) {
                            ForEach(Array(border.enumerated()), id: \.offset) { _, polygon in
                                MapPolygon(coordinates: polygon)
                                    .foregroundStyle(.clear)
                                    .stroke(.secondary, lineWidth: 1)
                            }
                        }
                        ForEach(areas) { area in
                            ForEach(Array(area.polygons.enumerated()), id: \.offset) { _, polygon in
                                MapPolygon(coordinates: polygon)
                                    .foregroundStyle(area.dangerLevel.color.opacity(0.4))
                                    .stroke(area.dangerLevel.color, lineWidth: 1.5)
                            }
                            if showAnnotations {
                                Annotation("", coordinate: area.labelCoordinate) {
                                    annotation(for: area)
                                }
                            }
                        }
                    }
                }
                UserAnnotation()
            }
            .onMapCameraChange { context in
                let delta = context.region.span.latitudeDelta
                withAnimation(.easeInOut(duration: 0.25)) {
                    showAnnotations = delta < annotationThreshold
                    zoomedIn = delta < zoomedInThreshold
                }
            }
            .mapStyle(
                .standard(
                    elevation: .flat,
                    emphasis: .muted,
                    pointsOfInterest: .excludingAll,
                    showsTraffic: false
                )
            )
            .mapControls {
                MapCompass()
            }
            .onTapGesture { screenPoint in
                guard let geoData = geoData,
                    let coordinate = proxy.convert(screenPoint, from: .local)
                else {
                    return
                }
                if let area = geoData.mapArea(at: coordinate, in: regions, date: .current) {
                    selectArea(area)
                }
            }
        }
        .task {
            geoData = RegionGeoData.load()
            mapCamera.updateCountries(Set(regions.map { Country.from(regionId: $0.id) }))
            if let location = await locate() {
                withAnimation {
                    _ = mapCamera.centerOnLocation(location, span: 1.5)
                }
            }
        }
    }

    private func annotation(for area: ForecastMapArea) -> some View {
        VStack(spacing: 1) {
            DangerIcon(dangerLevel: area.dangerLevel)
                .frame(width: 24, height: 24)
            if zoomedIn {
                // Two parts are close together, so the label names only the part.
                Text(area.part?.shortName ?? area.region.Name)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(.ultraThinMaterial)
                    )
                    .accessibilityLabel(area.name)
            }
        }
        .fixedSize()
    }
}
