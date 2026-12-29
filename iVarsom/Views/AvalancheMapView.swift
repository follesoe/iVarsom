import CoreLocation
import MapKit
import SwiftUI

struct AvalancheMapView: View {
    let regions: [RegionSummary]
    let searchTerm: String
    var locate: () async -> Location2D?
    var onAreaSelected: ((ForecastMapArea) -> Void)?
    @State private var geoData: RegionGeoData?
    @Binding var cameraPosition: MapCameraPosition
    @State private var showAnnotations = false
    @State private var zoomedIn = false
    private let annotationThreshold: Double = 16
    private let zoomedInThreshold: Double = 12
    @State private var showsPartRegions = false
    private let partRegionThreshold: Double = 3

    static var overviewPosition: MapCameraPosition {
        // Fit the visible polygons on first presentation, including a country
        // selected before the map is opened. Pans still persist across layouts.
        .automatic
    }

    static func userPosition(_ location: Location2D) -> MapCameraPosition {
        .region(
            MKCoordinateRegion(
                center: location,
                span: MKCoordinateSpan(latitudeDelta: 4, longitudeDelta: 4)
            ))
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $cameraPosition) {
                if let geoData = geoData {
                    ForEach(regions, id: \.Id) { region in
                        let areas = geoData.mapAreas(for: region, at: .current)
                        let matches = matchesSearch(region)
                        let strokeOpacity = matches ? 1.0 : 0.2
                        // The parts of a split region don't always cover all of it.
                        if areas.count > 1, let border = geoData.polygon(for: region.Id) {
                            ForEach(Array(border.enumerated()), id: \.offset) { _, polygon in
                                MapPolygon(coordinates: polygon)
                                    .foregroundStyle(.clear)
                                    .stroke(.secondary.opacity(strokeOpacity), lineWidth: 1)
                            }
                        }
                        ForEach(areas) { area in
                            ForEach(Array(area.polygons.enumerated()), id: \.offset) { _, polygon in
                                MapPolygon(coordinates: polygon)
                                    .foregroundStyle(area.dangerLevel.color.opacity(matches ? 0.4 : 0.1))
                                    .stroke(area.dangerLevel.color.opacity(strokeOpacity), lineWidth: 1.5)
                            }
                            if matches && showAnnotations {
                                Annotation("", coordinate: area.labelCoordinate) {
                                    RegionAnnotationLabel(
                                        area: area, showsPartRegion: showsPartRegions, compact: !zoomedIn)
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
                    showsPartRegions = delta < partRegionThreshold
                }
                // A position set by panning doesn't record where the map is.
                // Store the camera so another map, such as the one shown after
                // iPhone Duo folds or unfolds, opens at the same place.
                if cameraPosition.positionedByUser {
                    cameraPosition = .camera(context.camera)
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
                MapScaleView()
                MapCompass()
                MapPitchToggle()
            }
            .onTapGesture { screenPoint in
                guard let geoData = geoData,
                    let coordinate = proxy.convert(screenPoint, from: .local)
                else {
                    return
                }
                if let area = geoData.mapArea(at: coordinate, in: regions, date: .current) {
                    onAreaSelected?(area)
                }
            }
        }
        .toolbar {
            if #available(iOS 27, *) {
                ToolbarItem(placement: .primaryAction) { locateButton }
                    .visibilityPriority(.high)
                ToolbarItem(placement: .primaryAction) { overviewButton }
                    .visibilityPriority(.low)
            } else {
                ToolbarItem(placement: .primaryAction) { locateButton }
                ToolbarItem(placement: .primaryAction) { overviewButton }
            }
        }
        .task {
            geoData = RegionGeoData.load()
        }
    }

    // Titles matter for iPhone Duo's overflow menu; vertical bars use the icons.
    private var locateButton: some View {
        Button {
            Task {
                if let location = await locate() {
                    withAnimation { cameraPosition = Self.userPosition(location) }
                }
            }
        } label: {
            Label("Show My Location", systemImage: "location")
        }
    }

    private var overviewButton: some View {
        Button {
            withAnimation {
                cameraPosition = geoData?.mapRegion(for: Set(regions.map(\.id))).map { .region($0) }
                    ?? Self.overviewPosition
            }
        } label: {
            Label("Show All Regions", systemImage: "globe.europe.africa")
        }
    }

    func zoomToRegion(_ region: RegionSummary) {
        if let geoData = geoData,
            let feature = geoData.features.first(where: { $0.id == region.Id })
        {
            let centroid = RegionGeoData.centroid(of: feature.polygons)
            withAnimation {
                cameraPosition = .region(
                    MKCoordinateRegion(
                        center: centroid,
                        span: MKCoordinateSpan(latitudeDelta: 3, longitudeDelta: 3)
                    )
                )
            }
        }
    }

    private func matchesSearch(_ region: RegionSummary) -> Bool {
        searchTerm.isEmpty || region.Name.localizedCaseInsensitiveContains(searchTerm)
    }
}

private struct RegionAnnotationLabel: View {
    let area: ForecastMapArea
    /// Two parts are close together, so there is room for their region's name
    /// only when zoomed in.
    var showsPartRegion = false
    var compact: Bool = false

    private var iconSize: CGFloat { compact ? 16 : 30 }
    private var font: Font { compact ? .system(size: 8, weight: .semibold) : .caption.weight(.semibold) }
    private var trendFont: Font { compact ? .system(size: 8, weight: .heavy) : .system(size: 12, weight: .heavy) }

    var body: some View {
        VStack(spacing: compact ? 1 : 2) {
            DangerIcon(dangerLevel: area.dangerLevel)
                .frame(width: iconSize, height: iconSize)
            VStack(spacing: 0) {
                HStack(spacing: 2) {
                    Text(area.part?.shortName ?? area.region.Name)
                        .font(font)
                        .accessibilityLabel(area.name)
                        .speechLocale(for: area.region.Id)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let trend = area.trend {
                        Image(systemName: trend.symbolName)
                            .font(trendFont)
                            .foregroundStyle(trend.color)
                    }
                }
                if showsPartRegion, area.part != nil {
                    Text(area.region.Name)
                        .font(.caption2)
                        .accessibilityHidden(true)
                }
                // For a split region that is drawn as a whole.
                if !compact, let parts = area.warning?.partsText {
                    parts
                        .font(.caption2)
                        .accessibilityLabel(area.warning?.partsAccessibilityLabel ?? "")
                        .speechLocale(for: area.region.Id)
                }
            }
            .padding(.horizontal, compact ? 2 : 4)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .stroke(.white.opacity(0.7), lineWidth: 0.5)
            )
        }
        .fixedSize()
    }
}
