import Foundation

/// The screen a Debug launch opens for a screenshot, from `SKREDVARSEL_SCENE`:
/// `list`, `settings`, `map`, `map:3017`, `overview:3017` or `forecast:3017`. An
/// overview is a map of every region, with one chosen. Always nil in Release.
enum ScreenshotScene: Equatable {
    case list
    case settings
    case map(regionID: Int?)
    case overview(regionID: Int)
    case forecast(regionID: Int)

    static let current: ScreenshotScene? = {
        #if DEBUG
            ProcessInfo.processInfo.environment["SKREDVARSEL_SCENE"].flatMap(ScreenshotScene.init)
        #else
            nil
        #endif
    }()

    init?(_ text: String) {
        let parts = text.split(separator: ":", maxSplits: 1)
        let regionID = parts.count == 2 ? Int(parts[1]) : nil
        // A region that can't be read must not quietly give another picture.
        guard parts.count == 1 || regionID != nil else { return nil }
        switch (parts.first, regionID) {
        case ("list", nil): self = .list
        case ("settings", nil): self = .settings
        case ("map", _): self = .map(regionID: regionID)
        case ("overview", let regionID?): self = .overview(regionID: regionID)
        case ("forecast", let regionID?): self = .forecast(regionID: regionID)
        default: return nil
        }
    }
}
