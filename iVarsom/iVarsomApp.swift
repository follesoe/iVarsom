import MapKit
import SwiftUI

@main
struct iVarsomApp: App {
    @State private var favorites: FavoritesService?

    init() {
        // Unit tests exercise injected services; their host must not start live
        // networking, location prompts or the user's iCloud/preferences store.
        let isUnitTestHost = ProcessInfo.processInfo.environment["SKREDVARSEL_UNIT_TESTS"] == "1"
        _favorites = State(initialValue: isUnitTestHost ? nil : FavoritesService())
    }

    var body: some Scene {
        WindowGroup {
            if let favorites {
                ContentView(favorites: favorites)
            } else {
                Color.clear
            }
        }
    }
}

private struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var vm: RegionBrowserModel

    init(favorites: FavoritesService) {
        _vm = State(initialValue: RegionBrowserModel(favorites: favorites))
    }
    @State private var browser = AdaptiveBrowserState()
    /// Shared by the compact Map tab and the regular-width detail map, so the
    /// map stays put when iPhone Duo folds or unfolds.
    @State private var mapCamera = RegionMapCamera()
    @Namespace private var forecastTransition

    private var isRegular: Bool { sizeClass == .regular }

    var body: some View {
        // Folding or unfolding iPhone Duo switches between these layouts. State
        // that must survive the switch (selection, browser state, map camera and
        // the map's forecast sheet) lives here rather than in either layout.
        Group {
            if isRegular {
                regionList
            } else {
                TabView(selection: $browser.tab) {
                    Tab("Regions", systemImage: "list.bullet", value: BrowserTab.regions) {
                        regionList
                    }
                    Tab("Map", systemImage: "map", value: BrowserTab.map) {
                        compactMapTab
                    }
                }
            }
        }
        .modifier(ForecastShortcutUpdates(model: vm))
        // Presented from the root so a forecast chosen on the map stays over the
        // map when iPhone Duo folds or unfolds.
        .sheet(isPresented: mapDetailPresentation) { mapDetailSheet }
        .onChange(of: vm.countryPreferences.selected, initial: true) { _, countries in
            mapCamera.updateCountries(countries)
        }
        .onChange(of: isRegular) { _, isRegular in
            if isRegular {
                browser.expand()
            } else {
                browser.collapse(hasSelection: vm.selectedRegionID != nil)
            }
        }
        .onChange(of: browser.tab) { _, tab in
            // From a region's page to where it is.
            if tab == .map, !browser.isSelectionOnMap, let id = vm.selectedRegionID { mapCamera.show(regionID: id) }
        }
        .onChange(of: vm.selectedRegionID) { _, id in mapCamera.selectionChanged(to: id) }
        .task(id: scenePhase == .active ? vm.selectedRegionID : nil) {
            guard scenePhase == .active else { return }
            await vm.detail.load()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await WidgetForecastRefresher.refresh()
        }
        .task { await vm.prepareForActivation() }
        .task { await open(ScreenshotScene.current) }
        // Runs on activation only, not when a fold rebuilds the layout.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await vm.refreshOnActivation()
            centerMapOnceOnLocation()
            // An app left open past midnight must not show yesterday's levels as today's.
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in }) {
                await vm.refreshForNewDay()
            }
        }
        .task(id: scenePhase == .active ? ForecastNavigation.shared.request?.id : nil) {
            guard scenePhase == .active, let request = ForecastNavigation.shared.claimRequest() else { return }
            defer {
                if Task.isCancelled { ForecastNavigation.shared.release(request) }
                else { ForecastNavigation.shared.finish(request) }
            }
            await openRegion(request.regionID)
        }
        .onOpenURL { url in
            let regionId = UrlUtils.extractParam(url: url, name: "id")
            if let regionId = regionId {
                Task {
                    await openRegion(regionId)
                }
            }
        }
    }

    private var regionList: some View {
        RegionList(
            vm: vm, browser: $browser, mapCamera: $mapCamera, forecastTransition: forecastTransition, locate: locate)
    }

    private var mapDetailPresentation: Binding<Bool> {
        Binding(
            get: { browser.isMapDetailPresented },
            set: { isPresented in
                if !isPresented { dismissMapDetail() }
            })
    }

    /// Only a person's dismissal gets here. In compact width the region stays on
    /// its card, and beside the map the forecast was all there was to close.
    private func dismissMapDetail() {
        browser.dismissMapDetail()
        if isRegular { vm.selectedRegionID = nil }
    }

    private func open(_ scene: ScreenshotScene?) async {
        switch scene {
        case .forecast(let regionID):
            await openRegion(regionID)
        case .map(let regionID?):
            await vm.selectRegion(id: regionID)
            mapCamera.show(regionID: regionID)
            browser.chooseOnMap(isRegular: isRegular)
        case .overview(let regionID):
            // Already placed: around every region, and not on the person's location.
            mapCamera.isPlaced = true
            await vm.selectRegion(id: regionID)
            browser.chooseOnMap(isRegular: isRegular)
        case .map(nil):
            browser.tab = .map
        case .list, .settings, nil:
            break
        }
    }

    private func openRegion(_ id: Int) async {
        browser.openForecast()
        await vm.selectRegion(id: id)
    }

    /// Show My Location on either map. Centering on request uses up the
    /// automatic centering, so a later activation keeps the map where the
    /// person has since moved it.
    private func locate() async -> Location2D? {
        if vm.location.coordinate == nil {
            await vm.location.refresh(regions: vm.allRegions, requestPermission: true)
        }
        if vm.location.coordinate != nil { mapCamera.isPlaced = true }
        return vm.location.coordinate
    }

    private func centerMapOnceOnLocation() {
        guard !mapCamera.isPlaced, let location = vm.location.coordinate else { return }
        mapCamera.updateCountries(vm.countryPreferences.selected)
        withAnimation {
            mapCamera.isPlaced = mapCamera.centerOnLocation(location)
        }
    }

    private var mapDetailSheet: some View {
        NavigationStack {
            RegionDetailContainer(
                region: vm.selectedRegion, detail: vm.detail,
                firstPartID: vm.firstPartID, localPartID: vm.localPartID,
                isFavorite: vm.isSelectedRegionFavorite,
                showsActions: true, toggleFavorite: vm.toggleSelectedRegionFavorite
            )
            .toolbar {
                // Close is navigation, so it leads the bar (and tops a vertical
                // bar on iPhone Duo's outer display).
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismissMapDetail() }
                }
            }
        }
        // A card pulled up fills the screen. Beside the map it starts at half height.
        .presentationDetents(isRegular ? [.medium, .large] : [.large])
        .presentationPlacementBesideMap()
        // The map stays in use beside the forecast: other regions and other days.
        .presentationBackgroundInteraction(isRegular ? .enabled : .automatic)
        // At half height the system's glass would let danger colors through.
        .presentationBackground(.background)
        .navigationTransition(.zoom(sourceID: AvalancheMapView.forecastCardID, in: forecastTransition))
    }

    private var compactMapTab: some View {
        NavigationStack {
            BrowserMap(
                vm: vm, browser: $browser, cameraPosition: $mapCamera.position,
                forecastTransition: forecastTransition, locate: locate)
        }
        .task {
            await vm.location.refresh(regions: vm.allRegions)
            centerMapOnceOnLocation()
        }
    }
}
