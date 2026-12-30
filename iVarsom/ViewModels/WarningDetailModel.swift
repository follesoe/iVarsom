import Foundation
import Observation

struct WarningSnapshot {
    let warnings: [AvalancheWarningDetailed]
    var source: WarningSource
    let downloadedAt: Date
    var selectedWarningID: Int?
    /// Set when these are the region list's levels and summaries, without the
    /// problems, texts and emergency warnings of the full forecasts.
    var isOverview = false

    var selectedWarning: AvalancheWarningDetailed? {
        warnings.first { $0.id == selectedWarningID }
    }
}

/// What the region list knows about a region's days.
struct RegionOverview {
    let warnings: [AvalancheWarningSimple]
    let source: WarningSource
    let downloadedAt: Date
}

@Observable
@MainActor
final class WarningDetailModel {
    private(set) var state: LoadState<WarningSnapshot> = .idle
    private(set) var regionID: Int?
    private let repository: any WarningRepositoryProviding
    private let now: () -> Date
    @ObservationIgnored private var requestID = UUID()
    /// The forecast day the person picked, kept when newer forecasts arrive.
    @ObservationIgnored private var pickedDay: (day: Date, pickedAt: Date)?

    init(repository: any WarningRepositoryProviding, now: @escaping () -> Date = { Date.current }) {
        self.repository = repository
        self.now = now
    }

    var warnings: [AvalancheWarningDetailed] { state.value?.warnings ?? [] }
    var selectedWarning: AvalancheWarningDetailed? { state.value?.selectedWarning }
    /// Whether only the levels and summaries from the region list are known.
    var isOverview: Bool { state.value?.isOverview ?? false }
    /// When the forecasts were downloaded, if they are saved ones.
    var savedAt: Date? { state.value.flatMap { $0.source == .cache ? $0.downloadedAt : nil } }
    var selectedWarningID: Int? {
        get { state.value?.selectedWarningID }
        set {
            guard var snapshot = state.value else { return }
            let picked = snapshot.warnings.first { $0.id == newValue }
            guard newValue == nil || picked != nil else { return }
            pickedDay = picked.map { ($0.ValidFrom, now()) }
            snapshot.selectedWarningID = newValue
            show(snapshot)
        }
    }

    /// Shows the forecast for a day counted from today, also in the forecasts that
    /// are still on their way. Without one for that day, the current one shows.
    func selectDay(daysFromNow: Int) {
        guard let regionID else { return }
        let date = now()
        let day = ForecastSelection.calendar(regionID: regionID).date(byAdding: .day, value: daysFromNow, to: date)!
        pickedDay = daysFromNow == 0 ? nil : (day, date)
        if let shown = state.value {
            show(snapshot(shown.warnings, shown.source, shown.downloadedAt, isOverview: shown.isOverview, at: date))
        }
    }

    private func show(_ snapshot: WarningSnapshot) {
        switch state {
        case .loaded: state = .loaded(snapshot)
        case .loading: state = .loading(previous: snapshot)
        case .idle, .failed: break
        }
    }

    /// Shows the level from the region list at once, if there is one for today.
    func selectRegion(_ id: Int?, overview: RegionOverview? = nil) {
        guard regionID != id else { return }
        regionID = id
        requestID = UUID()
        pickedDay = nil
        let known = overview.flatMap { snapshot(of: $0, at: now()) }
        state = known.map { .loading(previous: $0) } ?? .idle
    }

    /// Passes on a newer region list, so that the page never keeps a level that the
    /// list has replaced. A saved forecast stays on the day the person picked.
    func update(overview: RegionOverview) {
        guard let shown = state.value, overview.downloadedAt > shown.downloadedAt,
            let listed = snapshot(of: overview, at: now()),
            shown.isOverview || (shown.source == .cache && pickedDay == nil && !isUsable(shown, inPlaceOf: listed))
        else { return }
        show(listed)
    }

    private func snapshot(of overview: RegionOverview, at date: Date) -> WarningSnapshot? {
        current(
            overview.warnings.map(AvalancheWarningDetailed.init(overview:)), overview.source,
            overview.downloadedAt, isOverview: true, at: date)
    }

