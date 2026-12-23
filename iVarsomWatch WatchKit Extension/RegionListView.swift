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
                if vm.state.phase == .loading {
                    VStack {
                        ProgressView()
                        Text("Loading Regions")
                            .font(.caption2)
                    }
                } else {
                    List(selection: $vm.selectedRegionID) {
                        // A Current Location favorite can belong to a hidden
                        // country. Keep it visible, just like the phone's local row.
                        ForEach(Country.allCases) { country in
                            let regions = vm.favoriteRegions.filter { Country.from(regionId: $0.id) == country }
                            if !regions.isEmpty {
                                Section(country.name) {
                                    favoriteRows(for: regions)
                                }
                            }
                        }

                        Button {
                            showAddRegion = true
                        } label: {
                            Label("Add Region", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                        NavigationLink {
                            AvalancheWatchMapView(
                                regions: vm.visibleRegions,
                                selectRegion: { vm.selectedRegionID = $0.id },
                                locate: {
                                    await vm.location.refresh(regions: vm.allRegions, requestPermission: true)
                                    return vm.location.coordinate
                                })
                        } label: {
                            HStack {
                                Spacer()
                                Label("Map", systemImage: "map")
                                Spacer()
                            }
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
                    selectedRegion: selectedRegion,
                    selectedWarning: vm.detail.selectedWarning,
                    warnings: vm.detail.warnings)
            } else {
                Text("No selected region")
            }
        }
        .sheet(
            isPresented: $showAddRegion,
            content: {
                SelectRegionListView(preferences: vm.countryPreferences) { id in
                    if id == RegionOption.currentPositionOption.id {
                        await vm.location.refresh(regions: vm.allRegions, requestPermission: true)
                    }
                    vm.favorites.addFavorite(id)
                }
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

    private func favoriteRows(for regions: [RegionSummary]) -> some View {
        ForEach(regions) { region in
            let isLocalRegion = region.Id == vm.location.region?.Id
            NavigationLink(value: region.id) {
                if let warning = region.AvalancheWarningList.first {
                    RegionWatchRow(warning: warning, isLocalRegion: isLocalRegion)
                } else {
                    Text(region.Name)
                }
            }
            .speechLocale(for: region.Id)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .cornerRadius(20)
        }
        .onDelete { offsets in
            for index in offsets where regions.indices.contains(index) {
                vm.removeFavorite(id: regions[index].id)
            }
        }
    }

}

#if DEBUG
    #Preview("Region List") {
        RegionListView(vm: PreviewModels.browser())
    }
#endif
