import MapKit
import SwiftUI

/// The map with the browser's selection, shown in the Map tab and in the detail
/// column of wide windows.
struct BrowserMap: View {
    let vm: RegionBrowserModel
    @Binding var browser: AdaptiveBrowserState
    @Binding var cameraPosition: MapCameraPosition
    /// Where the forecast's sheet grows from.
    let forecastTransition: Namespace.ID
    var locate: () async -> Location2D?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var isRegular: Bool { sizeClass == .regular }

    var body: some View {
        AvalancheMapView(
            regions: vm.visibleRegions, searchTerm: vm.searchTerm,
            selectedRegion: vm.selectedRegion, selectedPartID: vm.firstPartID,
            forecasts: vm.detail.isOverview ? [] : vm.detail.warnings,
            isForecastBeside: isRegular && browser.isMapDetailPresented,
            day: $browser.mapDay, cameraPosition: $cameraPosition,
            forecastTransition: forecastTransition,
            locate: locate, onAreaSelected: select, openForecast: openForecast
        )
        .toolbarBackground(.hidden, for: .navigationBar)
        .onChange(of: browser.mapDay) { _, day in
            if browser.isMapDetailPresented { vm.detail.selectDay(daysFromNow: day) }
        }
    }

    private func select(_ area: ForecastMapArea?) {
        guard let area else {
            // Beside the map, the forecast has its own Close button.
            if !browser.isMapDetailPresented { vm.selectedRegionID = nil }
            return
        }
        vm.select(area)
        browser.chooseOnMap(isRegular: isRegular)
        if browser.isMapDetailPresented { vm.detail.selectDay(daysFromNow: browser.mapDay) }
    }

    private func openForecast() {
        guard vm.selectedRegion != nil else { return }
        vm.detail.selectDay(daysFromNow: browser.mapDay)
        browser.openMapDetail(isRegular: isRegular)
    }
}
