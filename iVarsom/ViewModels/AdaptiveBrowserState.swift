import Foundation

/// Tabs shown in compact width: an iPhone, iPhone Duo's outer display, or a
/// narrow iPad window.
enum BrowserTab: String, Hashable, Sendable {
    case regions
    case map
}

/// Keeps people looking at the same content when a window changes between
/// compact and regular width, such as when iPhone Duo folds or unfolds.
///
/// Regular width shows the region list beside a detail column holding either
/// the map or a forecast chosen from the list. Compact width splits the same
/// content into tabs. A region chosen on the map is outlined there, with a card
/// that opens its forecast in a sheet over the map. Where the system can place
/// that sheet beside the map, the forecast opens at once.
struct AdaptiveBrowserState: Equatable, Sendable {
    /// The compact tab, remembered while the window is regular width.
    var tab: BrowserTab = .regions
    /// The forecast of the region chosen on the map is open over the map.
    var isMapDetailPresented = false
    /// The selection belongs to the map rather than to the list's own page.
    var isSelectionOnMap = false
    /// The day on the map, counted from today.
    var mapDay = 0
    /// Whether regular width keeps a map forecast in a sheet beside the map.
    /// Without leading sheet placement (before iOS 27, or on the Mac), the
    /// forecast moves to the detail column instead.
    var keepsMapDetailInRegularWidth = AdaptiveBrowserState.supportsMapDetailSheetInRegularWidth

    static var supportsMapDetailSheetInRegularWidth: Bool {
        #if targetEnvironment(macCatalyst)
            return false
        #else
            if #available(iOS 27, *) { return true }
            return false
        #endif
    }

    /// Whether the regular-width detail column shows the map.
    func detailShowsMap(hasSelection: Bool) -> Bool {
        !hasSelection || isSelectionOnMap
    }

    /// Called when the window becomes regular width. The map that filled the
    /// screen stays, with a region opened earlier in the list outlined on it.
    mutating func expand() {
        if isMapDetailPresented, !keepsMapDetailInRegularWidth {
            isMapDetailPresented = false
            isSelectionOnMap = false
        } else if tab == .map {
            isSelectionOnMap = true
        }
    }

    /// Called when the window becomes compact width.
    mutating func collapse(hasSelection: Bool) {
        guard hasSelection else { return }
        // A forecast in the detail column continues full screen.
        tab = isSelectionOnMap ? .map : .regions
    }

    /// A region was chosen on the map, which outlines it.
    mutating func chooseOnMap(isRegular: Bool) {
        tab = .map
        isSelectionOnMap = true
        isMapDetailPresented = isRegular && keepsMapDetailInRegularWidth
    }

    /// The card on the map was pulled up to the full forecast.
    mutating func openMapDetail(isRegular: Bool) {
        isMapDetailPresented = !isRegular || keepsMapDetailInRegularWidth
        isSelectionOnMap = isMapDetailPresented
    }

    /// The person dismissed the forecast over the map, which stays in view.
    mutating func dismissMapDetail() {
        isMapDetailPresented = false
    }

    /// A region was chosen in the list, which shows its forecast in the
    /// detail column (regular) or the Regions tab (compact).
    mutating func selectFromList() {
        tab = .regions
        isMapDetailPresented = false
        isSelectionOnMap = false
    }

    /// The detail column switched from a forecast to the map in regular width.
    mutating func returnToMap() {
        tab = .map
        isSelectionOnMap = true
    }

    /// Deep links, widgets and Shortcuts open the forecast in the Regions tab.
    mutating func openForecast() {
        selectFromList()
    }
}
