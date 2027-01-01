import CoreLocation
import StoreKit
import SwiftUI

struct RegionList: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL
    @Bindable var vm: RegionBrowserModel
    @Binding var browser: AdaptiveBrowserState
    @Binding var mapCamera: RegionMapCamera
    let forecastTransition: Namespace.ID
    var locate: () async -> Location2D? = { nil }
    @State private var widgetRefreshID: UUID?
    @State private var showsSettings = ScreenshotScene.current == .settings

    var reviewPromptService = ReviewPromptService()

    private let rowInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
    private let tileInsets = EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0)

    private var isSearching: Bool { !vm.searchTerm.isEmpty }

    var body: some View {
        NavigationSplitView {
            VStack {
                if vm.allRegions.isEmpty, vm.state.phase == .idle || vm.state.phase == .loading {
                    LoadingIndicator(
                        title: Text("Loading Regions").font(.caption).foregroundStyle(.secondary))
                } else {
                    List(selection: listSelection) {
                        // Searching looks through every region, so the tiles step aside.
                        if !isSearching {
                            tiles
                        }
                        ForEach(vm.visibleCountries) { country in countrySection(country) }
                        // Scrolling with the list keeps every row reachable in short
                        // windows, such as iPhone Duo's outer display in landscape.
                        sourceAttribution
                            .listRowBackground(Color.clear)
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(14)
                }
            }
            .navigationTitle("Avalanche danger")
            .searchable(text: $vm.searchTerm, prompt: Text("Search regions"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsSettings = true } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
        } detail: {
            if sizeClass == .regular {
                let showsMap = browser.detailShowsMap(hasSelection: vm.selectedRegion != nil)
                Group {
                    if showsMap {
                        BrowserMap(
                            vm: vm, browser: $browser, camera: $mapCamera,
                            forecastTransition: forecastTransition, locate: locate)
                            .transition(.opacity)
                    } else {
                        selectedRegionDetail
                            .toolbar {
                                ToolbarItem(placement: .navigation) {
                                    Button(action: showSelectionOnMap) {
                                        Label("Map", systemImage: "map")
                                    }
                                }
                            }
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showsMap)
            } else {
                selectedRegionDetail
            }
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack {
                CountrySettingsView(preferences: vm.countryPreferences, siriExampleRegion: vm.siriExampleRegion)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) { showsSettings = false }
                        }
                    }
            }
        }
        .refreshable {
            await vm.loadRegions()
            await vm.detail.load(from: WarningDateRange.defaultDaysBefore, to: WarningDateRange.defaultDaysAfter)
            guard !Task.isCancelled else { return }
            widgetRefreshID = UUID()
        }
        .task(id: widgetRefreshID) {
            guard let request = widgetRefreshID else { return }
            await WidgetForecastRefresher.refresh(forceRefresh: true)
            if widgetRefreshID == request { widgetRefreshID = nil }
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if newPhase == .active && oldPhase == .background {
                reviewPromptService.recordSession()
            }
        }
        .onChange(of: vm.detail.state.phase) { _, newState in
            if newState == .loaded {
                let service = reviewPromptService
                if vm.detail.state.value?.source == .network, let id = vm.selectedRegionID {
                    service.recordRegionView(regionId: id)
                }
                if service.shouldPrompt(
                    favoriteCount: vm.favorites.ids.count,
                    locationAuthorized: vm.location.isAuthorized
                ) {
                    service.recordPrompt()
                    requestReview()
                }
            }
        }
    }

    private var sourceAttribution: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(vm.attributionCountries) { country in Text(country.attribution) }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var tiles: some View {
        if vm.location.region == nil, !vm.location.isFindingLocation {
            useLocationSection
        }
        Section {
            if let localRegion = vm.location.region {
                tile(localRegion, kind: .currentLocation)
            } else if vm.location.isFindingLocation {
                FindingLocationTile()
                    .listRowInsets(tileInsets)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(vm.favoriteTiles) { region in
                tile(region, kind: .favorite)
                    .accessibilityActions { moveActions(for: region) }
            }
            .onMove { vm.moveFavoriteTiles(from: $0, to: $1) }
        } header: {
            let regions = (vm.location.region.map { [$0] } ?? []) + vm.favoriteTiles
            if let savedAt = vm.savedAt(regions) {
                SavedForecastLabel(downloadedAt: savedAt)
            }
        }
    }

    private func tile(_ region: RegionSummary, kind: RegionTile.Kind) -> some View {
        NavigationLink(value: region.id) {
            RegionTile(
                region: region, kind: kind, isFavorite: vm.isFavorite(region.id),
                isSelected: sizeClass == .regular && region.id == listSelection.wrappedValue)
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .contentShape([.contextMenuPreview, .dragPreview], .rect(cornerRadius: RegionTile.cornerRadius))
        .speechLocale(for: region.id)
        .listRowInsets(tileInsets)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .favoriteActions(isFavorite: vm.isFavorite(region.id), showsMenu: Self.dragNeedsNoTouch || kind != .favorite) {
            vm.toggleFavorite(region.id)
        }
    }

    /// Touching and holding a favorite lifts it to a new place. A menu would open
    /// first and keep the finger; on Mac it opens with a secondary click instead.
    private static var dragNeedsNoTouch: Bool {
        #if targetEnvironment(macCatalyst)
            true
        #else
            false
        #endif
    }

    /// Dragging changes the order too, but isn't practical with VoiceOver.
    @ViewBuilder
    private func moveActions(for region: RegionSummary) -> some View {
        let index = vm.favoriteTiles.firstIndex { $0.id == region.id } ?? 0
        if index > 0 {
            Button("Move Up") { vm.moveFavoriteTiles(from: [index], to: index - 1) }
        }
        if index < vm.favoriteTiles.count - 1 {
            Button("Move Down") { vm.moveFavoriteTiles(from: [index], to: index + 2) }
        }
    }

    private var useLocationSection: some View {
        Section {
            UseLocationRow(
                title: locationActionTitle,
                systemImage: vm.location.authorizationStatus == .denied ? "gear" : "location"
            ) {
                if vm.location.authorizationStatus == .denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } else {
                    Task { await vm.location.refresh(regions: vm.allRegions, requestPermission: true) }
                }
            }
            .disabled(vm.location.authorizationStatus == .restricted)
        } footer: {
            Text(locationExplanation)
        }
    }

    private var locationActionTitle: LocalizedStringKey {
        switch vm.location.authorizationStatus {
        case .denied: return "Open Settings"
        case .restricted: return "Location unavailable"
        default: return "Use current location"
        }
    }

    private var locationExplanation: LocalizedStringKey {
        switch vm.location.authorizationStatus {
        case .denied: return "Location access is off. You can enable it in Settings."
        case .restricted: return "Location access is restricted on this device."
        case .authorizedAlways, .authorizedWhenInUse: return "Could not determine your current location."
        // The system never said whether the app has access.
        case nil where vm.location.hasRefreshed: return "Could not determine your current location."
        default: return "Show forecasts for the nearest region."
        }
    }

    private var selectedRegionDetail: some View {
        let showOnMap: (() -> Void)? = sizeClass == .regular ? { showSelectionOnMap() } : nil
        return RegionDetailContainer(
            region: vm.selectedRegion, detail: vm.detail,
            firstPartID: vm.firstPartID, localPartID: vm.localPartID,
            isFavorite: vm.isSelectedRegionFavorite,
            showsActions: true, toggleFavorite: vm.toggleSelectedRegionFavorite,
            showOnMap: showOnMap)
    }

    private func showSelectionOnMap() {
        if let id = vm.selectedRegionID { mapCamera.show(regionID: id, isRequested: true) }
        browser.returnToMap()
    }

    /// Choosing a row shows its forecast in the detail column, replacing the map.
    /// A region chosen on the map stays there: the list has no page open for it.
    private var listSelection: Binding<Int?> {
        Binding(
            get: { browser.isSelectionOnMap ? nil : vm.selectedRegionID },
            set: { id in
                guard id != nil || !browser.isSelectionOnMap else { return }
                vm.selectedRegionID = id
                guard id != nil else { return }
                // The list shows today's levels, whatever day was chosen on the map.
                if browser.isSelectionOnMap { vm.detail.selectDay(daysFromNow: 0) }
                browser.selectFromList()
            })
    }

    /// The country, and the days for the levels below. Says when they are saved
    /// ones; in the header, so that rows stay in place when new forecasts arrive.
    private func countryHeader(_ country: Country, regions: [RegionSummary], days: [Date]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(country.name)
                .lineLimit(1)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            if let savedAt = vm.savedAt(regions) {
                SavedForecastLabel(downloadedAt: savedAt, isCompact: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer(minLength: 0)
            }
            if !dynamicTypeSize.isAccessibilitySize {
                RegionDayColumns(days: days) { day in
                    Text(ForecastSelection.dateText(
                        day, regionID: regions.first?.id ?? 0, style: .dateTime.weekday(.abbreviated)))
                        .font(.caption)
                        .fixedSize()
                }
                // The rows name the day with each level.
                .accessibilityHidden(true)
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private func countrySection(_ country: Country) -> some View {
        let regions = vm.filteredRegions(in: country).filter { isSearching || !vm.isFavorite($0.id) }
        let days = regions.forecastDays
        return Section(header: countryHeader(country, regions: regions, days: days)) {
            switch vm.phase(of: country) {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading Regions")
                        .foregroundStyle(.secondary)
                }
            case .failed:
                Text("Service unavailable")
                    .foregroundStyle(.secondary)
            case .loaded:
                EmptyView()
            }
            ForEach(regions) { region in
                NavigationLink(value: region.id) {
                    RegionRow(region: region, days: days)
                }
                .navigationLinkIndicatorVisibility(.hidden)
                .speechLocale(for: region.Id)
                .listRowInsets(rowInsets)
                .favoriteActions(isFavorite: vm.isFavorite(region.id)) { vm.toggleFavorite(region.id) }
            }
        }
    }
}

private extension View {
    /// Swiping, or touching and holding, adds a region to the favorites or removes it.
    func favoriteActions(isFavorite: Bool, showsMenu: Bool = true, toggle: @escaping () -> Void) -> some View {
        let button = Button(action: toggle) {
            Label(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "star.slash" : "star")
        }
        return swipeActions(edge: isFavorite ? .trailing : .leading) { button.tint(.accentColor) }
            // An empty menu doesn't open.
            .contextMenu { if showsMenu { button } }
    }
}

#if DEBUG
    #Preview("Region List Empty") {
        @Previewable @State var camera = RegionMapCamera()
        @Previewable @Namespace var transition
        @Previewable @State var browser = AdaptiveBrowserState()
        let vm = PreviewModels.browser(regions: [])
        RegionList(
            vm: vm, browser: $browser, mapCamera: $camera, forecastTransition: transition,
            reviewPromptService: PreviewModels.reviewPrompt())
            .task { await vm.refreshOnActivation() }
    }

    #Preview("Region List Dark") {
        @Previewable @State var camera = RegionMapCamera()
        @Previewable @Namespace var transition
        @Previewable @State var browser = AdaptiveBrowserState()
        let vm = PreviewModels.browser()
        RegionList(
            vm: vm, browser: $browser, mapCamera: $camera, forecastTransition: transition,
            reviewPromptService: PreviewModels.reviewPrompt())
            .task { await vm.refreshOnActivation() }
            .preferredColorScheme(.dark)
    }

    #Preview("Region List Norwegian") {
        @Previewable @State var camera = RegionMapCamera()
        @Previewable @Namespace var transition
        @Previewable @State var browser = AdaptiveBrowserState()
        let vm = PreviewModels.browser()
        RegionList(
            vm: vm, browser: $browser, mapCamera: $camera, forecastTransition: transition,
            reviewPromptService: PreviewModels.reviewPrompt())
            .task { await vm.refreshOnActivation() }
            .environment(\.locale, Locale(identifier: "nb"))
    }
#endif
