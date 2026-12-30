import Foundation
import CoreLocation
import MapKit
import SwiftUI

/// Where a person is in the forecast areas.
struct ForecastLocation: Sendable, Hashable {
    let regionID: Int
    /// The part of the region, used on days the region is split.
    var partID: Int? = nil
}

struct RegionGeoData: Sendable {
    let features: [Feature]
    /// The parts Swedish regions can be split into, by region ID.
    var parts: [Int: [Feature]] = [:]

    struct Feature: Sendable {
        let id: Int
        let name: String
        let country: String
        let polygons: [[CLLocationCoordinate2D]]

        func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
            polygons.contains { RegionGeoData.pointInPolygon(point: coordinate, polygon: $0) }
        }
    }

    func containingLocation(at coordinate: CLLocationCoordinate2D) -> ForecastLocation? {
        containingRegion(at: coordinate).map { location(coordinate, in: $0) }
    }

    func nearestLocation(at coordinate: CLLocationCoordinate2D) -> ForecastLocation? {
        findNearestRegion(at: coordinate).map { location(coordinate, in: $0) }
    }

    /// Only a position clearly inside a single part belongs to it. The parts don't
    /// always cover their region: Abisko/Riksgränsfjällen grew in 2026, but its
    /// parts did not. Elsewhere, the whole region's forecast applies.
    private func location(_ coordinate: CLLocationCoordinate2D, in region: Feature) -> ForecastLocation {
        let matches = (parts[region.id] ?? []).filter { $0.contains(coordinate) }
        return ForecastLocation(regionID: region.id, partID: matches.count == 1 ? matches[0].id : nil)
    }

    func polygon(for regionId: Int) -> [[CLLocationCoordinate2D]]? {
        features.first { $0.id == regionId }?.polygons
    }

    func mapRegion(for regionIDs: Set<Int>) -> MKCoordinateRegion? {
        let points = features.filter { regionIDs.contains($0.id) }.flatMap(\.polygons).flatMap { $0 }
        guard let south = points.map(\.latitude).min(), let north = points.map(\.latitude).max(),
              let west = points.map(\.longitude).min(), let east = points.map(\.longitude).max() else { return nil }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2),
            span: MKCoordinateSpan(latitudeDelta: max(1, (north - south) * 1.15),
                                   longitudeDelta: max(1, (east - west) * 1.15)))
    }

    func containingRegion(at coordinate: CLLocationCoordinate2D) -> Feature? {
        features.first { $0.contains(coordinate) }
    }

    /// Find the A-region containing the coordinate, or the nearest one by polygon edge distance.
    func findNearestRegion(at coordinate: CLLocationCoordinate2D) -> Feature? {
        if let containing = containingRegion(at: coordinate) { return containing }

        // Fallback: nearest region by distance to polygon edge
        var bestFeature: Feature?
        var bestDistance: CLLocationDistance = .greatestFiniteMagnitude

        for feature in features {
            for polygon in feature.polygons {
                let dist = RegionGeoData.minimumDistanceToEdge(from: coordinate, polygon: polygon)
                if dist < bestDistance {
                    bestDistance = dist
                    bestFeature = feature
                }
            }
        }

        return bestFeature
    }

    static func pointInPolygon(point: CLLocationCoordinate2D, polygon: [CLLocationCoordinate2D]) -> Bool {
        let n = polygon.count
        guard n >= 3 else { return false }
        var inside = false
        var j = n - 1
        for i in 0..<n {
            let yi = polygon[i].latitude
            let xi = polygon[i].longitude
            let yj = polygon[j].latitude
            let xj = polygon[j].longitude
            if ((yi > point.latitude) != (yj > point.latitude)) &&
                (point.longitude < (xj - xi) * (point.latitude - yi) / (yj - yi) + xi) {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Minimum distance in meters from a point to the nearest edge of a polygon.
    static func minimumDistanceToEdge(from point: CLLocationCoordinate2D, polygon: [CLLocationCoordinate2D]) -> CLLocationDistance {
        let n = polygon.count
        guard n >= 2 else { return .greatestFiniteMagnitude }

        let pointLocation = CLLocation(latitude: point.latitude, longitude: point.longitude)
        var minDistance: CLLocationDistance = .greatestFiniteMagnitude

        for i in 0..<n {
            let j = (i + 1) % n
            let closest = closestPointOnSegment(point: point, a: polygon[i], b: polygon[j])
            let dist = pointLocation.distance(from: CLLocation(latitude: closest.latitude, longitude: closest.longitude))
            if dist < minDistance {
                minDistance = dist
            }
        }

        return minDistance
    }

    /// Closest point on line segment AB to the given point, using cos(lat) longitude correction.
    private static func closestPointOnSegment(
        point: CLLocationCoordinate2D,
        a: CLLocationCoordinate2D,
        b: CLLocationCoordinate2D
    ) -> CLLocationCoordinate2D {
        let cosLat = cos(point.latitude * .pi / 180)
        let px = (point.longitude - a.longitude) * cosLat
        let py = point.latitude - a.latitude
        let dx = (b.longitude - a.longitude) * cosLat
        let dy = b.latitude - a.latitude

        let lenSq = dx * dx + dy * dy
        guard lenSq > 0 else { return a }

        let t = max(0, min(1, (px * dx + py * dy) / lenSq))
        return CLLocationCoordinate2D(
            latitude: a.latitude + t * (b.latitude - a.latitude),
            longitude: a.longitude + t * (b.longitude - a.longitude))
    }

    static func centroid(of polygons: [[CLLocationCoordinate2D]]) -> CLLocationCoordinate2D {
        var totalLat = 0.0
        var totalLon = 0.0
        var count = 0
        for polygon in polygons {
            for coord in polygon {
                totalLat += coord.latitude
                totalLon += coord.longitude
                count += 1
            }
        }
        guard count > 0 else {
            return CLLocationCoordinate2D(latitude: 65, longitude: 14)
        }
        return CLLocationCoordinate2D(latitude: totalLat / Double(count), longitude: totalLon / Double(count))
    }

    /// The centre of a polygon's area. Unlike the average of its points, it isn't
    /// drawn towards a detailed border, such as the one two parts share.
    static func areaCentroid(of polygon: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D? {
        guard let origin = polygon.first else { return nil }
        var area = 0.0
        var latitude = 0.0
        var longitude = 0.0
        for (a, b) in zip(polygon, polygon.dropFirst() + [origin]) {
            let (ax, ay) = (a.longitude - origin.longitude, a.latitude - origin.latitude)
            let (bx, by) = (b.longitude - origin.longitude, b.latitude - origin.latitude)
            let cross = ax * by - bx * ay
            area += cross
            longitude += (ax + bx) * cross
            latitude += (ay + by) * cross
        }
        guard area != 0 else { return nil }
        return CLLocationCoordinate2D(
            latitude: origin.latitude + latitude / (3 * area), longitude: origin.longitude + longitude / (3 * area))
    }

    /// Read once for the app, whose maps and location all need it.
    static let shared = load()

    static func load() -> RegionGeoData? {
        guard let url = Bundle.main.url(forResource: "regions", withExtension: "geojson"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = json["features"] as? [[String: Any]] else {
            return nil
        }

        var regions: [Feature] = []
        var parts: [Int: [Feature]] = [:]
        for json in features {
            guard let feature = parseFeature(json) else { continue }
            if let parent = (json["properties"] as? [String: Any])?["parent"] as? Int {
                parts[parent, default: []].append(feature)
            } else {
                regions.append(feature)
            }
        }
        return RegionGeoData(features: regions, parts: parts)
    }

    private static func parseFeature(_ json: [String: Any]) -> Feature? {
        guard let properties = json["properties"] as? [String: Any],
              let id = properties["id"] as? Int,
              let geometry = json["geometry"] as? [String: Any],
              let type = geometry["type"] as? String else {
            return nil
        }

        let name = properties["name"] as? String ?? ""
        let country = properties["country"] as? String ?? ""
        let polygons: [[CLLocationCoordinate2D]]

        switch type {
        case "Polygon":
            guard let coordinates = geometry["coordinates"] as? [[[Double]]] else { return nil }
            polygons = coordinates.map { ring in
                ring.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
            }
        case "MultiPolygon":
            guard let coordinates = geometry["coordinates"] as? [[[[Double]]]] else { return nil }
            polygons = coordinates.flatMap { polygon in
                polygon.map { ring in
                    ring.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
                }
            }
        default:
            return nil
        }

        return Feature(id: id, name: name, country: country, polygons: polygons)
    }
}

/// An area on the map with a danger level of its own: a region or, on a day the
/// region is split, one of its parts.
struct ForecastMapArea: Identifiable {
    let region: RegionSummary
    let warning: AvalancheWarningSimple?
    let polygons: [[CLLocationCoordinate2D]]
    var daysFromNow = 0

    var id: Int { part?.id ?? region.id }
    var part: ForecastPart? { warning?.Part }
    var dangerLevel: DangerLevel { warning?.DangerLevel ?? .unknown }
    /// Without a level, gray rather than that level's pale blue, which looks like water.
    var mapColor: Color { dangerLevel == .unknown ? .gray : dangerLevel.color }
    /// From today to tomorrow, so only for today.
    var trend: DangerTrend? { daysFromNow == 0 ? region.forecast(inPart: part?.id).dangerTrend : nil }
    var name: String { part.map { "\(region.Name), \($0.shortName)" } ?? region.Name }
    /// Two parts are close together, so their labels need more room between them.
    var labelCoordinate: CLLocationCoordinate2D {
        (part == nil ? nil : polygons.first.flatMap(RegionGeoData.areaCentroid)) ?? RegionGeoData.centroid(of: polygons)
    }
}

extension RegionGeoData {
    /// The areas to draw for a region on a day. A split region is drawn as a whole,
    /// with its highest level, unless every part has a border.
    func mapAreas(for region: RegionSummary, at date: Date, daysFromNow: Int = 0) -> [ForecastMapArea] {
        let warning = ForecastSelection.warning(in: region.AvalancheWarningList, daysFromNow: daysFromNow, at: date)
        return mapAreas(for: region, warning: warning, daysFromNow: daysFromNow)
    }

    func mapAreas(
        for region: RegionSummary, warning: AvalancheWarningSimple?, daysFromNow: Int = 0
    ) -> [ForecastMapArea] {
        guard let whole = wholeArea(of: region, warning: warning, daysFromNow: daysFromNow) else { return [] }
        let warnings = whole.warning?.Parts ?? []
        let areas = warnings.compactMap { part in
            parts[region.id]?.first { $0.id == part.Part?.id }.map {
                ForecastMapArea(region: region, warning: part, polygons: $0.polygons, daysFromNow: daysFromNow)
            }
        }
        return areas.isEmpty || areas.count < warnings.count ? [whole] : areas
    }

    /// The area at a position on the map. Inside a split region but outside its
    /// parts, that is the whole region.
    func mapArea(
        at coordinate: CLLocationCoordinate2D, in regions: [RegionSummary], date: Date, daysFromNow: Int = 0
    ) -> ForecastMapArea? {
        guard let feature = containingRegion(at: coordinate),
              let region = regions.first(where: { $0.id == feature.id }) else { return nil }
        return mapAreas(for: region, at: date, daysFromNow: daysFromNow).first { area in
            area.polygons.contains { Self.pointInPolygon(point: coordinate, polygon: $0) }
        } ?? wholeArea(of: region, at: date, daysFromNow: daysFromNow)
    }

    /// The area that was chosen: one part on a day the region is split, otherwise
    /// all of it.
    func mapArea(for region: RegionSummary, partID: Int?, at date: Date, daysFromNow: Int = 0) -> ForecastMapArea? {
        mapAreas(for: region, at: date, daysFromNow: daysFromNow).first { partID != nil && $0.part?.id == partID }
            ?? wholeArea(of: region, at: date, daysFromNow: daysFromNow)
    }

    private func wholeArea(of region: RegionSummary, at date: Date, daysFromNow: Int) -> ForecastMapArea? {
        let warning = ForecastSelection.warning(in: region.AvalancheWarningList, daysFromNow: daysFromNow, at: date)
        return wholeArea(of: region, warning: warning, daysFromNow: daysFromNow)
    }

    private func wholeArea(
        of region: RegionSummary, warning: AvalancheWarningSimple?, daysFromNow: Int
    ) -> ForecastMapArea? {
        polygon(for: region.id).map {
            ForecastMapArea(region: region, warning: warning, polygons: $0, daysFromNow: daysFromNow)
        }
    }
}
