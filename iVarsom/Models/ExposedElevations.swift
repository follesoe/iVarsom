import Foundation

/// The elevations an avalanche problem covers. Without heights in meters, the
/// provider's symbol is relative to the treeline.
enum ExposedElevations: Equatable, Sendable {
    case above(Int)
    case below(Int)
    case between(lower: Int, upper: Int)
    case aboveAndBelow(upper: Int, lower: Int)
    case aboveTreeline, belowTreeline, aboveAndBelowTreeline, nearTreeline
    case all

    init(fill: Int, height1: Int, height2: Int) {
        let hasHeight = height1 > 0 || height2 > 0
        let height = height1 > 0 ? height1 : height2
        switch fill {
        case 2: self = hasHeight ? .below(height) : .belowTreeline
        case 3:
            self = height1 > 0 && height2 > 0 ? .aboveAndBelow(upper: height1, lower: height2) : .aboveAndBelowTreeline
        case 4:
            self = height1 > 0 && height2 > 0
                ? .between(lower: min(height1, height2), upper: max(height1, height2)) : .nearTreeline
        case 5: self = .all
        // Unknown values fall back to "above", as in the symbols.
        default: self = hasHeight ? .above(height) : .aboveTreeline
        }
    }

    /// "Above 500 meters", in one or two lines.
    var descriptions: [String] {
        switch self {
        case .above(let height): [String(localized: "Above \(String(height)) meters")]
        case .below(let height): [String(localized: "Below \(String(height)) meters")]
        case .between(let lower, let upper): [String(localized: "Between \(String(lower)) and \(String(upper)) meters")]
        case .aboveAndBelow(let upper, let lower):
            [String(localized: "Above \(String(upper)) meters"), String(localized: "Below \(String(lower)) meters")]
        case .aboveTreeline: [String(localized: "Above treeline")]
        case .belowTreeline: [String(localized: "Below treeline")]
        case .aboveAndBelowTreeline: [String(localized: "Above and below treeline")]
        case .nearTreeline: [String(localized: "Near treeline")]
        case .all: [String(localized: "All elevations")]
        }
    }

    /// The bands to fill on a drawing of a mountain, as fractions of its height
    /// from the bottom.
    var bands: [ClosedRange<Double>] {
        switch self {
        case .above(let height): [Self.fraction(height)...1]
        case .below(let height): [0...Self.fraction(height)]
        case .between(let lower, let upper): [Self.fraction(lower)...Self.fraction(upper)]
        case .aboveAndBelow(let upper, let lower):
            upper > lower ? [0...Self.fraction(lower), Self.fraction(upper)...1] : [0...1]
        case .aboveTreeline: [Self.treeline...1]
        case .belowTreeline: [0...Self.treeline]
        case .aboveAndBelowTreeline: [0...(Self.treeline - 0.1), (Self.treeline + 0.1)...1]
        case .nearTreeline: [(Self.treeline - 0.15)...(Self.treeline + 0.15)]
        case .all: [0...1]
        }
    }

    private static let treeline = 0.4

    /// The same scale on every drawing, so that problems can be compared. The
    /// highest and lowest heights stay visible.
    private static func fraction(_ height: Int) -> Double { min(max(Double(height) / 2000, 0.08), 0.92) }
}

extension AvalancheProblem {
    var exposedElevations: ExposedElevations {
        ExposedElevations(fill: ExposedHeightFill, height1: ExposedHeight1, height2: ExposedHeight2)
    }
}
