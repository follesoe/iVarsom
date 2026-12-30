import Foundation

/// Words for the eight slope directions of an avalanche problem, clockwise from north.
enum ExposedAspects {
    static var north: String { String(localized: "N") }

    private static var letters: [String] {
        [
            north, String(localized: "NE"), String(localized: "E"), String(localized: "SE"),
            String(localized: "S"), String(localized: "SW"), String(localized: "W"), String(localized: "NW"),
        ]
    }

    private static var names: [String] {
        [
            String(localized: "North"), String(localized: "NorthEast"), String(localized: "East"),
            String(localized: "SouthEast"), String(localized: "South"), String(localized: "SouthWest"),
            String(localized: "West"), String(localized: "NorthWest"),
        ]
    }

    /// Indexes of the exposed directions, starting where an exposed arc begins, so
    /// that an arc across north reads "NW N NE" rather than "N NE NW".
    static func order(_ sectors: [Bool]) -> [Int] {
        let count = sectors.count
        let start = sectors.indices.first { sectors[$0] && !sectors[($0 + count - 1) % count] } ?? 0
        return (0..<count).map { (start + $0) % count }.filter { sectors[$0] }
    }

    static func shortText(_ sectors: [Bool]) -> String {
        words(sectors, all: String(localized: "All aspects"), from: letters, separator: " ") { $0 }
    }

    static func accessibilityLabel(_ sectors: [Bool]) -> String {
        words(sectors, all: String(localized: "All aspects exposed"), from: names, separator: ", ") {
            String(localized: "Exposed aspects: \($0)")
        }
    }

    private static func words(
        _ sectors: [Bool], all: String, from names: [String], separator: String, sentence: (String) -> String
    ) -> String {
        let exposed = order(sectors).filter { $0 < names.count }
        if exposed.isEmpty { return String(localized: "No aspects exposed") }
        if exposed.count == sectors.count { return all }
        return sentence(exposed.map { names[$0] }.joined(separator: separator))
    }
}
