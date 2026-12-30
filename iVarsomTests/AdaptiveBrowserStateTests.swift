import Testing

@testable import Skredvarsel

/// Folding and unfolding iPhone Duo switches between compact and regular width.
struct AdaptiveBrowserStateTests {
    private func makeState(tab: BrowserTab = .regions, keepsSheet: Bool = true) -> AdaptiveBrowserState {
        AdaptiveBrowserState(tab: tab, keepsMapDetailInRegularWidth: keepsSheet)
    }

    @Test func unfoldingFromMapShowsMapWithTheRegionOpenedEarlier() {
        var state = makeState(tab: .map)
        #expect(!state.isSelectionOnMap)
        state.expand()
        #expect(state.detailShowsMap(hasSelection: true))
        #expect(!state.isMapDetailPresented)
        // Folding again returns to the map, with or without a selection.
        state.collapse(hasSelection: true)
        #expect(state.tab == .map)
        state.collapse(hasSelection: false)
        #expect(state.tab == .map)
    }

    @Test func choosingOnCompactMapShowsACardThatOpensTheForecast() {
        var state = makeState(tab: .map)
        state.chooseOnMap(isRegular: false)
        #expect(state.isSelectionOnMap)
        #expect(!state.isMapDetailPresented)
        state.openMapDetail(isRegular: false)
        #expect(state.isMapDetailPresented)
        #expect(state.isSelectionOnMap)
        state.dismissMapDetail()
        #expect(!state.isMapDetailPresented)
        #expect(state.isSelectionOnMap)
        #expect(state.tab == .map)
    }

    @Test(arguments: [true, false])
    func mapForecastStaysOverMapWhenUnfoldingAndFolding(isOpen: Bool) {
        var state = makeState()
        state.chooseOnMap(isRegular: false)
        if isOpen { state.openMapDetail(isRegular: false) }
        state.expand()
        #expect(state.isMapDetailPresented == isOpen)
        #expect(state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: true)
        #expect(state.tab == .map)
        #expect(state.isMapDetailPresented == isOpen)
    }

    @Test func choosingOnRegularMapOpensTheForecastBesideIt() {
        var state = makeState()
        state.chooseOnMap(isRegular: true)
        #expect(state.isMapDetailPresented)
        #expect(state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: true)
        #expect(state.tab == .map)
    }

    @Test("Where a sheet can't stand beside the map, the card leads to the detail column")
    func withoutSheetPlacementTheCardOpensInTheDetailColumn() {
        var state = makeState(keepsSheet: false)
        state.chooseOnMap(isRegular: true)
        #expect(!state.isMapDetailPresented)
        #expect(state.detailShowsMap(hasSelection: true))
        state.openMapDetail(isRegular: true)
        #expect(!state.isMapDetailPresented)
        #expect(!state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: true)
        #expect(state.tab == .regions)
    }

    @Test func withoutSheetPlacementUnfoldingMovesMapForecastToDetailColumn() {
        var state = makeState(keepsSheet: false)
        state.chooseOnMap(isRegular: false)
        state.openMapDetail(isRegular: false)
        state.expand()
        #expect(!state.isMapDetailPresented)
        #expect(!state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: true)
        #expect(state.tab == .regions)
    }

    @Test func dismissingMapForecastReturnsToMap() {
        var state = makeState()
        state.chooseOnMap(isRegular: true)
        state.dismissMapDetail()
        #expect(!state.isMapDetailPresented)
        #expect(state.detailShowsMap(hasSelection: false))
        state.collapse(hasSelection: false)
        #expect(state.tab == .map)
    }

    @Test func choosingFromListReplacesMapForecast() {
        var state = makeState()
        state.chooseOnMap(isRegular: true)
        state.selectFromList()
        #expect(!state.isMapDetailPresented)
        #expect(!state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: true)
        #expect(state.tab == .regions)
    }

    @Test func unfoldingFromRegionsKeepsItsPage() {
        var state = makeState()
        state.expand()
        #expect(!state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: false)
        #expect(state.tab == .regions)
    }

    @Test func returningToMapInRegularWidthOutlinesTheRegionAndFoldsToMapTab() {
        var state = makeState()
        state.expand()
        state.returnToMap()
        #expect(state.detailShowsMap(hasSelection: true))
        state.collapse(hasSelection: true)
        #expect(state.tab == .map)
    }

    @Test func openingForecastShowsRegionsTabWithoutSheet() {
        var state = makeState(tab: .map)
        state.chooseOnMap(isRegular: false)
        state.openMapDetail(isRegular: false)
        state.openForecast()
        #expect(state.tab == .regions)
        #expect(!state.isMapDetailPresented)
        #expect(!state.isSelectionOnMap)
    }
}
