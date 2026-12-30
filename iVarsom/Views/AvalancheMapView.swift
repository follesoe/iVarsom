import CoreLocation
import MapKit
import SwiftUI

struct AvalancheMapView: View {
    let regions: [RegionSummary]
    let searchTerm: String
    /// The outlined region, and the part of it to show when it is split.
    var selectedRegion: RegionSummary? = nil
    var selectedPartID: Int? = nil
    /// The selected region's full forecasts, once they are there.
    var forecasts: [AvalancheWarningDetailed] = []
    /// The selected region's forecast is open at the leading side of the map.
    var isForecastBeside = false
    /// Counted from today.
    @Binding var day: Int
    @Binding var cameraPosition: MapCameraPosition
    let forecastTransition: Namespace.ID
    var locate: () async -> Location2D?
    /// Called without an area for a tap outside the regions.
    var onAreaSelected: (ForecastMapArea?) -> Void
    var openForecast: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let geoData = RegionGeoData.shared
    @State private var showAnnotations = false
    @State private var zoomedIn = false
    private let annotationThreshold: Double = 16
    private let zoomedInThreshold: Double = 12
    @State private var showsPartRegions = false
    private let partRegionThreshold: Double = 3

    static let forecastCardID = "forecastCard"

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

    /// Today and the days after it that any region has a forecast for. Norway and
    /// Iceland publish some days ahead, and Sweden one day at a time.
    private var days: [Int] {
        [0] + (1...2).filter { offset in
            regions.contains {
                ForecastSelection.warning(in: $0.AvalancheWarningList, daysFromNow: offset, at: .current) != nil
            }
        }
    }

    var body: some View {
        let days = days
        let shownDay = days.contains(day) ? day : 0
        let selected = selectedRegion.flatMap { region in
            geoData?.mapArea(for: region, partID: selectedPartID, at: .current, daysFromNow: shownDay)
        }
        map(day: shownDay, selected: selected)
            .safeAreaInset(edge: .bottom) {
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        if !isForecastBeside, let selected {
                            MapForecastCard(
                                area: selected, forecast: forecasts.forecast(for: selected),
                                open: openForecast, dismiss: { onAreaSelected(nil) }
                            )
                            .matchedTransitionSource(id: Self.forecastCardID, in: forecastTransition)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                        if days.count > 1, let region = regions.first {
                            // The day chosen earlier may not have forecasts any more.
                            MapDayPicker(
                                day: Binding(get: { shownDay }, set: { day = $0 }), days: days,
                                regionID: region.id, now: .current)
                        }
                    }
                }
                .frame(maxWidth: isForecastBeside ? 340 : 440)
                .frame(maxWidth: .infinity, alignment: isForecastBeside ? .trailing : .center)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .animation(.snappy, value: selected?.id)
                .animation(.snappy, value: isForecastBeside)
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
    }

    private func map(day: Int, selected: ForecastMapArea?) -> some View {
        MapReader { proxy in
            Map(position: $cameraPosition) {
                if let geoData {
                    ForEach(regions, id: \.Id) { region in
                        let areas = geoData.mapAreas(for: region, at: .current, daysFromNow: day)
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
                                    .foregroundStyle(area.mapColor.opacity(matches ? 0.4 : 0.1))
                                    .stroke(area.mapColor.opacity(strokeOpacity), lineWidth: 1.5)
                            }
                            if matches && showAnnotations {
                                let isSelected = area.id == selected?.id
                                // MapKit draws southern labels over northern ones. Raised,
                                // the chosen region's level stays clear of its neighbour's.
                                Annotation("", coordinate: area.labelCoordinate, anchor: isSelected ? .bottom : .center) {
                                    RegionAnnotationLabel(
                                        area: area, showsPartRegion: showsPartRegions, compact: !zoomedIn,
                                        isSelected: isSelected, select: { onAreaSelected(area) })
                                }
                            }
                        }
                    }
                }
                // Drawn last, so that no neighbour covers the outline.
                if let selected {
                    ForEach(Array(selected.polygons.enumerated()), id: \.offset) { _, polygon in
                        MapPolygon(coordinates: polygon)
                            .foregroundStyle(selected.mapColor.opacity(0.35))
                            .stroke(.primary, lineWidth: 3)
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
                guard let geoData, let coordinate = proxy.convert(screenPoint, from: .local) else { return }
                onAreaSelected(geoData.mapArea(at: coordinate, in: regions, date: .current, daysFromNow: day))
            }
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

    private func matchesSearch(_ region: RegionSummary) -> Bool {
        searchTerm.isEmpty || region.Name.localizedCaseInsensitiveContains(searchTerm)
    }
}

private struct RegionAnnotationLabel: View {
    let area: ForecastMapArea
    /// Two parts are close together, so there is room for their region's name
    /// only when zoomed in.
    var showsPartRegion = false
    var compact = false
    var isSelected = false
    var select: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            let size: CGFloat = compact ? 20 : 30
            DangerBadge(dangerLevel: area.dangerLevel, width: size, height: size)
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.28).strokeBorder(.white, lineWidth: compact ? 1 : 1.5)
                }
            if !compact { label }
        }
        // Follow the map's zoom rather than the text size, as map labels do.
        .dynamicTypeSize(.large)
        .fixedSize()
        // In a small region the label reaches past the border.
        .contentShape(.rect)
        .onTapGesture(perform: select)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(area.name), \(levels)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .speechLocale(for: area.region.id)
    }

    /// Every part's level for a split region that is drawn as a whole.
    private var levels: String {
        area.warning?.partsAccessibilityLabel
            ?? String(localized: "Danger level \(area.dangerLevel.description), \(area.dangerLevel.localizedName)")
    }

    private var label: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(area.part?.shortName ?? area.region.Name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                if let trend = area.trend {
                    Image(systemName: trend.symbolName)
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(trend.color)
                }
            }
            if showsPartRegion, area.part != nil {
                Text(area.region.Name)
                    .font(.caption2)
            }
            // For a split region that is drawn as a whole.
            if let parts = area.warning?.partsText {
                parts.font(.caption2)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 4))
    }
}
