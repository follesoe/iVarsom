import Foundation

/// Public JSON served by the Icelandic Meteorological Office's avalanche website.
/// Keep this wire format separate: it is not CAAML or the Varsom API schema.
enum IcelandResponse {
    struct Detail: Decodable, Sendable {
        let regionId: String
        let regionName: String
        let keypoints: String
        let recentAvalanches: String
        let weatherForecast: String
        let snowpack: String
        let createdAt: String
        let validFrom: String
        let validTo: String
        let problems: [Problem]
        let dangers: [String: String]
    }

    struct Problem: Decodable, Sendable {
        let type: String
        let height: String
        let heightMeters: Int
        let aspectFrom: String
        let aspectTo: String
        let probability: String
        let size: Int
        let description: String
    }
}