    /// Shows the forecasts already on screen or saved earlier until new ones arrive.
    func load(from: Int = WarningDateRange.defaultDaysBefore, to: Int = WarningDateRange.defaultDaysAfter) async {
        guard let regionID else { return }
        let request = UUID()
        requestID = request
        let date = now()
        if let pickedDay, !Calendar.current.isDate(pickedDay.pickedAt, inSameDayAs: date) { self.pickedDay = nil }
        state = .loading(previous: state.value.flatMap {
            current($0.warnings, $0.source, $0.downloadedAt, isOverview: $0.isOverview, at: date)
        })
        defer {
            if requestID == request, state.phase == .loading {
                state = state.value.map { .loaded($0) } ?? .idle
            }
        }
        do {
            try Task.checkCancellation()
            if state.value?.isOverview ?? true, let saved = await repository.savedWarnings(regionID: regionID) {
                try Task.checkCancellation()
                guard requestID == request else { return }
                let forecast = current(saved.warnings, .cache, saved.downloadedAt, at: date)
                if let forecast, isUsable(forecast, inPlaceOf: state.value) { state = .loading(previous: forecast) }
            }
            let query = WarningRequest(regionID: regionID, date: date, daysBefore: -from, daysAfter: to)
            let loaded = try await repository.loadWarnings(query, cachePolicy: .fallback)
            try Task.checkCancellation()
            guard requestID == request, self.regionID == regionID else { return }
            if loaded.source == .cache, let shown = state.value, shown.isOverview {
                // The download failed. What is saved may be older than the region list.
                let saved = current(loaded.warnings, .cache, loaded.downloadedAt, at: date)
                guard let saved, isUsable(saved, inPlaceOf: shown) else { return keepAsSaved(shown) }
            }
            state = .loaded(snapshot(loaded.warnings, loaded.source, loaded.downloadedAt, at: date))
        } catch {
            guard !Task.isCancelled, !(error is CancellationError),
                (error as? URLError)?.code != .cancelled,
                requestID == request, self.regionID == regionID
            else { return }
            if let shown = state.value { keepAsSaved(shown) } else { state = .failed }
        }
    }

    /// Without newer forecasts, what is on screen stays and gives its age.
    private func keepAsSaved(_ shown: WarningSnapshot) {
        var shown = shown
        shown.source = .cache
        state = .loaded(shown)
    }

    /// A saved forecast says more than the region list, but must not bring back a
    /// level that the list has since replaced.
    private func isUsable(_ saved: WarningSnapshot, inPlaceOf overview: WarningSnapshot?) -> Bool {
        guard let overview else { return true }
        return saved.downloadedAt >= overview.downloadedAt
            || saved.selectedWarning?.DangerLevel == overview.selectedWarning?.DangerLevel
    }

    private func snapshot(
        _ warnings: [AvalancheWarningDetailed], _ source: WarningSource, _ downloadedAt: Date,
        isOverview: Bool = false, at date: Date
    ) -> WarningSnapshot {
        let warnings = warnings.sorted { $0.ValidFrom < $1.ValidFrom }
        let picked = pickedDay.flatMap { picked in
            warnings.first {
                ForecastSelection.calendar(regionID: $0.RegionId).isDate($0.ValidFrom, inSameDayAs: picked.day)
            }
        }
        return WarningSnapshot(
            warnings: warnings, source: source, downloadedAt: downloadedAt,
            selectedWarningID: picked?.id ?? warnings.currentWarningIndex(on: date).map { warnings[$0].id },
            isOverview: isOverview)
    }

    /// Earlier forecasts to show while loading, but only if they include one in
    /// effect now: an old day must not look like the current forecast.
    private func current(
        _ warnings: [AvalancheWarningDetailed], _ source: WarningSource, _ downloadedAt: Date,
        isOverview: Bool = false, at date: Date
    ) -> WarningSnapshot? {
        guard warnings.contains(where: { $0.validityStart <= date && $0.validityEnd > date && $0.PublishTime <= date })
        else { return nil }
        return snapshot(warnings, source, downloadedAt, isOverview: isOverview, at: date)
    }
}
