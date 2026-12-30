import SwiftUI

struct RegionListView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var vm: RegionBrowserModel
    @State private var showAddRegion = false
    @State private var widgetRefreshID: UUID?

    // Load warnings from yesterday
    let fromDays = -1

    // ... and two days ahead
    let toDays = 2

    var body: some View {
        NavigationSplitView {
            VStack {
                if vm.allRegions.isEmpty, vm.state.phase == .idle || vm.state.phase == .loading {
                    LoadingIndicator(title: Text("Loading Regions").font(.caption2))
                } else {
                    List(selection: $vm.selectedRegionID) {
                        // Where the person is first, and then the favorites in their order.
                        localRow
                        ForEach(vm.favoriteTiles) { row(for: $0) }
                            .onDelete { offsets in
                                let ids = offsets.map { vm.favoriteTiles[$0].id }
                                ids.forEach(vm.removeFavorite)
                            }
                        if let savedAt = vm.savedAt(vm.location.region.map { [$0] + vm.favoriteTiles } ?? vm.favoriteTiles) {
                            SavedForecastLabel(downloadedAt: savedAt)
                                .listRowBackground(Color.clear)
                        }
                        Button {
                            showAddRegion = true
                        } label: {
                            Label("Add Region", systemImage: "plus")
                        }
                        NavigationLink {
                            AvalancheWatchMapView(
                                regions: vm.visibleRegions,
                                selectArea: { vm.select($0) },
                                locate: {
                                    await vm.location.refresh(regions: vm.allRegions, requestPermission: true)
                                    return vm.location.coordinate
                                })
                        } label: {
                            Label("Map", systemImage: "map")
                        }
                        NavigationLink {
                            CountrySettingsView(preferences: vm.countryPreferences)
                        } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                        DataSourceView(countries: vm.attributionCountries)
                    }
                    .listStyle(.carousel)
                }
            }
        } detail: {
            if let selectedRegion = vm.selectedRegion {
                RegionDetailView(
                    loadingState: vm.detail.state.phase,
                    savedAt: vm.detail.savedAt,
                    selectedRegion: selectedRegion,
                    selectedWarning: vm.detail.selectedWarning,
                    warnings: vm.detail.warnings,
                    firstPartID: vm.firstPartID, localPartID: vm.localPartID,
                    isOverview: vm.detail.isOverview,
                    retry: { Task { await vm.detail.load(from: fromDays, to: toDays) } })
            } else {
                Text("No selected region")
            }
        }
        .sheet(
            isPresented: $showAddRegion,
            content: {
                SelectRegionListView(preferences: vm.countryPreferences) { vm.favorites.addFavorite($0) }
            }
        )
        .task(id: scenePhase == .active ? vm.selectedRegionID : nil) {
            guard scenePhase == .active else { return }
            await vm.detail.load(from: fromDays, to: toDays)
        }
        .refreshable {
            await vm.loadRegions()
            await vm.detail.load(from: fromDays, to: toDays)
            guard !Task.isCancelled else { return }
            widgetRefreshID = UUID()
        }
        .task(id: widgetRefreshID) {
            guard let request = widgetRefreshID else { return }
            await WidgetForecastRefresher.refresh(forceRefresh: true)
            if widgetRefreshID == request { widgetRefreshID = nil }
        }
        .task { await vm.prepareForActivation() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await vm.refreshOnActivation()
            await WidgetForecastRefresher.refresh()
        }
        .task(id: scenePhase == .active ? ForecastNavigation.shared.request?.id : nil) {
            guard scenePhase == .active, let request = ForecastNavigation.shared.claimRequest() else { return }
            defer {
                if Task.isCancelled { ForecastNavigation.shared.release(request) }
                else { ForecastNavigation.shared.finish(request) }
            }
            await vm.selectRegion(id: request.regionID)
        }
        .onOpenURL { url in
            let regionId = UrlUtils.extractParam(url: url, name: "id")
            if let regionId = regionId {
                Task {
                    await vm.selectRegion(id: regionId)
                }
            }
        }
    }

    /// The local forecast, or the way to it. Holds its place while the position is found.
    @ViewBuilder
    private var localRow: some View {
        if let region = vm.location.region {
            row(for: region)
                .swipeActions {
                    if vm.isLocalRegionFavorite {
                        Button { vm.removeFavorite(id: region.id) } label: {
                            Label("Remove from Favorites", systemImage: "star.slash")
                        }
                        .tint(.red)
                    }
                }
        } else if vm.location.isFindingLocation {
            HStack(spacing: 8) {
                ProgressView()
                    .fixedSize()
                    .accessibilityHidden(true)
                Text("Finding location…")
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 72)
        } else if ![.denied, .restricted].contains(vm.location.authorizationStatus) {
            Button {
                Task { await vm.location.refresh(regions: vm.allRegions, requestPermission: true) }
            } label: {
                Label("Use current location", systemImage: "location")
            }
        }
    }

    private func row(for region: RegionSummary) -> some View {
        NavigationLink(value: region.id) {
            if let warning = region.AvalancheWarningList.first {
                RegionWatchRow(warning: warning, isLocalRegion: region.id == vm.location.region?.id)
            } else {
                Text(region.Name)
            }
        }
        .speechLocale(for: region.id)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .cornerRadius(20)
    }
}

#if DEBUG
    #Preview("Region List") {
        RegionListView(vm: PreviewModels.browser())
    }
#endif
