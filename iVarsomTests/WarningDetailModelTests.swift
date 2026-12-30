import Foundation
import Testing

@testable import Skredvarsel

@MainActor
struct WarningDetailModelTests {
    private let directory = TemporaryDirectory()
    private let norway = StubNorwayClient()
    private let sweden = StubSwedenClient()

    private func model() -> WarningDetailModel {
        let repository = WarningRepository(
            norway: norway, sweden: sweden, iceland: StubIcelandClient(), cache: CacheService(directory: directory.url))
        let model = WarningDetailModel(repository: repository, now: { Fixtures.date })
        model.selectRegion(3003)
        return model
    }

    @Test func awaitingWarningsWaitsForCompletionAndSelectsToday() async {
        let today = Fixtures.warning()
        var yesterday = Fixtures.warning(date: Fixtures.date.addingTimeInterval(-86400))
        yesterday.RegId = 42
        norway.detailed = { _ in [today, yesterday] }
        let vm = model()
        await vm.load()
        #expect(vm.state.phase == .loaded)
        #expect(vm.warnings.count == 2)
        #expect(vm.selectedWarning?.ValidFrom == Fixtures.date)
        vm.selectedWarningID = 42
        #expect(vm.selectedWarning?.ValidFrom == yesterday.ValidFrom)
        vm.selectedWarningID = 999
        #expect(vm.selectedWarningID == 42)
    }

    @Test(arguments: [false, true]) func olderRequestCannotOverwriteNewSelection(fails: Bool) async {
        let gate = WarningGate()
        norway.detailed = { id in id == 3003 ? try await gate.load() : [Fixtures.warning(id)] }
        let vm = model()
        let first = Task { await vm.load() }
        await gate.waitUntilStarted()
        vm.selectRegion(3006)
        await vm.load()
        gate.finish(fails ? .failure(TestFailure.offline) : .success([Fixtures.warning()]))
        await first.value
        #expect(vm.selectedWarning?.RegionId == 3006)
        #expect(vm.warnings.map(\.RegionId) == [3006])
        #expect(vm.state.phase == .loaded)
    }

    /// The fixture's day and the days after it, with their own IDs.
    private func warnings(_ days: Range<Int>, danger: DangerLevel, firstID: Int) -> [AvalancheWarningDetailed] {
        days.map { day in
            var warning = Fixtures.warning(date: Fixtures.date.addingTimeInterval(Double(day) * 86400), danger: danger)
            warning.PublishTime = Fixtures.date
            warning.RegId = firstID + day
            return warning
        }
    }

    @Test("Cancelling keeps the saved forecast, and never leaves the spinner running", arguments: [false, true])
    func cancellationEndsLoading(hasSavedForecast: Bool) async {
        if hasSavedForecast {
            await CacheService(directory: directory.url).saveWarningsDetailed([Fixtures.warning()], regionId: 3003)
        }
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        let task = Task { await vm.load() }
        await gate.waitUntilStarted()
        task.cancel()
        gate.finish(.failure(URLError(.cancelled)))
        await task.value
        #expect(vm.state.phase == (hasSavedForecast ? .loaded : .idle))
        #expect(vm.warnings.isEmpty == !hasSavedForecast)
        #expect((vm.savedAt != nil) == hasSavedForecast)
    }

    @Test("A saved forecast shows at once with its age, and the picked day stays when the new one arrives")
    func savedForecastShowsWhileLoading() async {
        let savedAt = Fixtures.date.addingTimeInterval(3600)
        await CacheService(directory: directory.url, now: { savedAt })
            .saveWarningsDetailed(warnings(0..<2, danger: .level2, firstID: 10), regionId: 3003)
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        let loading = Task { await vm.load() }
        await gate.waitUntilStarted()
        #expect(vm.state.phase == .loading)
        #expect(vm.selectedWarning?.DangerLevel == .level2)
        #expect(vm.savedAt == savedAt)
        vm.selectedWarningID = 11
        #expect(vm.selectedWarningID == 11)

        gate.finish(.success(warnings(0..<3, danger: .level4, firstID: 20)))
        await loading.value
        #expect(vm.state.phase == .loaded)
        #expect(vm.savedAt == nil)
        #expect(vm.selectedWarningID == 21)
        #expect(vm.selectedWarning?.DangerLevel == .level4)
    }

    private func overview(
        danger: DangerLevel, days: Range<Int> = 0..<3, downloadedAt: Date = Fixtures.date
    ) -> RegionOverview {
        RegionOverview(
            warnings: warnings(days, danger: danger, firstID: 10).map(\.summary), source: .network,
            downloadedAt: downloadedAt)
    }

