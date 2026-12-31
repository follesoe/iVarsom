import SwiftUI
import Testing

@testable import Skredvarsel

/// The forecast's reading and avalanche problem columns.
struct ForecastColumnsLayoutTests {
    private let layout = ForecastColumnsLayout(division: nil, minimumColumnWidth: 340, gap: 16)

    @Test(arguments: [375.0, 466, 669, 695])
    func stacksWhenColumnsWouldBeTooNarrow(width: CGFloat) {
        #expect(layout.columns(width: width) == nil)
    }

    @Test func splitsEvenlyWithoutFold() throws {
        let columns = try #require(layout.columns(width: 1000))
        #expect(columns.leadingWidth == 492)
        #expect(columns.trailingStart == 508)
    }

    @Test func gapSitsOnFold() throws {
        var layout = layout
        // iPhone Duo in book pose, with the fold's interactive margins.
        layout.division = ColumnDivision(center: 480, width: 44)
        let columns = try #require(layout.columns(width: 951))
        #expect(columns.leadingWidth == 458)
        #expect(columns.trailingStart == 502)
    }

    @Test func flatFoldKeepsColumnsInPlaceWithMinimumGap() throws {
        var layout = layout
        layout.division = ColumnDivision(center: 475, width: 0)
        let columns = try #require(layout.columns(width: 951))
        #expect(columns.leadingWidth == 467)
        #expect(columns.trailingStart == 483)
    }

    @Test func foldNearEdgeFallsBackToEvenSplit() throws {
        var layout = layout
        layout.division = ColumnDivision(center: 200, width: 20)
        let columns = try #require(layout.columns(width: 1000))
        #expect(columns.leadingWidth == 492)
    }

    @Test func infiniteWidthStacks() {
        #expect(layout.columns(width: .infinity) == nil)
    }

    @MainActor
    @Test("The symbols and heights of a problem fit the narrowest column", arguments: [(1200, 1200, 1), (1200, 700, 4)])
    func problemFitsNarrowestColumn(height1: Int, height2: Int, fill: Int) throws {
        let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
        var problem = try #require(warnings.first?.AvalancheProblems?.first)
        problem.ExposedHeight1 = height1
        problem.ExposedHeight2 = height2
        problem.ExposedHeightFill = fill
        let width = layout.minimumColumnWidth - 32  // The column's own padding.
        let proposal = CGSize(width: width, height: 2000)
        let image = UIHostingController(rootView: AvalancheProblemView(problem: problem))
        #expect(image.sizeThatFits(in: proposal).width <= width)
        let card = UIHostingController(rootView: ForecastProblemCard(problem: problem, textLanguageCode: "en"))
        #expect(card.sizeThatFits(in: proposal).width <= width)
    }

    @MainActor
    /// The subviews in each column for the given heights.
    private func columns(_ heights: [CGFloat], stretching: Int? = nil, most: CGFloat = 460) -> [ForecastColumnsLayout.Column] {
        layout.arrangement(
            width: 1000, count: heights.count, height: { index, _ in heights[index] }, stretching: stretching,
            stretched: { min($1.height, most) })
    }

    @MainActor
    @Test("Each card with details continues in the shorter column")
    func detailsBalanceColumns() {
        let result = columns([464, 680, 340, 500, 70])
        #expect(result[0].items.map(\.index) == [0, 2, 4])
        #expect(result[1].items.map(\.index) == [1, 3])
        #expect(result[0].height == 898)
        #expect(result[1].height == 1192)
    }

    @MainActor
    @Test("The assessment stays under the summary and the weather under the problems, whatever their heights")
    func partsKeepTheirColumns() {
        let result = columns([400, 100, 300, 80, 60])
        #expect(result[0].items.map(\.index) == [0, 2])
        #expect(result[1].items.map(\.index) == [1, 3, 4])
    }

    @MainActor
    @Test("In one column the parts stand in reading order")
    func partsStackInOrder() {
        let result = layout.arrangement(width: 390, count: 5, height: { _, _ in 100 })
        #expect(result.map { $0.items.map(\.index) } == [[0, 1, 2, 3, 4]])
    }

    @MainActor
    @Test("The map takes up the rest of the shorter column, as far as it can")
    func mapFillsShorterColumn() {
        // 660 below 412, with a last card of 70 under the map.
        let filled = columns([400, 900, 0, 0, 260, 70], stretching: 4)
        #expect(filled[0].items.map(\.index) == [0, 2, 4, 5])
        #expect(filled[0].items.map(\.height) == [400, 0, 406, 70])
        #expect(filled[0].items.map(\.y) == [0, 400, 412, 830])
        #expect(filled[0].height == 900)
        let limited = columns([100, 1000, 0, 0, 260, 70], stretching: 4)
        #expect(limited[0].items.map(\.height) == [100, 0, 460, 70])
        #expect(limited[0].items.map(\.y) == [0, 100, 112, 584])
        // Nothing to fill beside a shorter column.
        let longer = columns([400, 420, 0, 0, 260], stretching: 4)
        #expect(longer[0].items.map(\.height) == [400, 0, 260])
    }

    @MainActor
    @Test func emptyPartTakesNoSpace() {
        let result = columns([100, 300, 0, 0, 50])
        #expect(result[0].items.map(\.y) == [0, 100, 112])
        #expect(result[0].height == 162)
    }

    @MainActor
    @Test("In two columns the detailed texts continue below the summary, beside the problems", arguments: [
        // 100 + 300 + 80, and two gaps of 12.
        (390, 504), (1000, 300),
    ] as [(CGFloat, CGFloat)])
    func detailsFollowSummary(width: CGFloat, height: CGFloat) {
        let host = UIHostingController(rootView: layout.callAsFunction {
            Color.clear.frame(height: 100)
            Color.clear.frame(height: 300)
            Color.clear.frame(height: 80)
        })
        host.safeAreaRegions = []
        #expect(host.sizeThatFits(in: CGSize(width: width, height: 5000)).height == height)
    }

    @Test("A range runs from the lowest height, and only splits between its two numbers")
    func heightLines() {
        func lines(_ height1: Int, _ height2: Int) -> [String] {
            ExposedHeightArrow(exposedHeight1: height1, exposedHeight2: height2, exposedHeightFill: 4, fontSize: 16)
                .heightLines.map { $0.replacing("\u{00A0}", with: " ") }
        }
        #expect(lines(1000, 1000) == ["1000 m"])
        #expect(lines(1200, 700) == ["700–", "1200 m"])
    }
}
