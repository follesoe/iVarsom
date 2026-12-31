import SwiftUI

/// A vertical fold crossing a view, in the view's coordinate space.
struct ColumnDivision: Equatable, Sendable {
    /// The fold's center.
    var center: CGFloat
    /// The fold's width, including the system's margin for interactive content.
    /// Zero (apart from margins) while iPhone Duo lies flat.
    var width: CGFloat
}

/// Lays out a forecast in two columns when there is room, and in one otherwise.
///
/// The subviews are in reading order: the summary, the avalanche problems, the
/// assessment and travel advice, the weather, and then any number of cards with
/// details. In two columns the problems and weather stand beside the summary and
/// assessment, and each further card continues in the column that is shorter so far. Keeping the same subviews in both arrangements preserves
/// their state when the width changes, such as when iPhone Duo unfolds. When a
/// vertical fold crosses the view, as in iPhone Duo's book pose, the gap between the
/// columns sits on the fold.
struct ForecastColumnsLayout: Layout {
    var division: ColumnDivision?
    var minimumColumnWidth: CGFloat
    var gap: CGFloat = 16
    /// Space outside the columns. The division and column widths count from the
    /// edge of the view, so that the gap meets the fold.
    var margin: CGFloat = 16
    /// Space between the parts above each other.
    var stackSpacing: CGFloat = 12

    /// The parts that take turns between the columns, however tall they are, so that
    /// they don't change places when the full forecast or a translation arrives.
    static let fixedParts = 4

    /// The leading column's width and the trailing column's start, or nil to stack.
    func columns(width: CGFloat) -> (leadingWidth: CGFloat, trailingStart: CGFloat)? {
        guard width.isFinite else { return nil }
        if let division {
            let halfGap = max(division.width, gap) / 2
            let leadingWidth = division.center - halfGap
            let trailingStart = division.center + halfGap
            if leadingWidth >= minimumColumnWidth, width - trailingStart >= minimumColumnWidth {
                return (leadingWidth, trailingStart)
            }
            // A fold too close to an edge to split around: decide by width alone.
        }
        let leadingWidth = (width - gap) / 2
        guard leadingWidth >= minimumColumnWidth else { return nil }
        return (leadingWidth, leadingWidth + gap)
    }

    struct Column: Equatable {
        var x: CGFloat
        var width: CGFloat
        /// The subviews from the top, with their heights.
        var items: [Item] = []
        var height: CGFloat = 0

        struct Item: Equatable {
            var index: Int
            var y: CGFloat
            var height: CGFloat
        }

        /// An empty part takes no space.
        mutating func add(_ index: Int, height itemHeight: CGFloat, spacing: CGFloat) {
            let y = height > 0 && itemHeight > 0 ? height + spacing : height
            items.append(Item(index: index, y: y, height: itemHeight))
            height = y + itemHeight
        }
    }

    /// - Parameters:
    ///   - height: A subview's height in a column of the given width.
    ///   - stretching: The subview that can take up the rest of a shorter column.
    ///   - stretched: The height that subview takes when offered more than its own.
    func arrangement(
        width: CGFloat, count: Int, height: (Int, CGFloat) -> CGFloat, stretching: Int? = nil,
        stretched: (Int, CGSize) -> CGFloat = { $1.height }
    ) -> [Column] {
        guard count > 1, let columns = columns(width: width) else {
            var column = Column(x: margin, width: max(0, width - 2 * margin))
            for index in 0..<count { column.add(index, height: height(index, column.width), spacing: stackSpacing) }
            return [column]
        }
        var result = [
            Column(x: margin, width: max(0, columns.leadingWidth - margin)),
            Column(x: columns.trailingStart, width: max(0, width - columns.trailingStart - margin)),
        ]
        for index in 0..<count {
            let column = index < Self.fixedParts ? index % 2 : (result[0].height <= result[1].height ? 0 : 1)
            result[column].add(index, height: height(index, result[column].width), spacing: stackSpacing)
        }
        guard let stretching, let column = result.firstIndex(where: { $0.items.contains { $0.index == stretching } }),
            let item = result[column].items.firstIndex(where: { $0.index == stretching })
        else { return result }
        let missing = result[1 - column].height - result[column].height
        guard missing > 0 else { return result }
        let own = result[column].items[item].height
        let extra = stretched(stretching, CGSize(width: result[column].width, height: own + missing)) - own
        guard extra > 0 else { return result }
        result[column].items[item].height += extra
        for index in result[column].items.indices where index > item { result[column].items[index].y += extra }
        result[column].height += extra
        return result
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> [Column] {
        arrangement(
            width: width, count: subviews.count,
            height: { subviews[$0].sizeThatFits(ProposedViewSize(width: $1, height: nil)).height },
            stretching: subviews.firstIndex { $0[FillsForecastColumn.self] },
            stretched: { subviews[$0].sizeThatFits(ProposedViewSize($1)).height })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 390, height: 0)).width
        return CGSize(width: width, height: arrangement(width: width, subviews: subviews).map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for column in arrangement(width: bounds.width, subviews: subviews) {
            for item in column.items {
                let stretches = subviews[item.index][FillsForecastColumn.self]
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + column.x, y: bounds.minY + item.y), anchor: .topLeading,
                    proposal: ProposedViewSize(width: column.width, height: stretches ? item.height : nil))
            }
        }
    }
}

private struct FillsForecastColumn: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    /// Lets a card in a `ForecastColumnsLayout` take up the rest of a shorter column.
    func fillsForecastColumn() -> some View { layoutValue(key: FillsForecastColumn.self, value: true) }
}

extension GeometryProxy {
    /// A vertical fold crossing this view at least `minimumInset` from either
    /// edge, such as iPhone Duo's hinge in book pose. Includes the fold while
    /// the device lies flat, so columns don't move as it folds.
    func verticalDivision(minimumInset: CGFloat) -> ColumnDivision? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
            guard #available(iOS 27.1, *) else { return nil }
            let width = size.width
            return reservedRegions(kind: .division, options: .includeInactive)
                .map(\.frame)
                .first { frame in
                    frame.height > frame.width
                        && frame.midX >= minimumInset && frame.midX <= width - minimumInset
                }
                .map { ColumnDivision(center: $0.midX, width: $0.width) }
        #else
            return nil
        #endif
    }
}