    @Test("The level from the region list shows at once, until the full forecast arrives")
    func overviewShowsWhileLoading() async {
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level4))
        #expect(vm.selectedWarning?.DangerLevel == .level4)
        #expect(vm.selectedWarning?.MainText == "Test warning")
        #expect(vm.isOverview)
        #expect(vm.state.phase == .loading)
        let loading = Task { await vm.load() }
        await gate.waitUntilStarted()
        #expect(vm.isOverview)
        #expect(vm.savedAt == nil)
        vm.selectedWarningID = 12
        gate.finish(.success(warnings(-1..<3, danger: .level4, firstID: 20)))
        await loading.value
        #expect(!vm.isOverview)
        #expect(vm.selectedWarningID == 22)
    }

    @Test("Without the full forecast, the level from the region list stays and says so")
    func overviewRemainsWhenLoadingFails() async {
        norway.detailed = { _ in throw TestFailure.offline }
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level4))
        await vm.load()
        #expect(vm.state.phase == .loaded)
        #expect(vm.isOverview)
        #expect(vm.selectedWarning?.DangerLevel == .level4)
        #expect(vm.savedAt == Fixtures.date)
        norway.detailed = { _ in [Fixtures.warning(3006)] }
        await vm.load()
        #expect(!vm.isOverview)
        #expect(vm.savedAt == nil)
    }

    @Test("A saved forecast fills in the list's level, but an older one never changes it", arguments: [
        (.level4, -3600, true), (.level2, -3600, false), (.level2, 3600, true),
    ] as [(DangerLevel, Double, Bool)])
    func savedForecastAgreesWithOverview(saved: DangerLevel, age: Double, isShown: Bool) async {
        await CacheService(directory: directory.url, now: { Fixtures.date.addingTimeInterval(age) })
            .saveWarningsDetailed(warnings(0..<2, danger: saved, firstID: 30), regionId: 3006)
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level4))
        let loading = Task { await vm.load() }
        await gate.waitUntilStarted()
        #expect(vm.isOverview == !isShown)
        #expect(vm.selectedWarning?.DangerLevel == (isShown ? saved : .level4))
        gate.finish(.success([Fixtures.warning(3006)]))
        await loading.value
    }

    @Test("When the download fails, an older saved forecast doesn't replace the list's level", arguments: [
        (.level4, -3600, true), (.level2, -3600, false), (.level2, 3600, true),
    ] as [(DangerLevel, Double, Bool)])
    func failedDownloadKeepsListedLevel(saved: DangerLevel, age: Double, isShown: Bool) async {
        await CacheService(directory: directory.url, now: { Fixtures.date.addingTimeInterval(age) })
            .saveWarningsDetailed(warnings(0..<2, danger: saved, firstID: 30), regionId: 3006)
        norway.detailed = { _ in throw TestFailure.offline }
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level4))
        await vm.load()
        #expect(vm.state.phase == .loaded)
        #expect(vm.isOverview == !isShown)
        #expect(vm.selectedWarning?.DangerLevel == (isShown ? saved : .level4))
        #expect(vm.savedAt == (isShown ? Fixtures.date.addingTimeInterval(age) : Fixtures.date))
    }

    @Test("A newer list replaces the list's level on an open page, while loading and after a failure", arguments: [
        (true, 60, DangerLevel.level4), (false, 60, .level4), (true, 0, .level3), (false, 0, .level3),
    ])
    func newerListReplacesOverview(whileLoading: Bool, age: Double, expected: DangerLevel) async {
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level3))
        vm.selectedWarningID = 11
        let loading = Task { await vm.load() }
        await gate.waitUntilStarted()
        let newer = overview(danger: .level4, downloadedAt: Fixtures.date.addingTimeInterval(age))
        if whileLoading { vm.update(overview: newer) }
        gate.finish(.failure(TestFailure.offline))
        await loading.value
        if !whileLoading { vm.update(overview: newer) }
        #expect(vm.state.phase == .loaded)
        #expect(vm.isOverview)
        #expect(vm.selectedWarning?.DangerLevel == expected)
        #expect(vm.selectedWarningID == 11)
    }

    @Test("A saved forecast gives way to a newer list with another level, unless the person picked a day", arguments: [
        (DangerLevel.level4, false, true), (.level3, false, false), (.level4, true, false),
    ])
    func newerListReplacesSavedForecast(listed: DangerLevel, picksDay: Bool, isReplaced: Bool) async {
        await CacheService(directory: directory.url, now: { Fixtures.date.addingTimeInterval(-3600) })
            .saveWarningsDetailed(warnings(-1..<2, danger: .level3, firstID: 30), regionId: 3003)
        norway.detailed = { _ in throw TestFailure.offline }
        let vm = model()
        await vm.load()
        if picksDay { vm.selectedWarningID = 29 }
        vm.update(overview: overview(danger: listed))
        #expect(vm.isOverview == isReplaced)
        #expect(vm.selectedWarningID == (isReplaced ? 10 : picksDay ? 29 : 30))
    }

    @Test("A full forecast that was just downloaded stays when a newer list arrives")
    func newerListKeepsFullForecast() async {
        let vm = model()
        await vm.load()
        vm.update(overview: overview(danger: .level4, downloadedAt: Fixtures.date.addingTimeInterval(86400 * 365)))
        #expect(!vm.isOverview)
        #expect(vm.selectedWarning?.DangerLevel == .level3)
    }

    @Test("The day chosen on the map opens, also when the forecasts arrive later")
    func mapDayOpens() async {
        let days = warnings(0..<3, danger: .level3, firstID: 20)
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level3))
        vm.selectDay(daysFromNow: 1)
        #expect(vm.selectedWarningID == 11)
        let loading = Task { await vm.load() }
        await gate.waitUntilStarted()
        gate.finish(.success(days))
        await loading.value
        #expect(vm.selectedWarningID == 21)
        vm.selectDay(daysFromNow: 5)  // Not published yet: the current one.
        #expect(vm.selectedWarningID == 20)
        vm.selectDay(daysFromNow: 2)
        #expect(vm.selectedWarningID == 22)
        vm.selectDay(daysFromNow: 0)
        #expect(vm.selectedWarningID == 20)
        #expect(vm.state.phase == .loaded)
    }

    @Test("A list without a level for now shows none")
    func expiredOverviewIsNotShown() {
        let vm = model()
        vm.selectRegion(3006, overview: overview(danger: .level4, days: -3 ..< -1))
        #expect(vm.selectedWarning == nil)
        #expect(vm.state.phase == .idle)
    }

    @Test("Refreshing keeps the forecast on screen, also when it fails")
    func refreshKeepsForecast() async {
        let first = warnings(0..<2, danger: .level3, firstID: 10)
        norway.detailed = { _ in first }
        let vm = model()
        await vm.load()
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let refresh = Task { await vm.load() }
        await gate.waitUntilStarted()
        #expect(vm.selectedWarning?.DangerLevel == .level3)
        #expect(vm.savedAt == nil)
        gate.finish(.failure(TestFailure.offline))
        await refresh.value
        #expect(vm.state.phase == .loaded)
        #expect(vm.selectedWarning?.DangerLevel == .level3)
        #expect(vm.savedAt != nil)
    }

    @Test("An old forecast is not shown as current while loading, but remains if there is nothing newer")
    func expiredForecastWaitsForTheDownload() async {
        await CacheService(directory: directory.url)
            .saveWarningsDetailed(warnings(-3 ..< -1, danger: .level2, firstID: 10), regionId: 3003)
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        let loading = Task { await vm.load() }
        await gate.waitUntilStarted()
        #expect(vm.selectedWarning == nil)
        gate.finish(.failure(TestFailure.offline))
        await loading.value
        #expect(vm.selectedWarning?.ValidFrom == Fixtures.date.addingTimeInterval(-2 * 86400))
        #expect(vm.savedAt != nil)
    }

    @Test("The next day starts on that day's forecast, whatever was picked the day before")
    func pickedDayLastsForTheDay() async {
        let days = warnings(0..<3, danger: .level3, firstID: 10)
        norway.detailed = { _ in days }
        var date = Fixtures.date
        let repository = WarningRepository(
            norway: norway, sweden: sweden, iceland: StubIcelandClient(), cache: CacheService(directory: directory.url))
        let vm = WarningDetailModel(repository: repository, now: { date })
        vm.selectRegion(3003)
        await vm.load()
        #expect(vm.selectedWarningID == 10)
        vm.selectedWarningID = 12
        await vm.load()
        #expect(vm.selectedWarningID == 12)
        date = date.addingTimeInterval(86400)
        await vm.load()
        #expect(vm.selectedWarningID == 11)
    }

    @Test func deselectionInvalidatesPendingWarning() async {
        let gate = WarningGate()
        norway.detailed = { _ in try await gate.load() }
        let vm = model()
        let task = Task { await vm.load() }
        await gate.waitUntilStarted()
        vm.selectRegion(nil)
        gate.finish(.success([Fixtures.warning()]))
        await task.value
        #expect(vm.state.phase == .idle)
        #expect(vm.warnings.isEmpty)
    }

    @Test func offlineWarningFallback() async {
        let cache = CacheService(directory: directory.url)
        await cache.saveWarningsDetailed([Fixtures.warning()], regionId: 3003)
        norway.detailed = { _ in throw TestFailure.offline }
        let vm = model()
        await vm.load()
        #expect(vm.state.value?.source == .cache)
        #expect(vm.selectedWarning?.RegionId == 3003)
    }

    @Test func failedAndEmptyResponsesAreDistinct() async {
        let vm = model()
        norway.detailed = { _ in throw TestFailure.offline }
        await vm.load()
        #expect(vm.state.phase == .failed)
        norway.detailed = { _ in [] }
        await vm.load()
        #expect(vm.state.phase == .loaded)
        #expect(vm.selectedWarning == nil)
        #expect(vm.warnings.isEmpty)
    }

    @Test func swedishHistoryHonorsRequestedRange() async {
        let vm = model()
        vm.selectRegion(100001)
        await vm.load(from: -5, to: 2)
        #expect(sweden.requestedDaysBefore == 5)
    }
}
